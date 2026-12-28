#!/usr/bin/env bash
# Rules + both web apps + both APK builds, one after the other.
d="$(dirname "$0")"; rc=0
bash "$d/deploy_rules.sh" || rc=1
bash "$d/deploy_web.sh" all || rc=1
bash "$d/build_apks.sh" all || rc=1
bash "$d/links.sh"
exit $rc
