# DrProx decision trail

An Android Flutter control surface for the Proxmark3, built the hard way: the
real Iceman client cross-compiled and run on the phone, not reimplemented.

Rerun the whole proof with `tools/verify.sh` (add `--hw` for the physical device).

| # | Decision | Why | Evidence |
|---|----------|-----|----------|
| 1 | Ship the real proxmark3 client, cross-compiled with the NDK | Reimplementing the CLI would be a worse, forever-behind fork. The client is the product operators know. | `native/build_proxmark3.sh`; both ABIs in `native/out/` |
| 2 | Pin to release tag `v4.21611`, not `master` | The shipped RDV4 firmware speaks `CAPABILITIES_VERSION 7`; master moved to 8 and refuses to talk to it. Sniffed the handshake to confirm. | Bridge capture: PING round-trips, capabilities `data[0]=0x07`; `git show v4.21611:...pm3_cmd.h` = 7 |
| 3 | Build flags `-DSKIPBT -DSKIPPYTHON -DSKIPPTHREAD -DSKIPQT -DSKIPREADLINE -DSKIPGD` | BT/Qt/readline/gd/python have no Android home; linenoise gives line editing; SKIPPTHREAD is the client's own Android switch (no `-lpthread` on bionic). | Build log; `native/build_proxmark3.sh` |
| 4 | No source patches | v4.21611 predates the `-Werror` and pthread-spinlock regressions that master carries, so a clean tag needs none. | `git apply --check` on the tag; empty `patches/` |
| 5 | Run the client as `libproxmark3.so` from `nativeLibraryDir` | Android forbids `exec()` from app data; only the extracted native-lib dir is allowed. `extractNativeLibs=true` + `useLegacyPackaging`. | Runs on device; `MainActivity.kt`, `build.gradle.kts` |
| 6 | One disposable RFCOMM, loopback, and client session | The client already speaks `tcp:host:port`. Giving the socket, bridge, and PTY one lifetime removes the old half-open bridge state. | `NativeSessionCoordinator.kt`, `LoopbackBridge.kt`; three real app cycles in `hw_probe.sh` |
| 7 | One controller owns one verified session | The Proxmark3 answers a single owner. `Ready` is constructed only after the matching socket, PTY prompt, and parsed `hw version` all succeed. | `pm3_controller.dart`, `domain/link.dart`, `pm3_controller_test.dart` |
| 8 | Terminals are real ptys via flutter_pty | Line editing, history and colour need the client to believe it has a tty. The shell is `/system/bin/sh -l`, no Termux dependency. | Both terminals verified on device (`id` executed; client REPL banner) |
| 9 | Tools are data, each rendering a client command | The button types exactly the line shown, so the GUI and transcript never disagree, and the app teaches the CLI. | `domain/tools.dart`, `tools_screen.dart` |
| 10 | Tokens generated from `design-system/tokens.css` | The light palette is authoritative; Dart never restates a hex. Dark is a warm-inverted derivation in the generator. | `tools/gen_tokens.py` -> `lib/design/tokens.dart` |
| 11 | Open substitute fonts, bundled | CursorGothic/jjannon/berkeleyMono are proprietary. Archivo, EB Garamond (a Jannon revival), JetBrains Mono are the closest open faces. | `pubspec.yaml`, `theme.dart` |

## What is proven, and how

`tools/verify.sh --hw` covers:
- Both ABIs build and stage; resource bundle present.
- `flutter analyze` clean and all unit tests pass, including stale connection
  and process completions.
- Debug APK builds, installs, launches, stays alive, no fatal, resources staged on device.
- The Flutter UI and Android bridge complete three physical RDV4 connect,
  handshake, and disconnect cycles.

Confirmed by screenshot on the emulator: the design system renders in light and
dark, the full client REPL runs (`v4.21611` banner, live `[offline] pm3 -->`),
and the system shell executes commands (`id`).

The live verification used a Samsung SM-G990E on Android 16 and a bonded
`PM3_RDV4.0`. It also proved permission bootstrap, connect cancellation,
background/resume, radio-off invalidation, command traffic, and recovery.

The tool catalog remains deliberately small. The full CLI is always one tab away.
