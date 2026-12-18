# Madunia — طريق البرودكشن (Google Play)

الحالة: ✅ اتعمل في الكود · 🟡 جاهز ومحتاج خطوة منك · ❌ لسه

## A) الأمان والبيانات (الأهم)
| # | البند | الحالة | المطلوب |
|---|---|---|---|
| 1 | Firestore rules مرحلة 2: كل مستخدم يقرا/يكتب داتا شقته بس، والفلوس محدش يعدلها غير المدير | ❌ | محتاج Cloud Functions (خطة **Blaze**) عشان الدخول باليوزر نيم + PIN يطلع توكن فيه `apartmentId` و`role`. من غيرها أي حد معاه نسخة التطبيق يقدر يقرا الداتا كلها. |
| 2 | PIN | ✅ اختياري (قرار) | لازم Email/Password و Anonymous يكونوا متفعّلين في Authentication |
| 3 | الحسابات المالية تتحسب على السيرفر (Functions) مش على الموبايل | ❌ | مع البند 1 |
| 4 | App Check | ✅ في الكود / 🟡 | سجّل Play Integrity + SHA-256 في Firebase، وفعّل Enforce بعد ما الكل ينزّل النسخة الجديدة |
| 5 | نسخ احتياطي يومي لـ Firestore | ❌ | Blaze + `gcloud firestore export` مجدول |

## B) هوية التطبيق والتوقيع
| # | البند | الحالة | المطلوب |
|---|---|---|---|
| 6 | `applicationId` = `com.amerandmannonaapps.madunia` | ✅ في الكود / 🟡 | اختار اسم زي `com.amermannona.madunia` → ضيف Android app جديد في Firebase بنفس الاسم → نزّل `google-services.json` الجديد → أنا أغير `applicationId` و`namespace` ونقل `MainActivity`. **لازم يتعملوا مع بعض** وإلا البيلد يقع (google-services plugin). |
| 7 | توقيع release | ✅/🟡 | الكود جاهز (`android/key.properties`). اعمل المفتاح مرة واحدة واحتفظ بنسخة منه في مكان آمن (لو ضاع مش هتقدر تحدّث التطبيق). |
| 8 | Play App Signing | 🟡 | فعّله وقت أول رفع (جوجل بيحتفظ بمفتاح التوقيع، وإنت بمفتاح الرفع). |
| 9 | رقم الإصدار | ✅ | `5.0.0+50` — زوّد الرقم اللي بعد `+` مع كل رفع. |
| 10 | أيقونة التطبيق + أيقونة المتجر 512 | ✅ | `docs/store/icon-512.png` |

## C) متطلبات جوجل بلاي
| # | البند | الحالة | المطلوب |
|---|---|---|---|
| 11 | سياسة الخصوصية (لينك عام) | ✅ | https://amm-team.web.app/madunia-privacy (بعد deploy البورتفوليو) |
| 12 | حذف الحساب من جوا التطبيق + لينك ويب | ✅ | المزيد ← طلب حذف حسابي · https://amm-team.web.app/madunia-delete-account |
| 13 | Data safety form | 🟡 | الإجابات تحت (D) |
| 14 | target SDK الحديث | ✅ | Flutter 3.44 بيستخدم targetSdk الحالي |
| 15 | صلاحيات حساسة: الموقع (foreground بس)، الكاميرا، الميكروفون، exact alarms، full-screen intent للمنبه | 🟡 | في Play Console: صفحة "App content" ← اشرح استخدام **full-screen intent** (منبه) و**exact alarm** (مواعيد الصلاة/المنبه). |
| 16 | Closed testing: 12 مختبِر × 14 يوم (للحسابات الشخصية الجديدة) | 🟡 | ابدأ Closed testing بدري |
| 17 | حساب مطوّر جوجل بلاي (25$) + التحقق من الهوية | 🟡 | |
| 18 | صور المتجر (2–8 لقطات موبايل) + Feature graphic 1024×500 + وصف قصير/طويل | 🟡 | الوصف جاهز في `docs/store/listing.md` |
| 19 | حقوق الأصوات المرفقة (إلا صلاتي / صلّي على محمد) | 🟡 | إذن من صاحب الحق أو بديل مسموح |

## D) إجابات Data safety (مقترحة)
- بنجمع: الاسم، رقم الموبايل، معرّف المستخدم، معلومات مالية (فواتير/مدفوعات داخل الشقة)، صور وملفات، رسائل، تسجيلات صوتية، الموقع التقريبي/الدقيق (اختياري)، صورة البطاقة (اختياري).
- الغرض: وظائف التطبيق + إدارة الحساب. **مفيش** إعلانات ولا بيع ولا مشاركة مع طرف تالت (غير Google Firebase كمزوّد خدمة).
- التشفير أثناء النقل: نعم. طلب الحذف: نعم.

## E) الجودة قبل الإطلاق
| # | البند | الحالة |
|---|---|---|
| 20 | `flutter analyze` نضيف + `flutter test` (فيه tests v1–v5) | 🟡 شغّلهم عندك / GitHub Actions |
| 21 | Crashlytics (تقارير الكراش) | ✅ |
| 22 | تجربة على أندرويد 8 و10 و14 + موبايل ضعيف + نت ضعيف/مقطوع | 🟡 |
| 23 | اختبار يدوي للسيناريوهات: إعداد سريع، دفع InstaPay/USSD، نغمة مخصصة، تذكير الصلاة على النبي، حذف الحساب | 🟡 |

## الأوامر
```bash
# مفتاح الرفع (مرة واحدة)
keytool -genkey -v -keystore ~/madunia-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
cp android/key.properties.example android/key.properties   # وعدّل الباسوردات والمسار
# بيلد المتجر
flutter build appbundle --release
# الملف: build/app/outputs/bundle/release/app-release.aab
```
