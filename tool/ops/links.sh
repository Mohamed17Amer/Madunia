#!/usr/bin/env bash
# Every useful link + a quick health check.
. "$(dirname "$0")/config.sh"
echo "App (web):     $APP_URL"
echo "Admin (web):   $ADMIN_URL"
echo "App actions:   https://github.com/$APP_REPO/actions"
echo "Admin actions: https://github.com/$ADMIN_REPO/actions"
echo "Firebase:      https://console.firebase.google.com/project/mdunia-4de29/overview"
echo "Rules:         https://console.firebase.google.com/project/mdunia-4de29/firestore/rules"
echo "APKs folder:   $APK_DIR"
echo
health "$APP_URL" || true
health "$ADMIN_URL" || true
