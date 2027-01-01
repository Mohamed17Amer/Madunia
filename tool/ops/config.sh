#!/usr/bin/env bash
# Shared settings + helpers for the ops scripts (sourced by every script here).
# The production branch is pinned in .github/workflows (release/madunia-v5): only it deploys.
# To move production to another branch, change it there AND here.
set -euo pipefail

APP_REPO=Mohamed17Amer/Madunia
ADMIN_REPO=Mohamed17Amer/madunia_admin
APP_BRANCH=${APP_BRANCH:-release/madunia-v5}          # working branch: every push here goes live
ADMIN_BRANCH=${ADMIN_BRANCH:-release/madunia-admin}
APP_DIR=${APP_DIR:-$HOME/madunia-release}
ADMIN_DIR=${ADMIN_DIR:-$HOME/madunia_admin}
APP_URL=https://mdunia-4de29.web.app
ADMIN_URL=https://mdunia-admin.web.app
APK_DIR=${APK_DIR:-$HOME/Downloads/madunia-apks}

need_gh() {
  command -v gh >/dev/null || { echo "Install the GitHub CLI: https://cli.github.com"; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login"; exit 1; }
}

# repo_of app|admin  /  branch_of app|admin  /  url_of app|admin
repo_of()   { [ "$1" = admin ] && echo "$ADMIN_REPO"   || echo "$APP_REPO"; }
branch_of() { [ "$1" = admin ] && echo "$ADMIN_BRANCH" || echo "$APP_BRANCH"; }
url_of()    { [ "$1" = admin ] && echo "$ADMIN_URL"    || echo "$APP_URL"; }
# The admin app was retired (Jan 2027): "all" means the app only; "admin" still works by name.
targets()   { case "${1:-all}" in admin) echo admin;; *) echo app;; esac; }

# start_workflow REPO WORKFLOW_FILE BRANCH [-f key=value ...]  -> prints the new run id
start_workflow() {
  local repo=$1 wf=$2 ref=$3; shift 3
  local since id=""
  since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  gh workflow run "$wf" -R "$repo" --ref "$ref" "$@" >/dev/null
  for _ in $(seq 1 30); do
    sleep 3
    id=$(gh run list -R "$repo" --workflow "$wf" --branch "$ref" --event workflow_dispatch --limit 5 \
          --json databaseId,createdAt -q "[.[] | select(.createdAt >= \"$since\")][0].databaseId // empty")
    [ -n "$id" ] && break
  done
  [ -n "$id" ] || { echo "Could not find the new run of $wf on $repo" >&2; return 1; }
  echo "$id"
}

# wait_run REPO RUN_ID  -> waits; on failure prints the end of the failed log
wait_run() {
  local repo=$1 id=$2
  echo "Waiting for https://github.com/$repo/actions/runs/$id ..."
  if gh run watch "$id" -R "$repo" --exit-status --interval 20 >/dev/null 2>&1; then
    echo "run $id: success"; return 0
  fi
  echo "run $id: FAILED. Last lines of the log:"
  gh run view "$id" -R "$repo" --log-failed 2>/dev/null | tail -60
  return 1
}

# health URL  -> site answers 200? which commit is live?
health() {
  local url=$1 code build
  code=$(curl -s -o /dev/null -w '%{http_code}' "$url/" || echo 000)
  build=$(curl -fsS "$url/build.txt?t=$(date +%s)" 2>/dev/null || echo "?")
  echo "$url -> http $code, live commit ${build:0:7}"
  [ "$code" = 200 ]
}
