#!/bin/zsh
# Builds "build/Stance Cursor.app" and installs it to ~/Applications.
# Use --no-install to only build.
set -e
cd "$(dirname "$0")"

if [[ $# -gt 1 || ( $# -eq 1 && $1 != --no-install ) ]]; then
    echo "usage: ./build.sh [--no-install]" >&2
    exit 2
fi

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release $ARCHS
BIN=$(swift build -c release $ARCHS --show-bin-path)

APP="build/Stance Cursor.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/StanceCursor" "$APP/Contents/MacOS/"
for folder in Cars Sounds; do
    if [[ -d $folder ]]; then cp -R $folder "$APP/Contents/Resources/"; fi
done
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Stance Cursor</string>
<key>CFBundleIdentifier</key><string>com.saibapawa.StanceCursor</string>
<key>CFBundleExecutable</key><string>StanceCursor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
# Tests the bundled cars; a failure stops here, before anything is installed.
"$APP/Contents/MacOS/StanceCursor" --selftest

if [[ $1 == --no-install ]]; then exit 0; fi

pkill -x StanceCursor || true
DEST="$HOME/Applications/Stance Cursor.app"
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "Installed $DEST"
