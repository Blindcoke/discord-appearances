#!/bin/zsh
# Builds build/Discord Appearances.app
set -e
cd "${0:A:h}"
A="build/Discord Appearances.app/Contents"
mkdir -p "$A/MacOS"
swift build -c release
cp "$(swift build -c release --show-bin-path)/DiscordAppearances" "$A/MacOS/"
cp Info.plist "$A/Info.plist"
codesign --force --sign - "build/Discord Appearances.app"
echo "Built build/Discord Appearances.app"
