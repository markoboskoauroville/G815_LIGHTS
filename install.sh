#!/bin/sh
# install.sh (v46): built on this Mac (MANTRA_MANIFEST boot/rules/built-on-this-mac.md), signed "Mantra Apps", into
# /Applications, and the login agent that starts it.
set -e
cd "$(dirname "$0")"
L=community.auroville.g815lights; P=~/Library/LaunchAgents/$L.plist; A="/Applications/G815 Lights.app"
sh build.sh
launchctl bootout gui/$(id -u)/$L 2>/dev/null || true
osascript -e 'quit app id "community.auroville.g815lights"' 2>/dev/null || true
sleep 1
rm -rf "$A"; ditto "build/G815 Lights.app" "$A"
cp $L.plist "$P"
launchctl bootstrap gui/$(id -u) "$P"
echo "installed and started: $A, login agent $P"
