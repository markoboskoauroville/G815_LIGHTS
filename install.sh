#!/bin/sh
# install.sh (v40): GitHub's Latest release into /Applications, signed "Mantra Apps", and the login agent that starts it.
# Nothing is compiled on the Mac (MANTRA_MANIFEST modules/compile-on-github.md).
set -e
cd "$(dirname "$0")"
L=community.auroville.g815lights; P=~/Library/LaunchAgents/$L.plist; A="/Applications/G815 Lights.app"
T=$(mktemp -d)
gh release download --repo markoboskoauroville/G815_LIGHTS --pattern G815-Lights.zip --dir "$T"
ditto -x -k "$T/G815-Lights.zip" "$T"
codesign --force --deep -s "Mantra Apps" "$T/G815 Lights.app"
launchctl bootout gui/$(id -u)/$L 2>/dev/null || true
osascript -e 'quit app id "community.auroville.g815lights"' 2>/dev/null || true
sleep 1
rm -rf "$A"; ditto "$T/G815 Lights.app" "$A"; rm -rf "$T"
cp $L.plist "$P"
launchctl bootstrap gui/$(id -u) "$P"
echo "installed and started: $A, login agent $P"
