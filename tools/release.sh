#!/bin/bash
# Prepare the signed Sparkle channel without publishing anything.
set -euo pipefail
cd "$(dirname "$0")/.."
app=".build/unified/meo 语音输入.app"
pl="$app/Contents/Info.plist"
codesign --verify --strict --deep "$app"
read_plist() { plutil -extract "$1" raw "$pl"; }
account="$(read_plist CFBundleIdentifier)"
version="$(read_plist CFBundleShortVersionString)"
build="$(read_plist CFBundleVersion)"
feed="$(read_plist SUFeedURL)"
test "$(read_plist SUPublicEDKey)" = "$(.build/sparkle/bin/generate_keys --account "$account" -p)"
dir=".build/release/$version"
mkdir -p .build/release
mkdir "$dir"
file="MeoVoice-$version.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$dir/$file"
unzip -tq "$dir/$file"
sig="$(.build/sparkle/bin/sign_update --account "$account" -p "$dir/$file")"
.build/sparkle/bin/sign_update --account "$account" --verify "$dir/$file" "$sig"
(cd "$dir";shasum -a 256 "$file" > SHA256SUMS)
cat > "$dir/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>meo 语音输入</title><sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
<item><title>meo 语音输入 $version</title>
<pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
<sparkle:version>$build</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>$(read_plist LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
<enclosure url="${feed%/*}/$file" sparkle:edSignature="$sig" length="$(stat -f%z "$dir/$file")" type="application/octet-stream"/>
</item></channel></rss>
XML
.build/sparkle/bin/sign_update --account "$account" "$dir/appcast.xml"
.build/sparkle/bin/sign_update --account "$account" --verify "$dir/appcast.xml"
echo "$dir"
