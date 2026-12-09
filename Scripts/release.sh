#!/bin/zsh
# Tests, builds, signs, notarizes, and checks a release of Peel from a committed tree, then prints the paths and
# SHA-256 checksums of its disk image, for people, and its zip, for Homebrew, and the path of its update feed.
#
# Signing uses Xcode's `archive` and `exportArchive`, which do what notarization requires: they add a secure
# timestamp and remove the `com.apple.security.get-task-allow` entitlement. Nothing is sent to Apple's notary
# service until the app is archived, exported, and checked.
#
# Requires a Developer ID Application certificate in the keychain and a notary profile, stored once with
#   xcrun notarytool store-credentials Peel --apple-id <you> --team-id 6R6J264YA2
# which prompts for the app-specific password, so the password stays out of the shell history, uv
# (`brew install uv`), which runs dmgbuild for the disk image's window, and the update key in the Keychain under the
# account peel, made once with Sparkle's `generate_keys --account peel`.
#
# Usage: zsh Scripts/release.sh [notary-profile]   (default profile: Peel)
set -euo pipefail
cd "$(dirname "$0")/.."

profile="${1:-Peel}"
build="build/Release"
# Spotlight leaves a folder whose name ends in .noindex alone. Launch Services must know no copy made here: two copies
# of one version can tie the helper to the wrong one.
work="$build/Peel.noindex"
archive="$work/Peel.xcarchive"
export_directory="$work/export"
app="$export_directory/Peel.app"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Every copy of an app under the build folder that Launch Services knows, a path a line. The list is read whole first,
# since `grep -q` on the pipe would end `lsregister` early, which `pipefail` reads as no copy.
copies_known() {
    local dump
    dump="$("$lsregister" -dump 2> /dev/null)" || true
    local -a paths=(${(f)"$(print -r -- "$dump" | sed -nE 's/^path: +(.+) \(0x[0-9a-f]+\)$/\1/p' | sort -u)"})
    local -a copies=(${(M)paths:#$PWD/$build/*.app})
    if (( ${#copies} )); then print -rl -- "${copies[@]}"; fi
}

# Takes out of Launch Services every copy it knows under the build folder, as Xcode's steps may register the ones
# they make. `lsregister -u` fails for a path it no longer holds, which the check at the end catches.
forget_copies() {
    local known
    for known in ${(f)"$(copies_known)"}; do
        "$lsregister" -u "$known" > /dev/null 2>&1 || true
    done
}

if ! command -v uv > /dev/null; then
    echo "REFUSED: uv is not installed, and the disk image needs it. Install it with: brew install uv"
    exit 1
fi

echo "== The tree"
if [ -n "$(git status --porcelain)" ]; then
    git status --short
    echo "REFUSED: the working tree has changes. Commit them or set them aside first."
    exit 1
fi

rm -rf "$build"
mkdir -p "$work"

echo "== Testing"
if ! swift test --package-path Packages/PeelCore --only-use-versions-from-resolved-file -Xswiftc -warnings-as-errors \
    > "$build/test.log" 2>&1; then
    grep -E "error:|✘" "$build/test.log" | head -20 || tail -20 "$build/test.log"
    echo "REFUSED: the tests failed. The whole log is $build/test.log"
    exit 1
fi
grep -E "Test run with" "$build/test.log" || true
ran=$(grep -oE "Test run with [0-9]+ tests" "$build/test.log" | tail -1 | grep -oE "[0-9]+")
least=$(awk '$1 == "PeelCore" { print $2 }' .github/test-floor.txt)
if [ "${ran:-0}" -lt "$least" ]; then
    echo "REFUSED: $ran tests ran, fewer than the $least .github/test-floor.txt names"
    exit 1
fi
echo "Run by hand too, as AGENTS.md says: PEEL_TEST_THIS_MAC=1 with SuggestedSelectionOnThisMacTests, and PeelUITests"

echo "== Sparkle"
zsh Scripts/build_sparkle.sh

echo "== Archiving"
# The output goes to a log, not through a pipe, so the `if` checks xcodebuild's own exit status. Pointer
# authentication is set here as well as in the project, since Xcode gives the Swift packages only the settings
# of the command line, and every binary imports them. So is macOS 26: a package that names no platform, such as
# swift-argument-parser, would be built for an older macOS, with its class data unsigned, and the linker then
# leaves the class data of the whole `peel` tool unsigned.
if ! xcodebuild archive \
    -project Peel.xcodeproj \
    -scheme Peel \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$archive" \
    -derivedDataPath "$build/DerivedData" \
    -onlyUsePackageVersionsFromResolvedFile \
    ENABLE_POINTER_AUTHENTICATION=YES \
    MACOSX_DEPLOYMENT_TARGET=26.0 \
    > "$build/archive.log" 2>&1
then
    grep -E "error:" "$build/archive.log" || tail -20 "$build/archive.log"
    echo "REFUSED: the archive failed. The whole log is $build/archive.log"
    exit 1
fi
if grep -q "warning:" "$build/archive.log"; then
    grep "warning:" "$build/archive.log"
    echo "REFUSED: the archive has warnings. The whole log is $build/archive.log"
    exit 1
fi
grep -E "ARCHIVE" "$build/archive.log" || true
if [ -n "$(git status --porcelain)" ]; then
    git status --short
    echo "REFUSED: building changed the working tree, such as a Package.resolved."
    exit 1
fi

forget_copies

echo "== Exporting with Developer ID"
cat > "$build/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>export</string>
	<key>method</key>
	<string>developer-id</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>6R6J264YA2</string>
</dict>
</plist>
PLIST
if ! xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$build/ExportOptions.plist" \
    -exportPath "$export_directory" \
    > "$build/export.log" 2>&1
then
    grep -E "error:" "$build/export.log" || tail -20 "$build/export.log"
    echo "REFUSED: the export failed. The whole log is $build/export.log"
    exit 1
fi
if grep -q "warning:" "$build/export.log"; then
    grep "warning:" "$build/export.log"
    echo "REFUSED: the export has warnings. The whole log is $build/export.log"
    exit 1
fi
grep -E "EXPORT" "$build/export.log" || true
forget_copies

echo "== What every program is signed with"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
# Each program, with the only entitlements it may carry: one that loosens the hardened runtime, such as
# `disable-library-validation`, would let other code run inside a program the helper trusts.
programs=(
    "$app" ""
    "$app/Contents/MacOS/PeelHelper" "com.apple.application-identifier"
    "$app/Contents/PlugIns/PeelFinder.appex" "com.apple.security.app-sandbox"
    "$app/Contents/Helpers/peel" "com.apple.application-identifier"
    "$sparkle" ""
    "$sparkle/Versions/B/Autoupdate" "com.apple.application-identifier"
    "$sparkle/Versions/B/Updater.app" ""
)
for binary allowed in "${programs[@]}"
do
    echo "-- $binary"
    [ -e "$binary" ] || { echo "   REFUSED: $binary is not there"; exit 1; }
    signature="$(codesign -d --verbose=2 "$binary" 2>&1)" \
        || { echo "   REFUSED: codesign cannot read $binary"; exit 1; }
    grep -E "Authority|TeamIdentifier|Timestamp|flags" <<< "$signature" || true
    # Notarization needs each of these, and an update Sparkle installs is checked against the same signature.
    [[ "$signature" == *"Authority=Developer ID Application: "*"(6R6J264YA2)"* ]] \
        || { echo "   REFUSED: $binary is not signed with Peel's Developer ID"; exit 1; }
    [[ "$signature" == *"flags="*"runtime"* ]] || { echo "   REFUSED: $binary lacks the hardened runtime"; exit 1; }
    [[ "$signature" == *"Timestamp="* ]] || { echo "   REFUSED: $binary has no secure timestamp"; exit 1; }
    # Stop if `codesign` cannot read the binary, since its entitlements then cannot be checked.
    entitlements="$(codesign -d --entitlements - --xml "$binary" 2>/dev/null)" \
        || { echo "   REFUSED: codesign cannot read $binary"; exit 1; }
    # Nothing that ships may be debuggable: `get-task-allow` lets any process of the same user take control of it.
    # Read whole before it is searched: with `pipefail`, a `grep -q` that stops at its match could end `plutil` with
    # SIGPIPE and turn the match into a pass. A binary with no entitlements prints nothing, which passes.
    printed="$(plutil -p - <<< "$entitlements" 2>/dev/null)" || true
    if [[ "$printed" == *get-task-allow* ]]; then
        echo "   REFUSED: $binary carries com.apple.security.get-task-allow"
        exit 1
    fi
    carried="$(sed -n 's/^  "\([^"]*\)" =>.*/\1/p' <<< "$printed" | sort | paste -sd ' ' -)"
    [[ "$carried" == "$allowed" ]] \
        || { echo "   REFUSED: $binary carries ${carried:-no entitlements}, and only ${allowed:-none} may be"; exit 1; }
done

# The requirement that lets an Apple Development build reach the helper is a Debug build's alone.
for binary in "$app/Contents/MacOS/Peel" "$app/Contents/MacOS/PeelHelper"; do
    if strings -a -arch all "$binary" | grep -q '100\.6\.1\.12'; then
        echo "REFUSED: $binary would let an Apple Development build reach the helper"
        exit 1
    fi
done

# Sparkle's XPC services are for sandboxed apps; Peel's build leaves them out, and nothing may bring them back.
[ -z "$(find "$sparkle" -name '*.xpc')" ] || { echo "REFUSED: Sparkle.framework carries XPC services"; exit 1; }

# Every program and library in the app, found rather than listed, so one added later is checked too.
executables=()
for file in ${(f)"$(find "$app" -type f -perm +111)"}; do
    [[ "$(file -b "$file")" == Mach-O* ]] && executables+=("$file")
done
for expected in MacOS/Peel MacOS/PeelHelper PlugIns/PeelFinder.appex/Contents/MacOS/PeelFinder Helpers/peel \
    Frameworks/Sparkle.framework/Versions/B/Sparkle Frameworks/Sparkle.framework/Versions/B/Autoupdate \
    Frameworks/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updater
do
    (( ${executables[(Ie)$app/Contents/$expected]} )) || { echo "REFUSED: $expected was not found"; exit 1; }
done

echo "== Architectures"
# arm64e is the slice with pointer authentication, which Apple silicon runs; arm64 and x86_64 are for the rest.
for executable in $executables
do
    archs="$(lipo -archs "$executable")" || { echo "REFUSED: lipo cannot read $executable"; exit 1; }
    for arch in arm64e arm64 x86_64; do
        [[ " $archs " == *" $arch "* ]] || { echo "REFUSED: $executable is built for $archs, without $arch"; exit 1; }
    done
done
echo "Every binary: arm64e, arm64, x86_64"

echo "== Weakly linked symbols"
zsh "${0:A:h}/check_weak_symbols.sh" "$app" || exit 1

echo "== Signed class data"
# In the arm64e slice, pointer authentication also signs each class's read-only data, which the Objective-C image
# info marks with its flag 0x10; one object built without it turns it off for the whole binary.
for executable in $executables
do
    flags="$(otool -arch arm64e -s __DATA_CONST __objc_imageinfo "$executable" | awk 'END { print $3 }')"
    [[ -n "$flags" ]] && (( 16#$flags & 16#10 )) || { echo "REFUSED: $executable has its class data unsigned"; exit 1; }
done
echo "Every binary: class data signed"

echo "== Languages"
# Every language in the project's `knownRegions` (besides `en` and `Base`) must ship in the app and in the Finder
# extension. Without this check, a language missing from the build would quietly fall back to English.
languages=(${(f)"$(sed -n '/knownRegions = (/,/);/p' Peel.xcodeproj/project.pbxproj | tr -d ' \t,;"' \
    | grep -vE '^(knownRegions=\(|\)|en|Base)$')"})
for language in $languages; do
    for bundle in "$app" "$app/Contents/PlugIns/PeelFinder.appex"; do
        [ -d "$bundle/Contents/Resources/$language.lproj" ] \
            || { echo "REFUSED: $bundle has no $language.lproj"; exit 1; }
    done
done
echo "${#languages} languages besides English: $languages"

echo "== Notarizing"
zip="$build/Peel.zip"
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"

echo "== Checks"
codesign --verify --deep --strict --verbose=2 "$app"
spctl -a -vvv -t exec "$app"
xcrun stapler validate "$app"
if ! syspolicy_check distribution "$app"; then
    echo "REFUSED: macOS would not open this app as it is."
    exit 1
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
build_number="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
# The commit these files were built from, which `check_release.swift` holds the release's tag to.
git rev-parse HEAD > "$build/Peel-$version.commit"
# Zip the app again after stapling, so the download carries its notarization ticket.
final="$build/Peel-$version.zip"
rm -f "$final"
ditto -c -k --keepParent "$app" "$final"

echo "== Disk image"
# Signed by the very certificate that signed the app, named by its SHA-1: `codesign` refuses a name that two
# certificates in the keychain share (`man codesign`), as an old Developer ID and its renewal do. Then notarized and
# stapled itself, so it opens without a warning.
certificates="$(mktemp -d)"
codesign -d --extract-certificates="$certificates/leaf" "$app" 2> /dev/null || true
identity="$(shasum -a 1 "$certificates/leaf0" 2> /dev/null | cut -d ' ' -f 1)" || true
rm -rf "$certificates"
[[ "$identity" =~ '^[0-9a-f]{40}$' ]] \
    || { echo "REFUSED: the certificate that signed the app could not be read"; exit 1; }
image="$build/Peel-$version.dmg"
zsh Scripts/make_dmg.sh "$app" "$image"
# What a person copies out of the image is checked as strictly as the app: an attribute the image added, such as a
# Finder flag, fails `codesign --verify --strict` on the installed copy.
mounted="$(mktemp -d)"
hdiutil attach -quiet -nobrowse -noautoopen -readonly -mountpoint "$mounted" "$image"
if ! codesign --verify --deep --strict --verbose=2 "$mounted/Peel.app"; then
    hdiutil detach -quiet "$mounted"
    echo "REFUSED: the app in the disk image fails a strict check of its signature"
    exit 1
fi
hdiutil detach -quiet "$mounted"
rmdir "$mounted"
codesign --sign "$identity" --timestamp "$image"
xcrun notarytool submit "$image" --keychain-profile "$profile" --wait
xcrun stapler staple "$image"
xcrun stapler validate "$image"
spctl -a -vvv -t open --context context:primary-signature "$image"

echo "== The update feed"
# Every copy of Peel reads appcast.xml from the latest release. It offers the disk image, signed with the key in the
# Keychain, whose prompt is the person's to answer; every update is critical, so Sparkle offers no Skip This Version;
# and its release notes are the changelog's entry, which Sparkle shows as Markdown, GitHub's alerts made bold lines.
feed="$build/feed"
download="https://github.com/TuguiDragos/Peel/releases/download/v$version/"
mkdir -p "$feed"
cp "$image" "$feed/"
awk -v heading="## $version (" '
    index($0, heading) == 1 { found = 1; next }
    found && /^## / { exit }
    found && /^> \[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]$/ {
        kind = substr($0, 5, length($0) - 5)
        $0 = "> **" substr(kind, 1, 1) tolower(substr(kind, 2)) "**"
    }
    found && (started || NF) { started = 1; lines[++count] = $0; if (NF) last = count }
    END { for (line = 1; line <= last; line++) print lines[line] }
' CHANGELOG.md > "$feed/Peel-$version.md"
[ -s "$feed/Peel-$version.md" ] || { echo "REFUSED: CHANGELOG.md has no entry for $version"; exit 1; }
build/SparkleTools/Build/Products/Release/generate_appcast --account peel --critical-update-version "" \
    --embed-release-notes --download-url-prefix "$download" "$feed"
swift Scripts/check_appcast.swift "$feed/appcast.xml" "$app" "$image" "$download"

forget_copies
# A copy no longer on the disk is a record nothing can open; one still there could take the helper from the copy in use.
still=()
for known in ${(f)"$(copies_known)"}; do
    if [[ -e "$known" ]]; then
        still+=("$known")
    else
        echo "Launch Services still lists $known, which is no longer on the disk, so nothing can open it"
    fi
done
if (( ${#still} )); then
    print -rl -- "${still[@]}"
    echo "REFUSED: Launch Services still knows a copy of Peel under $build, beside the one in use"
    exit 1
fi

echo "== Made"
echo "Peel $version ($build_number)"
for made in "$image" "$final"; do
    echo "$made"
    shasum -a 256 "$made"
done
echo "$feed/appcast.xml"
echo "The symbols, for reports of a crash: $archive/dSYMs"
echo "Once these are on the release, on its draft and again once it is published:"
echo "swift Scripts/check_release.swift $version $build"
