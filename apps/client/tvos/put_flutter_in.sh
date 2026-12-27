#!/bin/sh
# Xcode runs this at the end of a build: it puts what flutter-tvos has left in the folder Flutter into the app.
set -e
cd "$SRCROOT/Flutter"
frameworks=$CODESIGNING_FOLDER_PATH/Frameworks
mkdir -p "$frameworks"
rsync -a --delete --exclude=/Flutter.framework/Headers --exclude=/Flutter.framework/Modules Flutter.framework "$frameworks/"
# This engine looks into the settings of the app whether it should write down where the highlight goes. Apple wants to know the
# reason for that from the file of the engine itself, and the one that comes with it does not give any.
privacy=$frameworks/Flutter.framework/PrivacyInfo.xcprivacy
if ! grep -q NSPrivacyAccessedAPICategoryUserDefaults "$privacy"; then
  plutil -insert NSPrivacyAccessedAPITypes \
    -json '{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}' -append "$privacy"
fi
# The code in Dart. In a build for debugging it lies among the assets, and what is here is left from another one.
if [ "$CONFIGURATION" = Debug ]; then
  rm -rf "$frameworks/App.framework"
else
  rsync -a --delete App.framework "$frameworks/"
  # What only a debugger reads, the place of a file on this Mac among it.
  xcrun strip -x -S "$frameworks/App.framework/App"
fi
rsync -a --delete --delete-excluded --exclude=.last_build_id flutter_assets "$CODESIGNING_FOLDER_PATH/"
if [ "$CODE_SIGNING_ALLOWED" != NO ] && [ -n "$EXPANDED_CODE_SIGN_IDENTITY" ]; then
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$frameworks"/*.framework
fi
