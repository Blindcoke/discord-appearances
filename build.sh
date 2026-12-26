#!/bin/zsh
# Builds build/Discord Appearances.app
set -e
cd "${0:A:h}"
A="build/Discord Appearances.app/Contents"
mkdir -p "$A/MacOS"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift -o "$A/MacOS/DiscordAppearances"
cp Info.plist "$A/Info.plist"
codesign --force --sign - "build/Discord Appearances.app"
echo "Built build/Discord Appearances.app"
