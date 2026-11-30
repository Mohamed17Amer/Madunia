# CHANGES-7 — Madunia v3 (branch `feature/madunia-v3`)

Built on top of `feature/madunia-v2` (v2.6 + fix08). Old data is untouched:
every new field is optional and every new collection is new.

## New
| # | Feature | Where |
|---|---|---|
| 6 | Photo editor (crop / 1:1 4:3 16:9, rotate, flip, light, contrast) | opens automatically after picking any photo |
| 9 | Face login with the camera (CS Gawda: ML Kit + MobileFaceNet, liveness challenges) | Security → "Camera face login"; face icon on saved accounts |
| 15 | Apartment group chat (everyone living there; manager only if he lives there) | Chats tab |
| 16 | Direct chat with residents / manager / building owner | Chats → New chat |
| 17 | Custom rooms (name, members, admins, rename, add/remove, leave, delete) | Chats → New chat → Room |
| 18 | Photos, files, voice notes (60 s), emoji, stickers, reply, delete, ✓ / ✓✓ seen, time, day separators | inside a chat |
| 18.5 | Stories 24 h per apartment or per room; manager mode: open / approval / off | top of Chats; Apartment settings |
| 19 | Global search (people, bills, ledger, maintenance, receipts, chats, pages) + pro search inside bills (words, sort, amount range, date range) | 🔍 in the app bar; bill page |
| 20 | Assistant (what do I owe, last bill, how to pay, rules, receipts, math, split, open pages) | 🤖 in the app bar |
| 21 | Guide by role, searchable | More → Guide |
| 21' | Voice commands (speech → assistant → opens the page) | More → Voice command / mic in assistant |
| 22 | Export PDF (Arabic, Cairo font), Excel .xlsx, Word .docx, CSV, TXT | statement, bill page, deposits |
| 23 | National ID number (validated) + card photos, 10 days for new people, manager confirms / rejects, app pauses after 10 days | More → National ID; Dashboard → ID cards |
| 25 | More filters: chats, deposits, search kinds, bills advanced | — |
| new 2 | Weak network: warning before adding a person, "saved on this device only" notice, offline bar | everywhere |
| new 3 | Flexible roles: custom title + extra powers for a resident (bills, collect, ledger, maintenance, announcements, residents, IDs, stories); managers can make managers, owners can make owners | profile → access step |
| new 4 | Calculator (page + inside every amount field, keyboard support, "use result") | More / amount fields |
| new 5 | Split = whole numbers; leftover fractions → apartment expense "split leftover" | add bill → split |
| new 6 | Security deposits per person (manager only): add, refund, deduct with reason, export | Dashboard → Deposits |
| new 7 | Import from Excel / CSV / PDF / text: residents, bills, income/expenses, auto column matching + preview | Dashboard → Import |
| new 8 | Screenshots save automatically (gallery album "Madunia" on phones, download on web) | 📷 button / long-press |
| new 10 | Dev team: duplicate, reorder, teams + responsibilities, "work split" sheet | Dev team → manage |

## Data (all additive)
- `users`: `roleTitle`, `extraPerms[]`, `idRequired`, `nationalId`, `idFrontId`, `idBackId`, `idStatus`, `idNote`, `idSubmittedAt`, `idReviewedBy`, `idReviewedAt`
- `apartments`: `storiesMode`, `chatEnabled`; sub-collection `deposits`
- new: `chats/{id}` + `chats/{id}/messages`, `stories`
- `developers`: `team`, `tasks[]`
- ledger category `rounding` for split leftovers
- attachments owner paths: `chats/<id>`, `stories/<aptId>`, `ids/<uid>`

## Packages added
camera, google_mlkit_face_detection, tflite_flutter, image, archive, pdf,
syncfusion_flutter_pdf (PDF text import — Syncfusion community licence),
record, audioplayers, speech_to_text, gal.
Model: `assets/models/mobilefacenet.tflite` (5 MB, same model as CS Gawda).

## Native
- Android: CAMERA, RECORD_AUDIO, MODIFY_AUDIO_SETTINGS, WRITE_EXTERNAL_STORAGE (≤ API 29),
  `<queries>` RecognitionService.
- iOS: microphone, speech recognition, photo-library-add texts. ML Kit needs
  iOS 15.5+: in `ios/Podfile` set `platform :ios, '15.5'`.

## Honest notes
- Only syntax / import / string checks were run here (no Flutter SDK).
- National ID photos and chats live in Firestore under the stage-1 rules
  (any signed-in app session can read). Stage-2 rules per user/apartment are
  strongly recommended before real ID cards are uploaded.
- Online payment gateways (Paymob / Fawry) still need Cloud Functions (Blaze) — not built.
