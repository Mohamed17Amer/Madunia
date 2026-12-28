#!/usr/bin/env bash
# Build the APKs on GitHub and download them:  build_apks.sh [app|admin|all]
# Files land in ~/Downloads/madunia-apks/<app|admin>-<run number>/
. "$(dirname "$0")/config.sh"; need_gh
rc=0
for t in $(targets "${1:-all}"); do
  repo=$(repo_of $t); br=$(branch_of $t)
  echo "== APK $t ($repo @ $br)"
  if id=$(start_workflow "$repo" android-apk.yml "$br") && wait_run "$repo" "$id"; then
    n=$(gh run view "$id" -R "$repo" --json number -q .number)
    dest="$APK_DIR/$t-$n"; mkdir -p "$dest"
    for i in 1 2 3; do gh run download "$id" -R "$repo" -D "$dest" && break; echo "download failed, retry $i"; sleep 5; done
    find "$dest" -type f \( -name '*.apk' -o -name '*.aab' \) -exec mv -f {} "$dest"/ \; 2>/dev/null || true
    find "$dest" -mindepth 1 -type d -empty -delete
    ls -lh "$dest"
  else rc=1; fi
done
command -v xdg-open >/dev/null && [ -d "$APK_DIR" ] && xdg-open "$APK_DIR" >/dev/null 2>&1 || true
exit $rc
