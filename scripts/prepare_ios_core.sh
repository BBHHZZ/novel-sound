#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(uname -s)" != Darwin ]]; then echo 'macOS with Xcode is required.' >&2; exit 1; fi
version="$(sed -n 's/^version:[[:space:]]*//p' "$ROOT/pubspec.yaml" | tr -d '\r')"
if [[ "$version" != '1.0.207+218' ]]; then
  echo "No verified iOS archives for App version $version" >&2; exit 1
fi
core="$ROOT/prebuilt/core"
# SHA256 pinned for core-v1.0.207+218 at 1844e1d5805c09df950fba3d115e86abc15072cb; verified from novel-core Release metadata.
(
  cd "$core"
  shasum -a 256 -c <<'SUMS'
f5641dcbdcc0c01571396a027b9152679cfccff31715ed6fd8ae8a3e1b6c4a9a  fqapi_core-1.0.207+218-ios-arm64.a
18056a947e0189bf01a57e1dcd33c93df504beb597187be88dee51c56bf3c695  fqapi_core-1.0.207+218-ios-sim-arm64.a
3a94b3233a0dcd82164335f7d21272f61ce8583a513b700c7ebf27789df7796d  fqapi_core-1.0.207+218-ios-sim-x86_64.a
SUMS
)
device="$core/fqapi_core-$version-ios-arm64.a"
sim_arm="$core/fqapi_core-$version-ios-sim-arm64.a"
sim_intel="$core/fqapi_core-$version-ios-sim-x86_64.a"
xcrun lipo "$device" -verify_arch arm64
xcrun lipo "$sim_arm" -verify_arch arm64
xcrun lipo "$sim_intel" -verify_arch x86_64
mkdir -p "$ROOT/ios/Frameworks/iphoneos" "$ROOT/ios/Frameworks/iphonesimulator"
cp "$device" "$ROOT/ios/Frameworks/iphoneos/libfqapi_core.a"
# Only simulator slices may share a fat archive; device arm64 has a different platform.
xcrun lipo -create "$sim_arm" "$sim_intel" -output "$ROOT/ios/Frameworks/iphonesimulator/libfqapi_core.a"
xcrun lipo "$ROOT/ios/Frameworks/iphonesimulator/libfqapi_core.a" -verify_arch arm64 x86_64
