import 'package:flutter/foundation.dart';

enum ToolParserKind { identity, details, recovery, trace, structured }

enum ToolRisk { readOnly, writesTag, destructive, longRunning }

@immutable
class ToolArg {
  const ToolArg({
    required this.key,
    required this.label,
    this.flag = '',
    this.hint = '',
    this.required = false,
    this.defaultValue = '',
    this.acceptsArtifacts = false,
    this.toggle = false,
  });

  final String key;
  final String label;
  final String flag;
  final String hint;
  final bool required;
  final String defaultValue;
  final bool acceptsArtifacts;
  final bool toggle;
}

@immutable
class Pm3Tool {
  const Pm3Tool({
    required this.id,
    required this.groupId,
    required this.name,
    required this.blurb,
    required this.command,
    required this.parser,
    this.usage = '',
    this.args = const [],
    this.offline = false,
    this.risk = ToolRisk.readOnly,
  });

  final String id;
  final String groupId;
  final String name;
  final String blurb;
  final String command;
  final String usage;
  final List<ToolArg> args;
  final bool offline;
  final ToolRisk risk;
  final ToolParserKind parser;

  bool get longRunning => risk == ToolRisk.longRunning;

  String render(Map<String, String> values) {
    final parts = <String>[command];
    for (final arg in args) {
      final value = values[arg.key]?.trim() ?? '';
      if (value.isEmpty) continue;
      if (arg.toggle) {
        if (value == 'true') parts.add(arg.flag);
        continue;
      }
      if (arg.flag.isNotEmpty) parts.add(arg.flag);
      parts.add(arg.acceptsArtifacts ? _quoted(value) : value);
    }
    return parts.join(' ');
  }

  static String _quoted(String value) =>
      '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
}

@immutable
class ToolCategory {
  const ToolCategory({
    required this.id,
    required this.title,
    required this.summary,
    this.parentId,
  });

  final String id;
  final String title;
  final String summary;
  final String? parentId;
}

@immutable
class ToolCatalog {
  ToolCatalog({
    required Iterable<ToolCategory> categories,
    required Iterable<Pm3Tool> tools,
  }) : categories = List.unmodifiable(categories),
       tools = List.unmodifiable(tools) {
    _categoriesById = {
      for (final category in this.categories) category.id: category,
    };
    if (_categoriesById.length != this.categories.length) {
      throw ArgumentError('Tool group ids must be unique.');
    }
    _byId = {for (final tool in this.tools) tool.id: tool};
    if (_byId.length != this.tools.length) {
      throw ArgumentError('Tool ids must be unique.');
    }

    final children = <String?, List<ToolCategory>>{};
    for (final category in this.categories) {
      if (category.parentId != null &&
          !_categoriesById.containsKey(category.parentId)) {
        throw ArgumentError(
          'Missing parent ${category.parentId} for ${category.id}.',
        );
      }
      children.putIfAbsent(category.parentId, () => []).add(category);
    }
    _childrenByParent = {
      for (final entry in children.entries)
        entry.key: List.unmodifiable(entry.value),
    };

    for (final category in this.categories) {
      final visited = <String>{};
      ToolCategory? current = category;
      while (current != null) {
        if (!visited.add(current.id)) {
          throw ArgumentError('Tool group cycle at ${current.id}.');
        }
        current = current.parentId == null
            ? null
            : _categoriesById[current.parentId];
      }
    }

    final grouped = <String, List<Pm3Tool>>{};
    for (final tool in this.tools) {
      if (!_categoriesById.containsKey(tool.groupId)) {
        throw ArgumentError(
          'Missing tool group ${tool.groupId} for ${tool.id}.',
        );
      }
      if ((_childrenByParent[tool.groupId] ?? const []).isNotEmpty) {
        throw ArgumentError(
          'Tool ${tool.id} targets non-leaf group ${tool.groupId}.',
        );
      }
      grouped.putIfAbsent(tool.groupId, () => []).add(tool);
    }
    _toolsByGroup = {
      for (final entry in grouped.entries)
        entry.key: List.unmodifiable(entry.value),
    };
    _countsByGroup = {
      for (final category in this.categories) category.id: _count(category.id),
    };
  }

  final List<ToolCategory> categories;
  final List<Pm3Tool> tools;
  late final Map<String, ToolCategory> _categoriesById;
  late final Map<String, Pm3Tool> _byId;
  late final Map<String?, List<ToolCategory>> _childrenByParent;
  late final Map<String, List<Pm3Tool>> _toolsByGroup;
  late final Map<String, int> _countsByGroup;

  Pm3Tool byId(String id) => _byId[id]!;

  List<ToolCategory> get rootCategories => _childrenByParent[null] ?? const [];

  List<ToolCategory> childrenOf(String id) => _childrenByParent[id] ?? const [];

  List<Pm3Tool> toolsIn(String id) => _toolsByGroup[id] ?? const [];

  int toolCountUnder(String id) => _countsByGroup[id] ?? 0;

  int _count(String id) =>
      (_toolsByGroup[id]?.length ?? 0) +
      childrenOf(id).fold(0, (total, child) => total + _count(child.id));
}
