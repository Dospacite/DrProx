import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'bridge.dart';

/// Where the proxmark3 client lives on the device, and the private HOME it runs
/// against.
///
/// Two Android constraints shape this. Executables can only be run from the
/// extracted native library directory, so the client ships as
/// `libproxmark3.so`. And the client resolves its dictionaries and lookup
/// tables from `$HOME/.proxmark3`, so the app owns a HOME of its own rather
/// than inheriting the system's.
class Pm3Runtime {
  Pm3Runtime._(this.paths);

  static Pm3Runtime? _instance;
  static Pm3Runtime get instance {
    final i = _instance;
    if (i == null) throw StateError('Pm3Runtime.prepare() has not completed');
    return i;
  }

  final RuntimePaths paths;

  /// The proxmark3 client binary.
  String get clientPath => '${paths.nativeLibraryDir}/libproxmark3.so';

  /// HOME for both terminals, so shell state and client state sit together.
  String get homeDir => '${paths.filesDir}/home';

  /// Where the shell's own tools go, ahead of the system's on PATH.
  String get binDir => '${paths.filesDir}/bin';

  Map<String, String> get environment => {
    'HOME': homeDir,
    'TMPDIR': paths.cacheDir,
    'TERM': 'xterm-256color',
    'LANG': 'en_US.UTF-8',
    'PATH': '$binDir:${paths.nativeLibraryDir}:/system/bin:/system/xbin',
    'PM3HOME': homeDir,
  };

  static const _assetKey = 'assets/pm3/pm3-resources.zip';

  /// Extracts the bundled client resources, once per build of the asset.
  ///
  /// The stamp holds the asset's digest rather than a version string, so an
  /// asset rebuild reinstalls without anyone having to remember to bump a
  /// number. Re-running is safe and cheap after the first time.
  static Future<Pm3Runtime> prepare() async {
    final runtime = Pm3Runtime._(await RuntimePaths.load());

    await Directory(runtime.homeDir).create(recursive: true);
    await Directory(runtime.binDir).create(recursive: true);

    final bytes = (await rootBundle.load(_assetKey)).buffer.asUint8List();
    final digest = sha256.convert(bytes).toString();

    final target = Directory('${runtime.homeDir}/.proxmark3');
    final stamp = File('${target.path}/.asset-digest');
    if (stamp.existsSync() && stamp.readAsStringSync() == digest) {
      _instance = runtime;
      return runtime;
    }

    await target.create(recursive: true);
    for (final entry in ZipDecoder().decodeBytes(bytes)) {
      final path = '${target.path}/${entry.name}';
      if (entry.isFile) {
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.content as List<int>, flush: false);
      } else {
        await Directory(path).create(recursive: true);
      }
    }
    await stamp.writeAsString(digest, flush: true);

    _instance = runtime;
    return runtime;
  }
}
