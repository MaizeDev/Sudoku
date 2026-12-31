#!/bin/bash
# Local archives only. Never upload, register devices, or update provisioning profiles.
set -euo pipefail
cd "$(dirname "$0")/.."
platform=${1:-ios}
mode=${2:-signed}
team_identifier=${TEAM_IDENTIFIER:-6N54G8P95S}
case "$platform" in
  ios) destination='generic/platform=iOS'; minimum=MinimumOSVersion ;;
  macos) destination='platform=macOS'; minimum=LSMinimumSystemVersion ;;
  *) echo 'Expected ios or macos' >&2; exit 2 ;;
esac
args=()
case "$mode" in
  signed|export) ;;
  unsigned) args+=(CODE_SIGNING_ALLOWED=NO) ;;
  *) echo 'Expected signed, unsigned or export' >&2; exit 2 ;;
esac
if [[ -n ${BUILD_NUMBER:-} ]]; then
  [[ $BUILD_NUMBER =~ ^[1-9][0-9]*$ ]] || { echo 'Invalid BUILD_NUMBER' >&2; exit 2; }
  args+=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER")
fi
out=$(mktemp -d "${TMPDIR:-/tmp}/Sudoku-$platform.XXXXXX")
echo "Local artifacts: $out"
archive="$out/SudokuGame.xcarchive"
build_cmd=(xcodebuild -scheme SudokuGame -configuration Release -destination "$destination" \
  -derivedDataPath "$out/DerivedData" -archivePath "$archive")
if ((${#args[@]})); then
  build_cmd+=("${args[@]}")
fi
"${build_cmd[@]}" archive 2>&1 | tee "$out/archive.log"
if grep -E '\.swift:[0-9]+:[0-9]+: warning:|Skipping duplicate build file|Multiple commands produce' "$out/archive.log"; then
  echo 'Resolve build warnings before release.' >&2; exit 1
fi
app="$archive/Products/Applications/SudokuGame.app"
resources="$app"; info="$app/Info.plist"
if [[ $platform == macos ]]; then resources="$app/Contents/Resources"; info="$app/Contents/Info.plist"; fi
read_key() { plutil -extract "$1" raw "$info"; }
[[ $(read_key CFBundleIdentifier) == com.wheat.SudokuGame && $(read_key "$minimum") == 27.2 ]]
if [[ -n ${BUILD_NUMBER:-} ]]; then [[ $(read_key CFBundleVersion) == "$BUILD_NUMBER" ]]; fi
if [[ $platform == ios ]]; then
  [[ $(read_key UIDeviceFamily.0) == 1 && $(read_key UIDeviceFamily.1) == 2 ]]
  if read_key UIDeviceFamily.2 >/dev/null 2>&1; then exit 1; fi
fi
for f in puzzles.json PrivacyInfo.xcprivacy; do
  [[ -f "$resources/$f" && $(find "$app" -name "$f" | wc -l) -eq 1 ]] || { echo "Missing or duplicate: $f" >&2; exit 1; }
done
for f in technique-examples.json techniques-patterns.json; do
  matches=$(find "$app" -name "$f" -print)
  [[ -z "$matches" ]] || { echo "Test fixture in release app: $matches" >&2; exit 1; }
done
plutil -lint "$resources/PrivacyInfo.xcprivacy"
if [[ $mode != unsigned ]]; then
  codesign --verify --deep --strict --verbose=2 "$app"
  codesign -d --verbose=4 "$app" 2>&1 | tee "$out/signature.log"
  grep -Fxq "TeamIdentifier=${team_identifier}" "$out/signature.log" || { echo "Unexpected signing team: expected $team_identifier" >&2; exit 1; }
fi
if [[ $mode == export ]]; then
  xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/export" \
    -exportOptionsPlist tools/ExportOptions-Local.plist 2>&1 | tee "$out/export.log"
fi
echo "Verified $platform ($mode): $(read_key CFBundleShortVersionString) build $(read_key CFBundleVersion), minimum $(read_key "$minimum")"
