import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../domain/artifacts.dart';
import '../domain/generated_tools.dart';
import '../domain/tool_results.dart';
import '../domain/tools.dart';
import 'pm3_runtime.dart';
import 'tool_command_runner.dart';
import 'tool_result_parsers.dart';

class ToolWorkspace extends ChangeNotifier {
  ToolWorkspace._(this._runner, this._homeDir)
    : catalog = ToolCatalog(
        categories: generatedToolCategories,
        tools: generatedTools,
      );

  final ToolCommandRunner _runner;
  final String _homeDir;
  final ToolCatalog catalog;
  final Set<String> _favorites = {};
  final Map<String, ToolRun> _runs = {};
  final Map<String, ToolRun> _latestRunsByTool = {};
  final List<ToolArtifact> _artifacts = [];
  int _nextRun = 0;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  static Future<ToolWorkspace> create(
    ToolCommandRunner runner, {
    String? homeDir,
  }) async {
    final workspace = ToolWorkspace._(
      runner,
      homeDir ?? Pm3Runtime.instance.homeDir,
    );
    await workspace._loadFavorites();
    await workspace.refreshArtifacts(notify: false);
    return workspace;
  }

  static const _toolFavoritePrefix = 'tool:';
  static const _categoryFavoritePrefix = 'category:';

  Set<String> get favorites => Set.unmodifiable(
    _favorites
        .where((id) => id.startsWith(_toolFavoritePrefix))
        .map((id) => id.substring(_toolFavoritePrefix.length)),
  );
  bool isFavorite(String toolId) =>
      _favorites.contains('$_toolFavoritePrefix$toolId');
  bool isCategoryFavorite(String categoryId) =>
      _favorites.contains('$_categoryFavoritePrefix$categoryId');
  List<ToolArtifact> get artifacts => List.unmodifiable(_artifacts);
  List<Pm3Tool> get favoriteTools => catalog.tools
      .where((tool) => isFavorite(tool.id))
      .toList(growable: false);

  List<Pm3Tool> sortedTools(Iterable<Pm3Tool> tools) => [
    ...tools.where((tool) => isFavorite(tool.id)),
    ...tools.where((tool) => !isFavorite(tool.id)),
  ];

  List<ToolCategory> sortedCategories(Iterable<ToolCategory> categories) => [
    ...categories.where((category) => isCategoryFavorite(category.id)),
    ...categories.where((category) => !isCategoryFavorite(category.id)),
  ];

  ToolRun? latestRunFor(String toolId) => _latestRunsByTool[toolId];

  Future<void> toggleFavorite(String toolId) async {
    await _toggleFavorite('$_toolFavoritePrefix$toolId');
  }

  Future<void> toggleCategoryFavorite(String categoryId) async {
    await _toggleFavorite('$_categoryFavoritePrefix$categoryId');
  }

  Future<void> _toggleFavorite(String id) async {
    if (!_favorites.remove(id)) _favorites.add(id);
    _notify();
    await _saveFavorites();
  }

  Future<void> run(Pm3Tool tool, Map<String, String> values) async {
    final command = tool.render(values);
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_nextRun++}';
    _putRun(
      ToolRun(
        id: id,
        toolId: tool.id,
        command: command,
        state: const ToolRunQueued(),
      ),
    );
    _notify();
    final operation = _queue.then((_) => _execute(id, tool, command));
    _queue = operation.then<void>((_) {}, onError: (_, __) {});
    await operation;
  }

  Future<void> _execute(String id, Pm3Tool tool, String command) async {
    final before = {for (final item in _artifacts) item.id: item.modifiedAt};
    _putRun(_runs[id]!.withState(ToolRunRunning(DateTime.now())));
    _notify();
    try {
      final raw = await _runner.runCommand(
        command,
        timeout: tool.longRunning
            ? const Duration(minutes: 10)
            : const Duration(seconds: 45),
        allowOffline: tool.offline,
      );
      await refreshArtifacts(notify: false);
      final created = _artifacts
          .where((item) => before[item.id] != item.modifiedAt)
          .map((item) => item.id)
          .toList();
      _putRun(
        _runs[id]!.withState(
          ToolRunCompleted(
            result: ToolResultParsers.parse(tool, raw),
            finishedAt: DateTime.now(),
            createdArtifactIds: created,
          ),
        ),
      );
    } catch (error) {
      _putRun(_runs[id]!.withState(ToolRunFailed('$error', DateTime.now())));
    }
    _notify();
  }

  Future<void> refreshArtifacts({bool notify = true}) async {
    final home = Directory(_homeDir);
    final found = <ToolArtifact>[];
    if (await home.exists()) {
      await for (final entity in home.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final relative = _relative(entity.path, home.path);
        if (relative.startsWith('.proxmark3/') ||
            relative.startsWith('bin/') ||
            relative.startsWith('.drprox/')) {
          continue;
        }
        final stat = await entity.stat();
        found.add(
          ToolArtifact(
            id: relative,
            relativePath: relative,
            name: relative.split('/').last,
            kind: _kind(relative),
            bytes: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      }
    }
    found.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    _artifacts
      ..clear()
      ..addAll(found);
    if (notify) _notify();
  }

  String absoluteArtifactPath(ToolArtifact artifact) =>
      '$_homeDir/${artifact.relativePath}';

  File get _favoritesFile => File('$_homeDir/.drprox/favorites.json');

  void _putRun(ToolRun run) {
    _runs[run.id] = run;
    _latestRunsByTool[run.toolId] = run;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    try {
      if (!await _favoritesFile.exists()) return;
      final value = jsonDecode(await _favoritesFile.readAsString());
      if (value is! List) return;
      var migrated = false;
      for (final id in value.whereType<String>()) {
        if (id.startsWith(_toolFavoritePrefix)) {
          if (catalog.hasTool(id.substring(_toolFavoritePrefix.length))) {
            _favorites.add(id);
          }
        } else if (id.startsWith(_categoryFavoritePrefix)) {
          if (catalog.hasCategory(
            id.substring(_categoryFavoritePrefix.length),
          )) {
            _favorites.add(id);
          }
        } else if (catalog.hasTool(id)) {
          _favorites.add('$_toolFavoritePrefix$id');
          migrated = true;
        }
      }
      if (migrated) await _saveFavorites();
    } on FormatException {
      _favorites.clear();
    }
  }

  Future<void> _saveFavorites() async {
    final file = _favoritesFile;
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode(_favorites.toList()..sort()),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  static String _relative(String path, String root) =>
      path.startsWith('$root/') ? path.substring(root.length + 1) : path;

  static ArtifactKind _kind(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.dic')) {
      return ArtifactKind.dictionary;
    }
    if (lower.contains('key')) {
      return ArtifactKind.keys;
    }
    if (lower.contains('trace') || lower.endsWith('.trace')) {
      return ArtifactKind.trace;
    }
    if (lower.endsWith('.wav') || lower.endsWith('.pm3')) {
      return ArtifactKind.capture;
    }
    if (lower.endsWith('.eml') ||
        lower.contains('dump') ||
        lower.endsWith('.bin')) {
      return ArtifactKind.dump;
    }
    if (lower.endsWith('.png') || lower.endsWith('.jpg')) {
      return ArtifactKind.image;
    }
    if (lower.endsWith('.json') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.log')) {
      return ArtifactKind.report;
    }
    return ArtifactKind.file;
  }
}
