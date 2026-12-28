#!/usr/bin/env bash
# Publish the web app(s) now from the working branch:  deploy_web.sh [app|admin|all]
. "$(dirname "$0")/config.sh"; need_gh
rc=0
for t in $(targets "${1:-all}"); do
  repo=$(repo_of $t); br=$(branch_of $t)
  echo "== web $t ($repo @ $br)"
  id=$(start_workflow "$repo" web-firebase.yml "$br") && wait_run "$repo" "$id" || rc=1
  health "$(url_of $t)" || rc=1
done
exit $rc
