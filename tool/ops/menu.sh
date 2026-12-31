#!/usr/bin/env bash
# Numbered menu for all the ops scripts.
d="$(cd "$(dirname "$0")" && pwd)"
while true; do
  cat <<M

  Madunia ops
  1) Actions status          6) Download last APKs (no build)
  2) Publish web (both)      7) Push local branches
  3) Publish web (app)       8) Links + health
  4) Publish rules           9) Everything (rules + web + APKs)
  f) Deploy functions
  5) Build + download APKs   0) Exit
M
  read -rp "> " c
  case "$c" in
    1) bash "$d/actions_status.sh";; 2) bash "$d/deploy_web.sh" all;; 3) bash "$d/deploy_web.sh" app;;
    4) bash "$d/deploy_rules.sh";; f) bash "$d/deploy_functions.sh";; 5) bash "$d/build_apks.sh" all;; 6) bash "$d/latest_apks.sh" all;;
    7) bash "$d/push_github.sh";; 8) bash "$d/links.sh";; 9) bash "$d/deploy_all.sh";; 0|q) exit 0;;
    *) echo "?";;
  esac
done
