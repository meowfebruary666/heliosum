#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
major=${1:-27}
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
if (( ${sdk%%.*} < major )); then
    echo "Select Xcode with iOS $major SDK or newer." >&2
    exit 1
fi
# all, build (the app only), test (both appearances), light or dark (one of them), motion (animations, on video),
# web (how popular websites are served)
phase=${2:-all}
args=(-project Helium.xcodeproj -scheme Helium -derivedDataPath "$PWD/build/DerivedData")
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate
if [[ "$phase" == all || "$phase" == build ]]; then
    cargo test --locked
    xcodebuild build "${args[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
    app=build/DerivedData/Build/Products/Release-iphoneos/Helium.app
    test -x "$app/Helium"
    test -s "$app/Extensions/uBlock.zip"
    test -s "$app/Block.json"
    stage=$(mktemp -d "$PWD/build/ipa.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    ditto "$app" "$stage/Payload/Helium.app"
    ditto -c -k --keepParent "$stage/Payload" build/Heliosum-unsigned.ipa
    unzip -tq build/Heliosum-unsigned.ipa
    if [[ "$phase" == build ]]; then exit 0; fi
fi
device=$(xcrun simctl list devices available --json | python3 -c '
import json,sys,re
major=int(sys.argv[1])
devices=[]
for key,group in json.load(sys.stdin)["devices"].items():
    version=re.search(r"\.iOS-(\d+)-(\d+)",key)
    if not version: continue
    v=tuple(map(int,version.groups()))
    if v[0]==major and v >= (18,4):
        devices.extend((v,d["udid"]) for d in group if d["name"].startswith("iPhone"))
if not devices: sys.exit(f"Install an iOS {major} iPhone simulator.")
print(max(devices)[1])' "$major")
rm -rf build/Tests.xcresult build/Dark.xcresult build/Motion.xcresult build/Screenshots
mkdir -p build/Screenshots
xcrun simctl bootstatus "$device" -b
previous=$(xcrun simctl ui "$device" appearance)
status=0
# run <light|dark> <result bundle> <xcodebuild arguments>
run() {
    local look=$1 bundle=$2
    shift 2
    xcrun simctl ui "$device" appearance "$look"
    echo "Simulator appearance: $(xcrun simctl ui "$device" appearance)"
    xcodebuild "$@" "${args[@]}" -destination "platform=iOS Simulator,id=$device" -resultBundlePath "$bundle" ONLY_ACTIVE_ARCH=YES || status=$?
    xcrun xcresulttool export attachments --path "$bundle" --output-path "build/Screenshots/$look" || true
}
if [[ "$phase" == web ]]; then
    export TEST_RUNNER_SITES=1
    run light build/Web.xcresult test -only-testing:HeliumTests/HeliumTests/testMobileSites -only-testing:HeliumTests/HeliumTests/testSites -only-testing:HeliumTests/HeliumTests/testPageFont
    exit "$status"
fi
if [[ "$phase" == motion ]]; then
    xcodebuild build-for-testing "${args[@]}" -destination "platform=iOS Simulator,id=$device" ONLY_ACTIVE_ARCH=YES
    xcrun simctl io "$device" recordVideo --codec h264 --force build/Screenshots/motion.mp4 2> build/record.log &
    recorder=$!
    for _ in $(seq 60); do grep -q "Recording started" build/record.log && break; sleep 0.5; done
    echo "MOTION start $(python3 -c 'import time; print(time.time())')"
    run light build/Motion.xcresult test -only-testing:HeliumUITests/InterfaceTests/testMotion
    kill -INT "$recorder"
    wait "$recorder" || true
    cat build/record.log
    exit "$status"
fi
if [[ "$phase" != dark ]]; then
    skip=()
    if [[ "$phase" == light ]]; then skip=(-skip-testing:HeliumUITests/InterfaceTests/testMotion); fi
    run light build/Tests.xcresult test ${skip[@]+"${skip[@]}"} -skip-testing:HeliumUITests/InterfaceTests/testDark -skip-testing:HeliumUITests/InterfaceTests/testSheetsDark
fi
if [[ "$phase" != light ]]; then
    run dark build/Dark.xcresult test -only-testing:HeliumUITests/InterfaceTests/testDark -only-testing:HeliumUITests/InterfaceTests/testSheetsDark
fi
if [[ "$previous" == light || "$previous" == dark ]]; then xcrun simctl ui "$device" appearance "$previous"; fi
exit "$status"
