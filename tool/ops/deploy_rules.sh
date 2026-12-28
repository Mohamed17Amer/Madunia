#!/usr/bin/env bash
# Publish firestore.rules from the app working branch (normally automatic when the file changes).
. "$(dirname "$0")/config.sh"; need_gh
id=$(start_workflow "$APP_REPO" firestore-rules.yml "$APP_BRANCH")
wait_run "$APP_REPO" "$id"
