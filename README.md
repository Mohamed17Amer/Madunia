# مديونية (Madunia) v2

تطبيق موبايل وويب (Flutter + Firebase Firestore) لإدارة حسابات الشقة الواحدة: الإيجار، فواتير الكهربا والنت، البنود الثابتة الشهرية، الدفع، الصيانة، ودفتر إيرادات ومصروفات الشقة.

نفس مشروع Firebase القديم (`mdunia-4de29`) ونفس الـ collections. الداتا القديمة بتتقري زي ما هي، وكل الحقول الجديدة اختيارية (التفاصيل في `docs/DATA-MODEL.md`).

## البناء الهرمي

| الدور | بيعمل إيه |
|---|---|
| مالك المنصة | كل حاجة: ملاك العمارات، كل المستخدمين، ربط بيانات النسخة القديمة |
| صاحب العمارة/الكومباوند | عماراته، والشقق اللي جواها، ويختار مدير لكل شقة |
| مدير الشقة (ساكن من السكان) | السكان، الفواتير، البنود الثابتة، تأكيد الدفعات، الصيانة، دفتر الشقة |
| الساكن | فاتورته، يبلّغ إنه دفع، طلبات الصيانة، الإشعارات، قواعد الشقة |

## المتطلبات

- Flutter **3.44 أو أحدث** (Dart 3.12+). المكتبات الحالية (`cloud_firestore 7`، `go_router 18`) محتاجاها.
- Android minSdk 24، iOS 15، macOS 11 (متظبطين في المشروع).

## التشغيل

```bash
flutter pub get
flutter test
flutter run -d chrome --dart-define=SETUP_CODE=<كود سري من عندك>
```

- `SETUP_CODE` مطلوب **أول مرة بس** علشان تعمل حساب مالك المنصة من شاشة "أول تشغيل". من غيره الشاشة دي مقفولة. ما تكتبش الكود في الريبو.
- الويب: `flutter build web --release` وارفع `build/web` (على Vercel أو Firebase Hosting). الروابط بتستخدم `#` فتحديث الصفحة بيرجعك لنفس الصفحة من غير إعدادات rewrite.
- Android: `flutter build apk --release`.

## Firebase (مرة واحدة)

1. Authentication ← Sign-in method: فعّل **Anonymous** و**Email/Password** (للـ PIN).
2. بعد ما كل الأجهزة تحدّث للنسخة الجديدة (والأدمن كمان): انشر `firestore.rules` من Firestore ← Rules.

الترتيب والتفاصيل في `docs/SECURITY.md`.

## فحص من غير SDK

```bash
python3 tool/check_dart.py     # أقواس، imports، تكرار أسماء الكلاسات
python3 tool/check_strings.py  # كل مفاتيح النصوص موجودة في العربي والإنجليزي ومن غير تكرار
```

دول مش بديل عن `flutter analyze`.

## الملفات المهمة

- `lib/core/firebase/refs.dart`: كل مسارات Firestore في مكان واحد (القديم والجديد).
- `lib/core/services/`: كل الكتابة والقراءة من Firestore.
- `lib/features/`: الشاشات حسب الميزة.
- `lib/core/l10n/strings_ar.dart` و`strings_en.dart`: كل النصوص.
- `docs/CHANGES-1.md` و`CHANGES-2.md` و`CHANGES-3.md`: اللي اتعمل في كل جولة وحالة كل بند.
- `docs/SECURITY.md`: حدود الأمان (مهم تقراه قبل النشر).
