#!/usr/bin/env bash
# Creates (or fixes up) the android/ and ios/ folders. Safe to run again.
# Usage, from the app/ folder:   bash tool/prepare_platforms.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d ios ] || [ ! -d android ]; then
  flutter create . --project-name repeatx --org com.neemaygupta --platforms android,ios
fi
rm -f test/widget_test.dart   # template test targets a counter app we don't have

# iOS: on-device text recognition (ML Kit) needs iOS 15.5 or newer.
IOS_MIN=15.5
if [ -f ios/Runner.xcodeproj/project.pbxproj ]; then
  sed -i.bak -E "s/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;/IPHONEOS_DEPLOYMENT_TARGET = ${IOS_MIN};/g" ios/Runner.xcodeproj/project.pbxproj
  rm -f ios/Runner.xcodeproj/project.pbxproj.bak
fi
if [ -f ios/Podfile ]; then
  sed -i.bak -E "s/^#? *platform :ios, '[0-9.]+'/platform :ios, '${IOS_MIN}'/" ios/Podfile
  rm -f ios/Podfile.bak
fi
[ -f ios/Flutter/AppFrameworkInfo.plist ] && perl -0pi -e "s#(<key>MinimumOSVersion</key>\\s*<string>)[^<]*(</string>)#\${1}${IOS_MIN}\${2}#" ios/Flutter/AppFrameworkInfo.plist
# App name under the icon.
PLIST=ios/Runner/Info.plist
[ -f "$PLIST" ] && perl -0pi -e 's#(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)#${1}RepeatX${2}#' "$PLIST"
# Camera and photo access (snapping or picking question papers).
add_plist_key() {
  [ -f "$PLIST" ] || return 0
  grep -q "<key>$1</key>" "$PLIST" && return 0
  perl -0pi -e "s#<dict>#<dict>\n\t<key>$1</key>\n\t<string>$2</string>#" "$PLIST"
}
add_plist_key NSCameraUsageDescription "RepeatX uses the camera to photograph question papers and notes."
add_plist_key NSPhotoLibraryUsageDescription "RepeatX reads photos of question papers and notes you choose."

# Android: the release lint crashes inside file_selector_android (a lint bug,
# NoSuchMethodError in JavaDocParser). Skip only that lint pass.
f=android/build.gradle.kts; [ -f "$f" ] || f=android/build.gradle
grep -q lintVital "$f" || printf '\nsubprojects {\n    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }\n}\n' >> "$f"

# ML Kit references optional Chinese/Japanese/Korean/Devanagari models we
# don't bundle; tell the Android shrinker (R8) they're intentionally absent.
RULES=android/app/proguard-rules.pro
touch "$RULES"
grep -q "mlkit.vision.text.chinese" "$RULES" || cat >> "$RULES" <<'PRO'
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
PRO

echo "Platforms ready (iOS minimum ${IOS_MIN})."
