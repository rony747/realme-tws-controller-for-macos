#!/bin/sh
# Build Buds Menu.app, ad-hoc sign it, and (with `install`) copy it to /Applications.
set -eu
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/BudsMenu"

APP="Buds Menu.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BudsMenu"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/" || true
codesign --force --sign - --options runtime --entitlements Resources/BudsMenu.entitlements \
    --identifier local.rony747.budsmenu "$APP"
echo "built $APP"

if [ "${1:-}" = "install" ]; then
    pkill -x BudsMenu 2>/dev/null || true
    rm -rf "/Applications/$APP"
    cp -R "$APP" /Applications/
    echo "installed /Applications/$APP"
    APPS_DIR="/Volumes/Dev Drive/apps"
    if [ -d "$APPS_DIR" ]; then
        rm -rf "$APPS_DIR/$APP"
        cp -R "$APP" "$APPS_DIR/"
        echo "copied to $APPS_DIR/$APP"
    fi
fi
