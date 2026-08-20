# DrProx

An Android control surface for the Proxmark3. It ships the real Iceman
proxmark3 client cross-compiled for Android, a comfortable terminal running it,
and a second terminal running the system shell. No Termux dependency.

## What it does

- **Device.** Find, pair (PIN 1234) and connect a Bluetooth Proxmark3 add-on,
  then see what the device reports about itself.
- **Tools.** The meaningful Proxmark3 command surface organized by protocol,
  with searchable categories, favorites, dedicated forms, and parsed results.
  Tools run in place while the complete transcript remains available.
- **Library.** Saved dumps, keys, traces, captures, dictionaries, and reports,
  ready to inspect or reuse as inputs to compatible tools.
- **Proxmark3.** The full client REPL in a pty terminal, with a key bar for the
  keys a soft keyboard lacks (Ctrl, Tab, Esc, arrows) and quick-command chips.
- **Shell.** The Android userland in a second terminal.
- Light and dark, both derived from the bundled design system.

## Layout

```
app/                 Flutter app (Android only)
  lib/design/        tokens (generated) + theme
  lib/domain/        link state, device identity, tool catalog
  lib/services/      Kotlin bridge, pty sessions, controller, runtime staging
  lib/ui/            screens and the design-system widgets
  android/.../kotlin Bluetooth discovery, RFCOMM, the loopback bridge
native/              proxmark3 source + the cross-compile lever
tools/               token generator, asset stager, verify + hardware probe
```

## Building

```
native/build_proxmark3.sh      # cross-compile the client -> jniLibs
tools/stage_pm3_assets.sh      # pack the client's runtime resources
tools/gen_tokens.py            # design-system CSS -> Dart tokens
cd app && flutter build apk    # or: flutter run
```

`tools/verify.sh` reruns every check end to end. `tools/verify.sh --hw` also
drives three complete sessions through the actual Flutter UI and Android
RFCOMM implementation. The hardware probe requires Nearby devices permission
and an already paired Proxmark3.

The app has one session owner. It reports Connected only after RFCOMM opens,
the proxmark3 client reaches a prompt, and `hw version` identifies the device.
Disconnect, replacement connect, client exit, radio changes, and late callbacks
all invalidate that same tagged session.

See `DECISIONS.md` for why each piece is built the way it is.
