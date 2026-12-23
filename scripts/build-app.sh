#!/bin/zsh
# Builds build/Quackline.app: for Apple silicon and Intel with Xcode, for this Mac's own chip with
# only the Command Line Tools or with NATIVE=1. Arguments go on to `swift build`.
#
#   scripts/build-app.sh                    signed for this Mac only
#   SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=quackline scripts/build-app.sh
#                                           signed, checked by Apple, zipped for a release
set -e
cd "${0:A:h}/.."
version=0.2.0
build=(swift build -c release "$@")
[[ -z $NATIVE && $(xcode-select -p) == *.app/* ]] && build+=(--arch arm64 --arch x86_64)
$build
bin=$($build --show-bin-path)/Quackline
app=build/Quackline.app
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources build/icon.iconset
cp $bin $app/Contents/MacOS/Quackline
$bin --icon build/icon.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon.png --out build/icon.iconset/icon_${size}x${size}.png >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon.png --out build/icon.iconset/icon_${size}x${size}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o $app/Contents/Resources/Quackline.icns
cat > $app/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.lethrinus.quackline</string>
<key>CFBundleName</key><string>Quackline</string>
<key>CFBundleExecutable</key><string>Quackline</string>
<key>CFBundleIconFile</key><string>Quackline</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
# The linker leaves the paths of the build folder, and so the builder's user name, in the app.
strip -Sx $app/Contents/MacOS/Quackline
if grep -aq -e "$HOME" -e "/Users/$USER" -r $app; then
  echo "This Mac's folder names are still in $app" >&2
  exit 1
fi
if [[ -n $SIGN_IDENTITY ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" $app
else
  codesign --force --sign - $app
fi
ditto -c -k --norsrc --noextattr --keepParent $app build/Quackline.zip
if [[ -n $NOTARY_PROFILE ]]; then
  xcrun notarytool submit build/Quackline.zip --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple $app
  ditto -c -k --norsrc --noextattr --keepParent $app build/Quackline.zip
fi
echo "build/Quackline.zip"
