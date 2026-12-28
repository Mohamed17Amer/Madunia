#!/usr/bin/env bash
# Push the current branch of the local clones (app and admin). A push to the working branch goes live.
. "$(dirname "$0")/config.sh"
for d in "$APP_DIR" "$ADMIN_DIR"; do
  [ -d "$d/.git" ] || { echo "skip $d (not a git clone)"; continue; }
  br=$(git -C "$d" rev-parse --abbrev-ref HEAD)
  [ "$br" = main ] && { echo "$d is on main: not pushing (use a release/feature branch)"; continue; }
  echo "== $d ($br)"; git -C "$d" push -u origin "$br"
done
