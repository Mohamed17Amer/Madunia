# مديونية على Google Play — كل اللي هتكتبه في Play Console

الباكدج: `com.amerandmannonaapps.madunia` · الملفات: `icon-512.png` و `feature-graphic-1024x500.png` في نفس الفولدر.

## 1) Store listing (Main store listing)

**App name (30):** مديونية - حسابات الشقة المشتركة

**Short description (80):**
إيجار وفواتير ومصاريف الشقة المشتركة: كل ساكن عارف عليه كام، والمدير بيتابع بسهولة.

**Full description:**
```
مديونية بيخلّي حسابات الشقة المشتركة واضحة لكل الناس.

لمدير الشقة:
• يضيف السكان ويوزّع الإيجار والفواتير (كهرباء، نت، مية، غاز…) بالتساوي أو بنسب
• بنود شهرية بتنزل لوحدها كل شهر
• دفتر إيرادات ومصروفات لكل سنة، يقفل السنة ويختار السكان يشوفوا إيه منها
• التأمينات والإيصالات وتأكيد الدفع
• طلبات الصيانة والاستفسارات وقواعد الشقة

للساكن:
• فاتورتك قدامك: عليك كام ودفعت كام
• تقول «دفعت» وتبعت صورة الإيصال
• شات مع المدير والسكان ورسائل صوتية
• تذكيرات بمواعيد الدفع

ولصاحب العمارة: الوحدات والإيجارات ومصاريف العمارة والعقود.

أمان: دخول مربوط بأجهزتك، PIN اختياري، بصمة/وجه، وصلاحيات لكل دور.
يشتغل أونلاين وأوفلاين، عربي وإنجليزي، ووضع ليلي.

ملحوظة: التطبيق بيسجّل الحسابات بس — مش بينفّذ أي دفع ومش بيطلب بيانات كروت.
```

**Category:** Finance (أو House & Home) · **Tags:** Budget, Bills, Roommates
**Contact email:** dev.cs.mohamed@gmail.com · **Website:** https://mdunia-4de29.web.app
**Privacy policy URL:** https://mdunia-4de29.web.app/privacy.html

**Screenshots:** 4–8 لقطات موبايل (1080×1920 أو أكبر، 9:16): الفاتورة، الداشبورد، الدفتر، الشات، الاشتراك.

## 2) App content

| البند | الإجابة |
|---|---|
| Privacy policy | الرابط اللي فوق |
| Ads | No, my app does not contain ads |
| App access | All or some functionality is restricted → اعمل حساب تجربة (ساكن + مدير) واكتب اليوزر والـ PIN للمراجع |
| Target audience | 18+ (مش للأطفال) |
| News app | No |
| Government app | No |
| Financial features | My app doesn't provide any financial features (هو بيسجّل حسابات بس، مفيش قروض/دفع/تداول) |
| Health | No |
| Data deletion URL | https://mdunia-4de29.web.app/delete-account.html |

### Data safety
- Does your app collect or share user data? **Yes**
- Is all data encrypted in transit? **Yes**
- Do you provide a way to request deletion? **Yes** (الرابط اللي فوق + من جوه التطبيق)

| Data type | Collected | Shared | Optional? | Purpose |
|---|---|---|---|---|
| Personal info → Name | ✓ | ✗ | Required | App functionality, Account management |
| Personal info → Phone number | ✓ | ✗ | Required | App functionality, Account management |
| Personal info → Email | ✓ | ✗ | Optional | Account management |
| Personal info → Other info (رقم البطاقة) | ✓ | ✗ | Optional | Account management (fraud prevention, security) |
| Financial info → Other financial info (مبالغ الفواتير والمدفوعات) | ✓ | ✗ | Required | App functionality |
| Location → Approximate + Precise | ✓ | ✗ | Optional | App functionality (مواقيت الصلاة / مشاركة الموقع) |
| Messages → Other in-app messages | ✓ | ✗ | Optional | App functionality |
| Photos | ✓ | ✗ | Optional | App functionality (إيصالات، صور هوية، ستوري) |
| Audio → Voice or sound recordings | ✓ | ✗ | Optional | App functionality (رسائل صوتية، أصوات التهاني) |
| Files and docs | ✓ | ✗ | Optional | App functionality (PDF) |
| App info & performance → Crash logs, Diagnostics | ✓ | ✗ | Required | Analytics (Crashlytics) |
| Device or other IDs | ✓ | ✗ | Required | Fraud prevention, security (ربط الأجهزة) |

«Shared» = لا، لأن Firebase مزوّد خدمة بيعالج البيانات نيابةً عنك (Google بتعتبره مش sharing).

### Content rating (IARC)
Category: **Utility, Productivity, Communication, or Other** → كل الأسئلة No، ما عدا:
- Does the app allow users to interact or exchange content? **Yes** (شات بين السكان)
- Share user's location with other users? **Yes** لو بتستخدم مشاركة الموقع، غير كده No
- Digital purchases? **No**

### Permissions declarations
- **Exact alarm (`SCHEDULE_EXACT_ALARM`)**: لو Play سأل → الاستخدام: منبهات المستخدم ومواقيت الصلاة وتذكيرات الدفع في وقتها.
- **`CALL_PHONE`**: بيستخدم لكود الشحن/الرصيد (USSD) لما المستخدم يدوس بنفسه. مش محتاج فورم.
- `USE_FULL_SCREEN_INTENT` اتشال في v7.5 علشان Play بتقصره على تطبيقات المنبه والمكالمات.

## 3) Release
1. Setup → App signing: سيب Google تمسك مفتاح التطبيق (Play App Signing)، والـ keystore بتاعك = upload key.
2. Testing → Closed testing → Create track → ارفع `app-release.aab` من آخر GitHub Actions run (artifact `madunia-apk-<run>`).
3. ضيف إيميلات المختبرين (12 على الأقل لو الحساب شخصي اتعمل بعد نوفمبر 2023) ويفضلوا مشتركين 14 يوم متواصلين.
4. بعدها: Production → Apply for production access.
5. بعد ما ترفع: Setup → App integrity → خد **SHA-256 بتاعة App signing key** (مش بتاعة الـ upload key بس) وحطها في Firebase → Project settings → Android app → Add fingerprint، وبعدها فعّل App Check.

## 4) بصمات المفاتيح
- Upload key (madunia-upload.jks): `16:A1:29:C4:01:B8:ED:7A:67:7B:48:74:54:48:20:0C:AC:B4:8A:BB:2E:0B:50:CA:89:AA:31:B8:D2:8A:93:61`
- App signing key (من Play بعد أول رفع): تتضاف هنا وفي Firebase.
