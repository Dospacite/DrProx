#!/usr/bin/env bash
# End-to-end proof for DrProx. Reruns every check that the pieces actually work,
# so a reviewer confirms the app by running this rather than trusting a summary.
#
#   tools/verify.sh          static + build + Android install/launch
#   tools/verify.sh --hw     also runs three complete in-app PM3 sessions
#
# The --hw path needs a paired PM3 add-on. It drives the real Flutter and Android
# socket path rather than substituting a host-side Bluetooth bridge.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/app"
ADB_BIN="${ADB_BIN:-$(command -v adb || true)}"
if [ -z "$ADB_BIN" ] && [ -x /home/ege/Android/Sdk/platform-tools/adb ]; then
  ADB_BIN=/home/ege/Android/Sdk/platform-tools/adb
fi
PASS=0; FAIL=0
ok()   { echo "  PASS $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

echo "== native client =="
for abi in arm64-v8a x86_64; do
  bin="$ROOT/native/out/$abi/libproxmark3.so"
  if [ -s "$bin" ]; then ok "$abi built ($(stat -c%s "$bin") bytes)"; else bad "$abi missing"; fi
done
jni="$APP/android/app/src/main/jniLibs"
for abi in arm64-v8a x86_64; do
  [ -s "$jni/$abi/libproxmark3.so" ] && ok "$abi staged in jniLibs" || bad "$abi not staged"
done
[ -s "$APP/assets/pm3/pm3-resources.zip" ] && ok "resource bundle present" || bad "resource bundle missing"

echo "== dart =="
python3 "$ROOT/tools/gen_tool_catalog.py" --check \
  && ok "tool catalog current" || bad "tool catalog stale"
( cd "$APP" && flutter analyze >/tmp/drprox-analyze.log 2>&1 ) \
  && ok "analyze clean" || { bad "analyze"; tail -5 /tmp/drprox-analyze.log; }
( cd "$APP" && flutter test >/tmp/drprox-test.log 2>&1 ) \
  && ok "unit tests" || { bad "unit tests"; tail -8 /tmp/drprox-test.log; }

echo "== apk =="
if ( cd "$APP" && flutter build apk --debug --target-platform android-arm64 >/tmp/drprox-build.log 2>&1 ); then
  ok "debug apk built"
else
  bad "apk build"; tail -8 /tmp/drprox-build.log
fi

if [ -x "$ADB_BIN" ] && "$ADB_BIN" get-state >/dev/null 2>&1; then
  echo "== on device =="
  apk="$APP/build/app/outputs/flutter-apk/app-debug.apk"
  "$ADB_BIN" install -r "$apk" >/dev/null 2>&1 && ok "installed" || bad "install"
  "$ADB_BIN" shell am force-stop com.drprox.drprox
  "$ADB_BIN" logcat -c
  "$ADB_BIN" shell am start -n com.drprox.drprox/.MainActivity >/dev/null 2>&1
  sleep 6
  [ -n "$("$ADB_BIN" shell pidof com.drprox.drprox)" ] && ok "process alive after launch" || bad "process died"
  "$ADB_BIN" logcat -d 2>&1 | grep -q "AndroidRuntime.*FATAL" && bad "fatal in logcat" || ok "no fatal in logcat"
  "$ADB_BIN" shell run-as com.drprox.drprox ls files/home/.proxmark3/dictionaries >/dev/null 2>&1 \
    && ok "resources staged on device" || bad "resources not staged"
else
  echo "== on device == (skipped: no adb device)"
fi

if [ "${1:-}" = "--hw" ]; then
  echo "== real proxmark3 =="
  "$ROOT/tools/hw_probe.sh" && ok "client reached the physical device" || bad "hardware probe"
fi

echo "-- $PASS passed, $FAIL failed --"
[ "$FAIL" -eq 0 ]
