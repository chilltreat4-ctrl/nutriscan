# 🥗 NutriScan AI — Flutter App

تطبيق Flutter لتحليل الطعام وحساب السعرات الحرارية باستخدام Gemini Vision AI.

---

## 📋 المتطلبات

- Flutter SDK 3.0+
- Dart 3.0+
- Android Studio أو VS Code
- مفتاح Gemini API (مجاني من Google AI Studio)

---

## 🚀 خطوات التشغيل

### 1. تثبيت المكتبات
```bash
flutter pub get
```

### 2. إضافة مفتاح API

افتح `lib/main.dart` واستبدل:
```dart
static const String _apiKey = 'YOUR_GEMINI_API_KEY_HERE';
```
بمفتاحك من: https://aistudio.google.com/app/apikey

### 3. تشغيل التطبيق
```bash
flutter run
```

### 4. بناء APK للأندرويد
```bash
flutter build apk --release
```
ستجد الـ APK في: `build/app/outputs/flutter-apk/app-release.apk`

---

## 📦 المكتبات المستخدمة

| المكتبة | الغرض |
|---------|--------|
| `camera` | الوصول لكاميرا الجهاز |
| `image_picker` | اختيار صور من المعرض |
| `http` | إرسال طلبات Gemini API |
| `google_fonts` | خط Outfit |
| `permission_handler` | طلب صلاحيات الكاميرا |

---

## 🎨 الميزات

- ✅ التقاط صورة من الكاميرا
- ✅ رفع صورة من المعرض
- ✅ تحليل الطعام بـ Gemini Vision AI
- ✅ عرض: اسم الطعام، السعرات، حجم الحصة، التحليل التفصيلي
- ✅ تصميم متطابق مع الموقع الأصلي
- ✅ رسوم متحركة للفحص (scan animation)

---

## 📱 الأذونات المطلوبة

- **الكاميرا**: لالتقاط صور الطعام
- **التخزين**: للوصول لمعرض الصور
- **الإنترنت**: للتواصل مع Gemini API

---

## ⚠️ ملاحظة

لا تضع مفتاح الـ API في الكود مباشرة في التطبيقات المنشورة.
استخدم متغيرات بيئية أو خادم وسيط (backend proxy) للإنتاج.
