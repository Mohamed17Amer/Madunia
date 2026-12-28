# Automation (GitHub Actions + ops scripts)

## Workflows (`.github/workflows/`)
- `ci-flutter.yml` — every push to `release/**`, `feature/**`, `main` and every PR: `check_dart.py`, `flutter analyze --no-fatal-infos`, `flutter test`. Was limited to `main`/`feature/madunia-v3`, so nothing on `release/madunia-v5` had been checked since 15 Dec.
- `android-apk.yml` — push to `release/**`/`main`, tags, by hand. Full + Lite × arm64/armv7/universal; signed AAB when the release-key secrets exist (debug key + warning otherwise). The key is written on the runner only and removed at the end. Artifact `madunia-apk-<run>`.
- `web-firebase.yml` — push to `release/**` (not docs-only) and by hand: `flutter build web`, deploy to Firebase Hosting (live), then checks `https://mdunia-4de29.web.app/build.txt` equals the commit.
- `firestore-rules.yml` — when `firestore.rules`/`firebase.json` change on `release/**`, and by hand.

## Ops scripts (`tool/ops/`)
See `tool/ops/README.md`. They cover this repo and `madunia_admin`.

## Not tried yet
- The first deploy runs after the merge; the result is in the reply of that round.
- Release signing on CI needs the 4 key secrets.
