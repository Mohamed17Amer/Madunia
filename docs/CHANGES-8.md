# CHANGES-8 — Madunia v4 (branch `feature/madunia-v3`)

## Two editions every release
| Edition | What | How to build |
|---|---|---|
| Madunia (full) | everything, incl. camera face login (CS Gawda method) | `flutter build apk --release --split-per-abi` |
| Madunia **Lite** | everything except camera face login — much smaller APK | copy `tool/lite/pubspec_overrides.yaml` next to `pubspec.yaml`, `flutter pub get`, build, delete the copy |

Face login now lives in `packages/madunia_face` (camera + ML Kit + MobileFaceNet).
Lite swaps it for `packages/madunia_face_stub` (same API, nothing inside), so the
native libraries and the model are not in the Lite APK at all. The app only talks
to `FaceEngine` (dependency inversion), so no app code changes between editions.

## New
- **Phone notifications**: new in-app notifications ring on the phone (sound) while the app is open or in the background. (Fully closed app needs a server — Cloud Functions on Blaze — not built, by choice.)
- **Morning message** every day: adhkar / verses / tips / kind words, at the time you choose — scheduled on the phone itself, rings even with the app closed.
- **Prayer reminders** with a calm tone + "حان الآن موعد صلاة …": times computed on the phone (Egyptian General Authority method, offline), from your location or Cairo; per-prayer on/off and ±minutes to match the local mosque. Queued for the next days and renewed on every app start.
- **Alarm clock** (once or weekly days, alarm sound, full-screen on Android) and **To-do list** (synced to the account, optional reminder at the due time).
- **Location (with consent)**: asked once after sign-in; the person turns sharing on/off at any time. Managers / owners see the last shared location and can ask for an update. **SOS** sends live location for 30 minutes to the manager, the building owner and the platform owner, plus WhatsApp share and a 122 call button.
- **Order a ride**: Uber / Careem / inDrive / DiDi from More, the location page or the assistant ("اطلب أوبر").
- **Add people inline**: new building → create / pick the owner in the same form; new apartment → manager (existing or new, manager-only or manager + resident) and residents typed in the same form, usernames automatic.
- **Hint / label colours** fixed for readability (light and dark).
- **Navigation without duplicates**: `context.open()` never stacks the same page twice; search results replace the search page (`context.swap()`); items already in the top bar / tabs removed from More and the dashboard.
- **Reports without usernames**: activity log, exported file names, copy texts and search results for residents show names only (a username is a login key).

## Data (additive)
- `users`: `locShare`, `lastLoc {lat,lng,acc,at}`, `locShareChangedAt`; sub-collection `todos`
- new collection `sos`
- reminders / alarms are stored on the phone only (SharedPreferences)

## Native
- Android: POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, USE_FULL_SCREEN_INTENT, RECEIVE_BOOT_COMPLETED, VIBRATE, location permissions; flutter_local_notifications receivers; core library desugaring; sounds in `res/raw` (`prayer_chime`, `alarm_tone`, generated, royalty-free).
- iOS: location text added. (iOS keeps at most 64 pending notifications, so it queues fewer days.)

## Firebase (one-time, by the platform owner)
PIN / account lock needs: Firebase Console → Authentication → Sign-in method → enable **Email/Password** and **Anonymous**.

## Honest notes
- Only syntax / import / string checks here; no Flutter SDK.
- Location updates while the app is open (no background tracking service).
- If a person has no full name, their name shown in reports falls back to the username — fill names in profiles.
