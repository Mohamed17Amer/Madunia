#!/usr/bin/env bash
# Latest GitHub Actions runs of both repos.
. "$(dirname "$0")/config.sh"; need_gh
for repo in "$APP_REPO" "$ADMIN_REPO"; do
  echo "== $repo"; gh run list -R "$repo" --limit "${1:-8}"; echo
done
