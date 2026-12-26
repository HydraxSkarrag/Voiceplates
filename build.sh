#!/bin/zsh
# ./build.sh           builds build/Voiceplates.app for this Mac
# ./build.sh install   also puts it into ~/Applications and starts it
# ./build.sh release   builds for Apple silicon and Intel and zips it for a GitHub release
set -euo pipefail
cd "${0:A:h}"
mode="${1:-}"
app=build/Voiceplates.app
binary=build/Voiceplates

mkdir -p build
if [[ $mode == release ]]; then
  for arch in arm64 x86_64; do
    swift build -c release --triple $arch-apple-macosx14.0 --scratch-path .build/release-$arch
  done
  lipo -create -output $binary .build/release-{arm64,x86_64}/release/Voiceplates
else
  swift build -c release
  cp "$(swift build -c release --show-bin-path)/Voiceplates" $binary
fi

command rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/AppIcon.icns Resources/*.lproj "$app/Contents/Resources/"
strip -S -x $binary # drops debug info, which contains the paths on the building Mac
mv $binary "$app/Contents/MacOS/"
codesign --force --sign - "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/Voiceplates"))"

case $mode in
install)
  target="$HOME/Applications/Voiceplates.app"
  mkdir -p "$HOME/Applications"
  pkill -x Voiceplates && sleep 1 || true
  command rm -rf "$target"
  ditto "$app" "$target"
  open "$target"
  echo "Installed and started $target"
  ;;
release)
  version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
  zip="build/Voiceplates-$version.zip"
  command rm -f "$zip"
  ditto -c -k --keepParent "$app" "$zip"
  echo "Packed $zip"
  shasum -a 256 "$zip"
  ;;
esac
