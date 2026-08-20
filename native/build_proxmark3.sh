#!/usr/bin/env bash
# Cross-compiles the proxmark3 client for Android and stages it into the Flutter
# app's jniLibs as libproxmark3.so. Idempotent; pass --clean for a fresh configure.
set -euo pipefail

NDK="${ANDROID_NDK_HOME:-$HOME/Android/Sdk/ndk/28.2.13676358}"
API="${ANDROID_API:-24}"
ABIS="${ABIS:-arm64-v8a x86_64}"
PM3_REF="${PM3_REF:-v4.21611}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/src/proxmark3"
OUT="$HERE/out"
JNILIBS="$HERE/../app/android/app/src/main/jniLibs"

STRIP="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"

[ -d "$NDK" ] || { echo "FAIL: NDK not found at $NDK" >&2; exit 1; }
[ -d "$SRC" ] || { echo "FAIL: proxmark3 source not found at $SRC" >&2; exit 1; }

# Pin to the released firmware-matching tag. v4.21611 speaks CAPABILITIES_VERSION 7,
# which is what shipped PM3 firmware reports; master has moved to 8 and refuses to
# talk to a v4.21611-flashed device.
git -C "$SRC" checkout -f -q "$PM3_REF"
echo "source pinned at $(git -C "$SRC" describe --tags)"

[ "${1:-}" = "--clean" ] && rm -rf "$HERE/build"

for ABI in $ABIS; do
  BUILD="$HERE/build/$ABI"
  mkdir -p "$BUILD"
  cmake -S "$SRC/client" -B "$BUILD" \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$ABI" \
    -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release \
    -DSKIPBT=1 -DSKIPPYTHON=1 -DSKIPPTHREAD=1 -DSKIPQT=1 -DSKIPREADLINE=1 -DSKIPGD=1 \
    -DEMBED_READLINE=0 \
    > "$BUILD/configure.log" 2>&1 || { echo "FAIL: configure $ABI"; tail -40 "$BUILD/configure.log"; exit 1; }
  cmake --build "$BUILD" -j"$(nproc)" > "$BUILD/build.log" 2>&1 \
    || { echo "FAIL: build $ABI"; grep -E "error:|Error" "$BUILD/build.log" | head -20; exit 1; }

  mkdir -p "$OUT/$ABI"
  # Stripping takes the client from ~17 MB to ~5 MB per ABI, which is the
  # difference between a reasonable APK and an unreasonable one.
  cp "$BUILD/proxmark3" "$OUT/$ABI/libproxmark3.so"
  "$STRIP" --strip-unneeded "$OUT/$ABI/libproxmark3.so"
done

# Assert the artifacts, so a masked exit code cannot pass for success.
rc=0
for ABI in $ABIS; do
  BIN="$OUT/$ABI/libproxmark3.so"
  if [ ! -s "$BIN" ]; then echo "FAIL: missing $BIN"; rc=1; continue; fi
  desc=$(file -b "$BIN")
  case "$ABI:$desc" in
    arm64-v8a:*ARM\ aarch64*) ;;
    x86_64:*x86-64*) ;;
    *) echo "FAIL: $ABI has wrong arch: $desc"; rc=1; continue ;;
  esac
  echo "OK $ABI $(stat -c%s "$BIN") bytes"
done
[ $rc -eq 0 ] || exit 1

if [ -d "$(dirname "$JNILIBS")" ]; then
  for ABI in $ABIS; do
    mkdir -p "$JNILIBS/$ABI"
    cp "$OUT/$ABI/libproxmark3.so" "$JNILIBS/$ABI/"
  done
  echo "staged into $JNILIBS"
fi
echo "PASS: proxmark3 client built for: $ABIS"
