#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
out="$root/.build"
a="$out/CodexDeck.app/Contents"
v="$out/vendor"
mkdir -p "$v" "$out/AppIcon.iconset" "$a/MacOS" "$a/Helpers" "$a/Resources" dist
if [[ ! -f "$v/CLIProxyAPI.tar.gz" ]]; then
    curl --fail --show-error --location --retry 3 -o "$v/CLIProxyAPI.download" "https://github.com/router-for-me/CLIProxyAPI/releases/download/v8.0.53/CLIProxyAPI_8.0.53_darwin_aarch64.tar.gz"
    mv "$v/CLIProxyAPI.download" "$v/CLIProxyAPI.tar.gz"
fi
(cd "$v"; echo "24a9116a9be459e9d1df5a9792eca17f04c0bb8505584d40c5b255565d07186f  CLIProxyAPI.tar.gz" | shasum -a 256 -c -; tar -xzf CLIProxyAPI.tar.gz cli-proxy-api LICENSE)
cmp "$v/LICENSE" ThirdParty/CLIProxyAPI-LICENSE.txt
cp "$v/cli-proxy-api" "$a/Helpers/"
cp ThirdParty/*.txt "$a/Resources/"
cp Sources/Info.plist "$a/"
cp Sources/Guide*.txt "$a/Resources/"
cp Sources/Icon.swift.in "$out/IconBuilder.swift"
swift "$out/IconBuilder.swift" "$out/AppIcon.iconset"
iconutil -c icns "$out/AppIcon.iconset" -o "$a/Resources/AppIcon.icns"
swiftc -swift-version 5 -target arm64-apple-macos14.0 -O -file-prefix-map "$root=." Sources/*.swift -o "$a/MacOS/CodexDeck"
for component in "$a/Helpers/cli-proxy-api" "$out/CodexDeck.app"; do
    codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime "$component"
done
codesign --verify --strict --deep "$out/CodexDeck.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$a/Info.plist")
archive="CodexDeck-v${version%.0.0}-arm64.zip"
ditto -c -k --keepParent --norsrc "$out/CodexDeck.app" "$out/$archive"
mv "$out/$archive" dist/
(cd dist; shasum -a 256 "$archive" > SHA256SUMS)
