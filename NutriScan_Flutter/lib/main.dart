import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

late List<CameraDescription> cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  try {
    cameras = await availableCameras();
  } catch (e) {
    cameras = [];
  }
  runApp(const NutriScanApp());
}

class NutriScanApp extends StatelessWidget {
  const NutriScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI NutriScan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF059669)),
        useMaterial3: true,
        textTheme: GoogleFonts.outfitTextTheme(),
      ),
      home: const HomeScreen(),
    );
  }
}

// ─── Data Model ────────────────────────────────────────────────────────────────

class NutritionResult {
  final String name;
  final String calories;
  final String portion;
  final String details;

  NutritionResult({
    required this.name,
    required this.calories,
    required this.portion,
    required this.details,
  });

  factory NutritionResult.fromJson(Map<String, dynamic> json) {
    return NutritionResult(
      name: json['name'] ?? 'Unknown Food',
      calories: json['calories'] ?? '--',
      portion: json['portion'] ?? '--',
      details: json['details'] ?? '',
    );
  }
}

// ─── Home Screen ───────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  CameraController? _cameraController;
  File? _capturedImage;
  bool _isAnalyzing = false;
  bool _cameraAvailable = false;
  NutritionResult? _result;
  late AnimationController _scanAnimController;
  late Animation<double> _scanAnimation;

  // ⚠️ ضع مفتاح Gemini API هنا
  static const String _apiKey = 'YOUR_GEMINI_API_KEY_HERE';

  @override
  void initState() {
    super.initState();
    _scanAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _scanAnimation = Tween<double>(begin: 0.05, end: 0.95).animate(
      CurvedAnimation(parent: _scanAnimController, curve: Curves.easeInOut),
    );
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) {
      setState(() => _cameraAvailable = false);
      return;
    }
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      setState(() => _cameraAvailable = false);
      return;
    }

    // Use back camera
    final backCam = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    _cameraController = CameraController(
      backCam,
      ResolutionPreset.high,
      enableAudio: false,
    );
    try {
      await _cameraController!.initialize();
      if (mounted) setState(() => _cameraAvailable = true);
    } catch (e) {
      if (mounted) setState(() => _cameraAvailable = false);
    }
  }

  Future<void> _snapPhoto() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    try {
      final xFile = await _cameraController!.takePicture();
      _handleImage(File(xFile.path));
    } catch (e) {
      _showError('Failed to capture photo');
    }
  }

  Future<void> _pickFromGallery() async {
    final picker = ImagePicker();
    final xFile = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (xFile != null) _handleImage(File(xFile.path));
  }

  void _handleImage(File file) {
    setState(() {
      _capturedImage = file;
      _isAnalyzing = true;
      _result = null;
    });
    _analyzeImage(file);
  }

  Future<void> _analyzeImage(File file) async {
    final bytes = await file.readAsBytes();
    final base64Image = base64Encode(bytes);

    const prompt =
        'Identify this food and estimate calories. Return JSON: {name, calories, portion, details}';

    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-05-20:generateContent?key=$_apiKey',
    );

    final body = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inlineData': {'mimeType': 'image/jpeg', 'data': base64Image}
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': {
          'type': 'OBJECT',
          'properties': {
            'name': {'type': 'STRING'},
            'calories': {'type': 'STRING'},
            'portion': {'type': 'STRING'},
            'details': {'type': 'STRING'},
          }
        }
      }
    });

    int delay = 1000;
    for (int i = 0; i < 5; i++) {
      try {
        final res = await http.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: body,
        );
        if (res.statusCode == 200) {
          final json = jsonDecode(res.body);
          final text = json['candidates'][0]['content']['parts'][0]['text'];
          final data = jsonDecode(text);
          if (mounted) {
            setState(() {
              _result = NutritionResult.fromJson(data);
              _isAnalyzing = false;
            });
          }
          return;
        }
      } catch (_) {}
      await Future.delayed(Duration(milliseconds: delay));
      delay = (delay * 2).clamp(0, 8000);
    }

    if (mounted) {
      setState(() => _isAnalyzing = false);
      _showError('Could not analyze image. Check your API key.');
    }
  }

  void _reset() {
    setState(() {
      _capturedImage = null;
      _isAnalyzing = false;
      _result = null;
    });
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade400),
    );
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _scanAnimController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAppBar(),
              const SizedBox(height: 20),
              _buildCameraCard(),
              if (_isAnalyzing || _result != null) ...[
                const SizedBox(height: 20),
                _buildResultCard(),
              ],
              const SizedBox(height: 24),
              Center(
                child: Text(
                  'POWERED BY GEMINI VISION AI',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: Colors.grey.shade300,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF059669),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF059669).withOpacity(0.3),
                blurRadius: 12,
                offset: const Offset(0, 4),
              )
            ],
          ),
          child: const Icon(Icons.local_dining_rounded, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 12),
        Text(
          'FoodLens AI',
          style: GoogleFonts.outfit(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Widget _buildCameraCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        width: double.infinity,
        height: MediaQuery.of(context).size.width - 32,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: _capturedImage == null ? const Color(0xFFE2E8F0) : Colors.transparent,
            width: 2,
            style: _capturedImage == null ? BorderStyle.solid : BorderStyle.none,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 24,
              offset: const Offset(0, 8),
            )
          ],
        ),
        child: Stack(
          children: [
            // Camera / Image / Upload UI
            Positioned.fill(child: _buildMainView()),
            // Scan animation overlay
            if (_isAnalyzing) _buildScanOverlay(),
            // Action buttons
            Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: _buildActionButtons(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainView() {
    if (_capturedImage != null) {
      return Image.file(_capturedImage!, fit: BoxFit.cover);
    }
    if (_cameraAvailable && _cameraController != null && _cameraController!.value.isInitialized) {
      return CameraPreview(_cameraController!);
    }
    return _buildUploadPrompt();
  }

  Widget _buildUploadPrompt() {
    return GestureDetector(
      onTap: _pickFromGallery,
      child: Container(
        color: const Color(0xFFF8FAFC),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFF1F5F9)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8)
                ],
              ),
              child: const Icon(Icons.upload_rounded, color: Color(0xFF059669), size: 34),
            ),
            const SizedBox(height: 16),
            Text(
              'Tap to Attach Photo',
              style: GoogleFonts.outfit(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Upload a file or take a picture',
              style: GoogleFonts.outfit(
                fontSize: 13,
                color: Colors.grey.shade400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScanOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.1),
        child: AnimatedBuilder(
          animation: _scanAnimation,
          builder: (_, __) {
            return Stack(
              children: [
                Positioned(
                  top: (MediaQuery.of(context).size.width - 32) * _scanAnimation.value,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF10B981).withOpacity(0.8),
                          blurRadius: 12,
                          spreadRadius: 2,
                        )
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    if (_capturedImage == null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Gallery button
          _circleButton(
            onTap: _pickFromGallery,
            child: const Icon(Icons.photo_library_outlined, color: Color(0xFF475569), size: 26),
          ),
          const SizedBox(width: 20),
          // Snap button
          GestureDetector(
            onTap: _snapPhoto,
            child: Container(
              width: 76,
              height: 76,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.9),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 16)
                ],
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF10B981), width: 4),
                ),
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFF10B981),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 20),
          // Placeholder to balance
          const SizedBox(width: 56, height: 56),
        ],
      );
    } else {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _circleButton(
            onTap: _reset,
            color: Colors.red.shade500,
            child: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
          ),
        ],
      );
    }
  }

  Widget _circleButton({required VoidCallback onTap, required Widget child, Color? color}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: color ?? Colors.white.withOpacity(0.9),
          shape: BoxShape.circle,
          border: color == null ? Border.all(color: const Color(0xFFE2E8F0)) : null,
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 8)],
        ),
        child: Center(child: child),
      ),
    );
  }

  Widget _buildResultCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.07),
            blurRadius: 24,
            offset: const Offset(0, 8),
          )
        ],
      ),
      child: _isAnalyzing ? _buildLoader() : _buildContent(),
    );
  }

  Widget _buildLoader() {
    return Column(
      children: [
        const SizedBox(height: 16),
        SizedBox(
          width: 44,
          height: 44,
          child: CircularProgressIndicator(
            strokeWidth: 4,
            color: const Color(0xFF059669),
            backgroundColor: const Color(0xFF059669).withOpacity(0.1),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'IDENTIFYING FOOD...',
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: Colors.grey.shade400,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildContent() {
    if (_result == null) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                _result!.name,
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1E293B),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFD1FAE5)),
              ),
              child: Text(
                'Nutrition AI',
                style: GoogleFonts.outfit(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF059669),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: _statCard('Calories', _result!.calories)),
            const SizedBox(width: 12),
            Expanded(child: _statCard('Serving Est.', _result!.portion)),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'ANALYSIS BREAKDOWN',
          style: GoogleFonts.outfit(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: Colors.grey.shade400,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFF1F5F9)),
          ),
          child: Text(
            _result!.details,
            style: GoogleFonts.outfit(
              fontSize: 14,
              height: 1.6,
              color: const Color(0xFF475569),
            ),
          ),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: GoogleFonts.outfit(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: Colors.grey.shade400,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }
}
