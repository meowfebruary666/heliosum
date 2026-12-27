#!/bin/bash
set -euo pipefail
export PATH="$HOME/.cargo/bin:$PATH"
cd "$SRCROOT"
libs=()
for arch in $ARCHS; do
    case "$PLATFORM_NAME-$arch" in
        iphoneos-arm64) target=aarch64-apple-ios ;;
        iphonesimulator-arm64) target=aarch64-apple-ios-sim ;;
        iphonesimulator-x86_64) target=x86_64-apple-ios ;;
        *) echo "error: Unsupported $PLATFORM_NAME-$arch"; exit 1 ;;
    esac
    cargo build --locked --release --target "$target" --target-dir "$SRCROOT/target"
    libs+=("$SRCROOT/target/$target/release/libhelium.a")
done
xcrun lipo -create "${libs[@]}" -output "$BUILT_PRODUCTS_DIR/libhelium.a"
