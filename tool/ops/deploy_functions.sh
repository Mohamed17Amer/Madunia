#!/usr/bin/env bash
# Deploy the sign-in Cloud Functions now (normally automatic when functions/ changes).
. "$(dirname "$0")/config.sh"; need_gh
id=$(start_workflow "$APP_REPO" functions-deploy.yml "$APP_BRANCH")
wait_run "$APP_REPO" "$id"
