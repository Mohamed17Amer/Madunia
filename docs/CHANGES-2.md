# CHANGES-2: قفل الحساب بـ PIN، ورفع PDF، ونسخة احتياطية (24 نوفمبر 2026)

البرانش: `feature/madunia-v2` (محلي، **ما اترفعش**: صلاحية الرفع على GitHub اترفضت من الجلسة).

> **الحالة بصراحة:** ما اتعملش build ولا تشغيل ولا `flutter test` (مفيش Flutter SDK). اتفحص syntax وimports ومفاتيح النصوص بس.

## المكتبات الجديدة (بموافقتك)
| المكتبة | ليه |
|---|---|
| `firebase_auth ^7.0.1` | الـ PIN والجلسة المجهولة لقواعد Firestore |
| `file_picker ^13.4.1` | رفع PDF (وصور من الملفات)، وحفظ الملفات والنسخة الاحتياطية. الـ API في 13 static: `FilePicker.pickFile()` و`readAsBytes()` و`FilePicker.saveFile(bytes:)` |

## البنود
| # | البند | الحالة |
|---|---|---|
| 1 | قفل الحساب بـ PIN: عمل، تغيير، شيل (صفحة "قفل الحساب" من "المزيد") | اتعمل، اتفحص syntax بس |
| 2 | الدخول وتبديل المستخدم بيسألوا عن الـ PIN لو الحساب مقفول | اتعمل، اتفحص syntax بس |
| 3 | 5 محاولات غلط = قفل دقيقة | اتعمل، اتفحص syntax بس |
| 4 | المدير يمسح PIN ساكن نسيه (ومتسجّل في السجل) | اتعمل، اتفحص syntax بس |
| 5 | شريط تنبيه للمدير وصاحب العمارة لو حسابهم مش مقفول | اتعمل، اتفحص syntax بس |
| 6 | جلسة Firebase مجهولة في التطبيقين (v2 والأدمن) | اتعمل، اتفحص syntax بس |
| 7 | `firestore.rules` مرحلة أولى + خطوات التفعيل في `SECURITY.md` | اتكتبت، **ما اتنشرتش** |
| 8 | رفع PDF أو صورة من الملفات على أي بند أو إيصال أو صيانة أو قيد (لحد 3MB) | اتعمل، اتفحص syntax بس |
| 9 | فتح الـ PDF: صفحة فيها الاسم والحجم وزرار "حفظ الملف" (على الويب بيتنزّل) | اتعمل، اتفحص syntax بس |
| 10 | **إضافة مني:** نسخة احتياطية JSON لكل الداتا من لوحة مالك المنصة (بتقرا بس) | اتعمل، اتفحص syntax بس |
| 11 | اختبارات unit للـ PIN | اتكتبت، ما اتشغلتش |

## حقول جديدة (اختيارية)
`users/{id}`: `hasPin` (bool)، `pinVersion` (int)، `authUid`، `pinSetAt`. المستخدم القديم من غيرهم = من غير PIN، يعني نفس السلوك القديم.

## إعدادات المنصات
- macOS: إذن الملفات بقى قراءة وكتابة (علشان حفظ الملف).
- iOS: `file_picker` محتاج iOS 14 على الأقل، والمشروع على 15.

## الحدود المعروفة
- عرض الـ PDF جوه التطبيق محتاج مكتبة عرض. دلوقتي بتحفظه على الجهاز وتفتحه من هناك.
- حفظ الملف على الويب بيعتمد على المتصفح. لو المتصفح رفض، هتظهر رسالة خطأ.
- الصلاحيات التفصيلية لسه في الواجهة، والتفاصيل في `SECURITY.md` (المرحلة 2).

## الملفات
- جديد: `lib/core/services/auth_service.dart`، `lib/features/auth/pin_widgets.dart`، `lib/features/settings/security_page.dart`، `firestore.rules`، `docs/CHANGES-2.md`.
- اتعدّل: `pubspec.yaml`، `app_user.dart`، `session_cubit.dart`، `auth_pages.dart`، `more_page.dart`، `home_shell.dart`، `resident_bill_page.dart`، `attachments.dart`، `platform_repo.dart`، `platform_pages.dart`، `app_router.dart`، النصوص، `test/logic_test.dart`، `macos/Runner/*.entitlements`، `docs/SECURITY.md`.
- madunia_admin: `lib/main.dart` (جلسة مجهولة).

## fix02: نتيجة أول `flutter analyze` عندك (24 نوفمبر 2026)
- عندك: `flutter analyze` = 0 errors و11 ملاحظة info، و`flutter test` = 17 اختبار عدّوا، والتطبيق فتح على Chrome.
- اتصلحت الـ 11 ملاحظة: `?` بدل `if (x != null)` في 3 أماكن، وشيل import زيادة، و`onReorderItem` بدل `onReorder` (deprecated بعد 3.41)، وشيلنا استخدام `context` بعد `await` من غير `mounted` صح في صفحة المنصة وصفحة البروفايل.
