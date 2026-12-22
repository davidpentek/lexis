#!/bin/bash
# Aláíratlan Elme.ipa készítése SideStore-hoz.
set -eo pipefail
cd "$(dirname "$0")"
rm -rf build Elme.ipa
xcodebuild -project Elme.xcodeproj -target Elme -configuration Release -sdk iphoneos \
  SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO build 2>&1 | tee build.log | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
if [ ! -d build/Release-iphoneos/Elme.app ]; then
  echo "A build nem sikerült. A teljes napló: $(pwd)/build.log"
  exit 1
fi
mkdir -p build/ipa/Payload
cp -R build/Release-iphoneos/Elme.app build/ipa/Payload/
(cd build/ipa && zip -qry ../../Elme.ipa Payload)
echo "Kész: $(pwd)/Elme.ipa"
