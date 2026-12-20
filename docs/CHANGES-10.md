# Madunia v5.1 (fix18)

- اسم الباكدج: `com.amerandmannonaapps.madunia` (applicationId + namespace + MainActivity).
  على أندرويد Firebase بيتهيّأ من `google-services.json` (لازم يكون فيه الاسم الجديد).
- Crashlytics: تقارير الكراش (Flutter + native)، مقفولة في debug، ومعرّف المستخدم (id بس).
- App Check: Play Integrity / DeviceCheck في الـ release و debug provider في الـ debug — مش مفعّل Enforce لحد ما تفعّله من الكونسول.
- google-services.json الجديد (فيه com.amerandmannonaapps.madunia) و`firebase_options.dart` Android بيشاور على التطبيق الجديد.
- Bundle ID على iOS و macOS و Linux = `com.amerandmannonaapps.madunia` (+ RunnerTests). لتسجيل تطبيق iOS في Firebase: `flutterfire configure` (الأوامر في الرد).

## fix23
- كل الشاشات اللي فيها فورم (التأمين، إضافة الأشخاص، طرق الدفع، المنبه، المهام، إضافة كذا شقة) بقت بتعمل scroll على الموبايل (`showAppSheet(..., scroll: true)`).
- «صلِّ على محمد ﷺ» شغالة افتراضيًا كل 30 دقيقة (والإعدادات القديمة اتحولت للافتراضي الجديد مرة واحدة).
- الدفع من جوا: زرار «ادفع بالكود من هنا» بيشغّل كود المحفظة مباشرة (نافذة الشبكة بتظهر فوق التطبيق من غير شاشة الاتصال — بإذن CALL_PHONE وقت الاستخدام)، و«افتح InstaPay» بينسخ العنوان ويفتح تطبيق InstaPay مباشرة حتى لو مفيش لينك. كود فودافون كاش بيتعرف لوحده من اسم المحفظة.
- `.firebase/` اتشال من الريبو.
