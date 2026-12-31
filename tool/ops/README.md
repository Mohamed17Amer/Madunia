# Madunia ops scripts

Run from the app repo folder (`~/madunia-release`). They need the GitHub CLI (`gh auth login` once).
Everything runs on GitHub Actions; nothing here needs Flutter, Firebase CLI or keys on your laptop.

| Command | What it does |
|---|---|
| `bash tool/ops/menu.sh` | Numbered menu for everything below |
| `bash tool/ops/actions_status.sh` | Last runs of the app and the admin repos |
| `bash tool/ops/deploy_web.sh [app\|admin\|all]` | Publishes the web app(s) from the working branch, waits, checks the site serves the new commit |
| `bash tool/ops/deploy_functions.sh` | Deploys the sign-in Cloud Functions (also automatic when `functions/` changes) |
| `bash tool/ops/deploy_rules.sh` | Publishes `firestore.rules` (also automatic when the file changes) |
| `bash tool/ops/build_apks.sh [app\|admin\|all]` | Builds on GitHub, downloads to `~/Downloads/madunia-apks/<app\|admin>-<run>/` |
| `bash tool/ops/latest_apks.sh [app\|admin\|all]` | Downloads the last successful build, no new build |
| `bash tool/ops/push_github.sh` | Pushes the current branch of `~/madunia-release` and `~/madunia_admin` (never main) |
| `bash tool/ops/links.sh` | Links + health of both sites |
| `bash tool/ops/deploy_all.sh` | Rules + both webs + both APK builds |

Settings live in `config.sh` (repos, working branches, local folders, URLs). Override one for a single run:
`APP_BRANCH=release/madunia-v7 bash tool/ops/deploy_web.sh app`

## What happens automatically
- **Any push to `release/**`** (app: `release/madunia-v5`, admin: `release/madunia-admin`):
  CI (analyze + tests), APKs, and the web goes live. Docs-only pushes (`docs/`, `*.md`) skip builds and deploys.
- **`firestore.rules` changed on `release/**`**: the rules are published (Firebase rejects a rule that does not compile).
- **Tag `v1.2.3`**: the APKs (and the AAB when signed) are attached to a GitHub Release.
- **New work** goes on `feature/<name>`; when its CI passes it is merged into the working branch with
  `git merge --no-ff` (never with `[skip ci]` in the merge commit, or nothing deploys).

## Secrets (GitHub > Settings > Secrets > Actions)
| Secret | Used by | Without it |
|---|---|---|
| `FIREBASE_SERVICE_ACCOUNT` | web + rules (both repos) | web/rules deploy fails with a clear message |
| `ANDROID_KEYSTORE_BASE64`, `KEY_ALIAS`, `KEY_PASSWORD`, `STORE_PASSWORD` | app APK + AAB | debug-signed APKs, no AAB, warning |

The service account needs: Firebase Hosting Admin, Firebase Rules Admin, API Keys Viewer, Service Account User.
