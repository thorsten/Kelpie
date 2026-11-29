#!/bin/sh
# Build phase of both apps: writes the git commit the build was made from into the
# built Info.plist (key KelpieCommit), so a running app can say which state it is.
# A "+" marks a build from a working tree with uncommitted changes.
set -eu

PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
COMMIT="$(git -C "${SRCROOT}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [ "$COMMIT" != unknown ] && [ -n "$(git -C "${SRCROOT}" status --porcelain 2>/dev/null)" ]; then
  COMMIT="${COMMIT}+"
fi

/usr/libexec/PlistBuddy -c "Delete :KelpieCommit" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :KelpieCommit string ${COMMIT}" "$PLIST"
echo "Stamped ${COMMIT} into ${PLIST}"
