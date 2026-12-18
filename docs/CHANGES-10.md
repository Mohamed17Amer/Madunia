# Madunia v5.1 (fix18)

- اسم الباكدج: `com.amerandmannonaapps.madunia` (applicationId + namespace + MainActivity).
  على أندرويد Firebase بيتهيّأ من `google-services.json` (لازم يكون فيه الاسم الجديد).
- Crashlytics: تقارير الكراش (Flutter + native)، مقفولة في debug، ومعرّف المستخدم (id بس).
- App Check: Play Integrity / DeviceCheck في الـ release و debug provider في الـ debug — مش مفعّل Enforce لحد ما تفعّله من الكونسول.
- google-services.json الجديد (فيه com.amerandmannonaapps.madunia) و`firebase_options.dart` Android بيشاور على التطبيق الجديد.
- Bundle ID على iOS و macOS و Linux = `com.amerandmannonaapps.madunia` (+ RunnerTests). لتسجيل تطبيق iOS في Firebase: `flutterfire configure` (الأوامر في الرد).
