#!/usr/bin/env bash
# Download the APKs of the LAST successful build (no new build):  latest_apks.sh [app|admin|all]
. "$(dirname "$0")/config.sh"; need_gh
for t in $(targets "${1:-all}"); do
  repo=$(repo_of $t)
  id=$(gh run list -R "$repo" --workflow android-apk.yml --status success --limit 1 --json databaseId -q '.[0].databaseId // empty')
  [ -n "$id" ] || { echo "$t: no successful APK build yet"; continue; }
  n=$(gh run view "$id" -R "$repo" --json number -q .number)
  dest="$APK_DIR/$t-$n"; mkdir -p "$dest"
  gh run download "$id" -R "$repo" -D "$dest" || true
  find "$dest" -type f \( -name '*.apk' -o -name '*.aab' \) -exec mv -f {} "$dest"/ \; 2>/dev/null || true
  find "$dest" -mindepth 1 -type d -empty -delete
  echo "== $t (run $n)"; ls -lh "$dest"
done
