#!/bin/bash
# make-app.sh: put Mac Throttle in your Applications folder, with its icon. No sudo. install-login-item.sh runs it.
# Usage: ./make-app.sh            make it, or renew it after a build
#        ./make-app.sh --path     print where its program is
#        ./make-app.sh --remove   delete it
# The app is a copy of MacThrottleMenu. The scripts stay in this folder, and the app is told where that is.
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
apps=${THROTTLE_APPS:-}
if [[ -z $apps ]]; then if [[ -w /Applications ]]; then apps=/Applications; else apps=$HOME/Applications; fi; fi
app="$apps/Mac Throttle.app"
program="$app/Contents/MacOS/MacThrottleMenu"
# The name its settings are kept under. It is the program's name, so they stay as they were before there was an app.
id=MacThrottleMenu

ours() { [[ $(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null) == "$id" ]]; }

case ${1:-} in
  --path) echo "$program"; exit 0 ;;
  --remove) if ours; then rm -rf "$app"; echo "Deleted $app."; fi; exit 0 ;;
  "") ;;
  *) echo "usage: make-app.sh [--path|--remove]" >&2; exit 2 ;;
esac

[[ -x $dir/MacThrottleMenu ]] || { echo "Build it first: swiftc -O MacThrottleMenu.swift -o MacThrottleMenu" >&2; exit 1; }
[[ ! -e $app ]] || ours || { echo "$app is another app, so it is left alone." >&2; exit 1; }
# Nothing to do if it is newer than the build and the icon, and knows this folder.
if [[ -x $program && $program -nt $dir/MacThrottleMenu && $program -nt $dir/icon/AppIcon.icns && $(defaults read "$app/Contents/Info" ThrottleFolder 2>/dev/null) == "$dir" ]]; then exit 0; fi

mkdir -p "$apps"
work=$(mktemp -d "$apps/.throttle-app.XXXXXX")
trap 'rm -rf "$work"' EXIT
new="$work/Mac Throttle.app"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$dir/MacThrottleMenu" "$new/Contents/MacOS/MacThrottleMenu"
cp "$dir/icon/AppIcon.icns" "$new/Contents/Resources/AppIcon.icns"
info="$new/Contents/Info.plist"
plutil -create xml1 "$info"
for pair in CFBundleName="Mac Throttle" CFBundleDisplayName="Mac Throttle" CFBundleIdentifier="$id" CFBundleExecutable=MacThrottleMenu \
    CFBundlePackageType=APPL CFBundleIconFile=AppIcon CFBundleShortVersionString=1.0 CFBundleVersion=1 LSMinimumSystemVersion=27.0 ThrottleFolder="$dir"; do
  plutil -insert "${pair%%=*}" -string "${pair#*=}" "$info"
done
plutil -insert LSUIElement -bool true "$info"   # in the menu bar, not in the Dock
plutil -insert NSHighResolutionCapable -bool true "$info"
codesign --force --sign - "$new" 2>/dev/null
# Moved aside and not overwritten: macOS stops a program whose file changes under it.
[[ ! -e $app ]] || mv "$app" "$work/old.app"
mv "$new" "$app"
touch "$app"   # Finder reads the icon again
echo "Mac Throttle is in $apps."
