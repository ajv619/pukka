#!/bin/bash
# Cleans the Poppins TTF extended attributes (Google Fonts downloads
# carry com.apple.quarantine which confuses codesign), regenerates the
# Xcode project (so Resources/Fonts/ is picked up as a group of regular
# resource files instead of a synced folder reference), and opens it in
# Xcode. Double-click this file from Finder — macOS will run it in a
# Terminal window automatically.

set -e
cd "$(dirname "$0")"

echo "==> Clearing extended attributes on Resources/ ..."
if [ -d "Pukka/Resources" ]; then
  /usr/bin/xattr -cr Pukka/Resources || true
fi

echo "==> Looking for xcodegen..."
XG=""
for p in /opt/homebrew/bin/xcodegen /usr/local/bin/xcodegen "$(command -v xcodegen 2>/dev/null)"; do
  if [ -x "$p" ]; then XG="$p"; break; fi
done

if [ -z "$XG" ]; then
  echo "xcodegen not found. Install with: brew install xcodegen"
  echo "Press Enter to close this window..."
  read -r
  exit 1
fi

echo "==> Running xcodegen ($XG)..."
"$XG" generate

echo "==> Wiping DerivedData for Pukka so the stale signed build is gone..."
DERIVED="$HOME/Library/Developer/Xcode/DerivedData"
if [ -d "$DERIVED" ]; then
  rm -rf "$DERIVED"/Pukka-*
fi

echo "==> Opening Pukka.xcodeproj in Xcode..."
open Pukka.xcodeproj

echo ""
echo "Done. In Xcode: hit Cmd+R to build and run."
echo "You can close this window."
