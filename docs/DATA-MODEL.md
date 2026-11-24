# نموذج البيانات (Firestore) والتوافق مع النسخة القديمة

المشروع: `mdunia-4de29`. **مفيش collection اتمسح ولا اتغيّر اسمه، ومفيش حقل قديم اتغيّر نوعه.** كل الحقول الجديدة اختيارية، والكود بيقرا المستند القديم اللي مفيهوش الحقول دي بقيم افتراضية آمنة.

## الـ collections القديمة (v1) — زي ما هي

| المسار | الحقول القديمة (ما اتلمستش) | حقول جديدة اختيارية (v2) |
|---|---|---|
| `users/{uid}` | `uniqueName`, `phoneNumber`, `totalDebitMoney`, `totalMoneyOwed`, `totalOwnedMoney` | `uniqueNameLower`, `role`, `apartmentId`, `buildingIds`, `fullName`, `whatsapp`, `email`, `job`, `roomLabel`, `emergencyName`, `emergencyPhone`, `bio`, `moveInDate`, `avatarColor`, `active`, `createdAt`, `updatedAt`, `hasPin`, `pinVersion`, `authUid`, `pinSetAt` |
| `users/{uid}/debitItems/{id}` | `recordName`, `recordMoneyValue`, `status`, `createdAt`, `additionalFields` | `category`, `dueDate`, `colorValue`, `note`, `paidAmount`, `paidAt`, `paymentMethod`, `paymentState`, `apartmentId`, `month`, `templateId`, `attachmentsCount`, `createdById/ByName`, `updatedAt/ByName`, `lastClaimId` |
| `users/{uid}/ownedItems/{id}` | نفس حقول البند | نفس الحقول الجديدة |
| `monthlyDebits/{id}` (البنود الثابتة) | `recordName`, `recordMoneyValue`, `status`, `isActive`, `applyToAllUsers`, `userGroups`, `specificUserIds`, `createdAt` | `apartmentId`, `category`, `dayOfMonth`, `splitMode`, `perUserAmounts`, `colorValue`, `note`, `lastRunMonth` |
| `system/monthly_execution` | `lastExecution` | — (بيتقري بس وقت الربط) |

### معنى الإجماليات (اتحافظ عليه)
- `totalDebitMoney`: مجموع كل بنود المديونية (من غير الملغي).
- `totalMoneyOwed`: اللي لسه مش مدفوع. في v2 بيدعم الدفع الجزئي (`recordMoneyValue - paidAmount`).
- `totalOwnedMoney`: المستحقات للساكن اللي لسه ما اتسوّتش.
- الحالات القديمة `pending` و`unpaid` و`overdue` كلها بتتحسب "مستحق" زي v1.

### ربط بيانات النسخة القديمة (مرة واحدة، من حساب مالك المنصة)
- بيعمل مستند `apartments/legacy` باسم "الشقة الأساسية".
- كل مستخدم من غير `apartmentId` بياخد `legacy`، ومن غير `role` بياخد `resident`، وبيتملى `uniqueNameLower`.
- كل بند ثابت من غير `apartmentId` بيتربط بـ `legacy`، و`lastRunMonth` بيتنسخ من `system/monthly_execution` علشان الشهر الحالي ما ينزلش مرتين.
- **بيضيف بس**، ما بيمسحش ولا بيغيّر قيمة موجودة.
- كمان المستخدم القديم اللي يدخل قبل الربط بيتربط بـ `legacy` لوحده.

## الـ collections الجديدة (v2)

| المسار | المحتوى |
|---|---|
| `buildings/{id}` | `name`, `kind` (building/compound), `address`, `ownerId`, `notes` |
| `apartments/{id}` | `name`, `buildingId`, `managerId`, `floor`, `address`, `dueDay`, `payment{instapayHandle, instapayLink, walletNumber, walletName, cashNote}`, `rules[]`, `shareLedgerWithResidents`, `residentsSeeEachOther`, `autoIncomeOnConfirm` |
| `apartments/{id}/ledger/{id}` | إيراد/مصروف الشقة: `type`, `title`, `amount`, `category`, `date`, `note`, `linkedUserId`, `attachmentsCount` |
| `apartments/{id}/maintenance/{id}` | طلب صيانة: `title`, `description`, `place`, `priority`, `status`, `cost`, `updates[]` |
| `apartments/{id}/paymentClaims/{id}` | "دفعت" من الساكن: `userId`, `itemId`, `amount`, `method`, `reference`, `status`, `attachmentId` |
| `apartments/{id}/activity/{id}` | سجل مين عمل إيه |
| `notifications/{id}` | `userId`, `title`, `body`, `type`, `read`, `apartmentId`, `fromName` |
| `attachments/{id}` + `chunks/{i}` | الملفات (صور الإيصالات والمستندات) مقسومة base64 جوه Firestore، 3MB بالكتير للملف |
| `platform/config` | تاريخ وتقرير الربط |
| `apartments/{id}/inquiries/{id}` | استفسارات السكان والردود (CHANGES-4) |
| `apartments/{id}/receipts/{id}` | سندات القبض المترقّمة (CHANGES-5) |
| `developers/{id}` | فريق التطوير (CHANGES-4) |

## البنود الثابتة الشهرية
- مفيش cron على الخطة المجانية. البنود بتنزل أول ما أي حد من الشقة يفتح التطبيق في اليوم المحدد أو بعده.
- كل بند نازل ليه id ثابت `rec_<templateId>_<yyyyMM>`، فلو اتشغّل مرتين أو من موبايلين ما بيتكررش.
- وكمان بيتأكد إن تطبيق الأدمن القديم ما نزّلوش في نفس الشهر (نفس `additionalFields.templateId` و`monthYear`).

## التعايش مع تطبيق الأدمن القديم (madunia_admin)
- الأدمن القديم بقى يشوف ويحاسب **مستخدمي النسخة القديمة بس** (`apartmentId` فاضي أو `legacy`).
- وبينزّل البنود الثابتة اللي **لسه ما اتربطتش** بس (من غير `apartmentId`). بعد الربط، v2 هو اللي بينزّلها.
- الأدمن القديم **فاضل شغال** (قرار 24 نوفمبر). وفي نفس الوقت تقدر تدخل كأدمن من التطبيق العادي: أي مستخدم دوره "مدير شقة" على الشقة الأساسية (`legacy`) بيشوف لوحة الأدمن (السكان، إضافة ومسح، الفواتير، البنود الثابتة، الدفعات) جوه التطبيق العادي.
- علشان تعمل حساب الأدمن: من حساب مالك المنصة افتح "الشقة الأساسية" ← إعدادات الشقة ← اختار المدير، أو اعمل مستخدم جديد بدور مدير على الشقة دي.
