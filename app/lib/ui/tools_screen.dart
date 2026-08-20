import 'dart:async';

import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import '../domain/artifacts.dart';
import '../domain/tool_results.dart';
import '../domain/tools.dart';
import '../services/pm3_controller.dart';
import '../services/tool_workspace.dart';
import 'widgets.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({
    super.key,
    required this.controller,
    required this.workspace,
    required this.active,
  });

  final Pm3Controller controller;
  final ToolWorkspace workspace;
  final bool active;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<void>(
    enabled: widget.active,
    onPopWithResult: (_) => _navigatorKey.currentState!.pop(),
    child: Navigator(
      key: _navigatorKey,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => _ToolsHome(
          controller: widget.controller,
          workspace: widget.workspace,
        ),
      ),
    ),
  );
}

class _ToolsHome extends StatelessWidget {
  const _ToolsHome({required this.controller, required this.workspace});
  final Pm3Controller controller;
  final ToolWorkspace workspace;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: workspace,
    builder: (context, _) {
      final favorites = workspace.favoriteTools;
      final categories = workspace.sortedCategories(
        workspace.catalog.rootCategories,
      );
      return CustomScrollView(
        key: const PageStorageKey('tools-home'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              DrScale.space4,
              DrScale.space5,
              DrScale.space4,
              DrScale.space3,
            ),
            sliver: SliverList.list(
              children: [
                Text('Tools', style: context.t.section.copyWith(fontSize: 32)),
                const SizedBox(height: DrScale.space2),
                Text(
                  'Choose what you want to do.',
                  style: context.t.bodySerif.copyWith(
                    fontSize: 17,
                    color: context.c.muted,
                  ),
                ),
                _DeviceAvailabilityNotice(controller: controller),
                if (favorites.isNotEmpty) ...[
                  const SizedBox(height: DrScale.space6),
                  const DrEyebrow('Favorites'),
                  const SizedBox(height: DrScale.space3),
                  SizedBox(
                    height: 126,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: favorites.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(width: DrScale.space3),
                      itemBuilder: (context, index) => SizedBox(
                        width: 190,
                        child: _ToolTile(
                          tool: favorites[index],
                          workspace: workspace,
                          onTap: () => _openTool(context, favorites[index]),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: DrScale.space6),
                const DrEyebrow('Categories'),
                const SizedBox(height: DrScale.space3),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              DrScale.space4,
              0,
              DrScale.space4,
              DrScale.space8,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.crossAxisExtent >= 720
                    ? 3
                    : constraints.crossAxisExtent >= 360
                    ? 2
                    : 1;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: DrScale.space3,
                    crossAxisSpacing: DrScale.space3,
                    childAspectRatio: columns == 1 ? 1.8 : 1.05,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final category = categories[index];
                    final count = workspace.catalog.toolCountUnder(category.id);
                    return _CategoryTile(
                      category: category,
                      count: count,
                      workspace: workspace,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _CategoryPage(
                            category: category,
                            controller: controller,
                            workspace: workspace,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      );
    },
  );

  void _openTool(BuildContext context, Pm3Tool tool) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _ToolPage(tool: tool, controller: controller, workspace: workspace),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.count,
    required this.workspace,
    required this.onTap,
  });
  final ToolCategory category;
  final int count;
  final ToolWorkspace workspace;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final favorite = workspace.isCategoryFavorite(category.id);
      return DrCard(
        onTap: onTap,
        padding: const EdgeInsets.all(DrScale.space3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _categoryIcon(category.id),
                  color: context.c.accent,
                  size: 22,
                ),
                const Spacer(),
                IconButton(
                  tooltip: favorite
                      ? 'Remove category favorite'
                      : 'Add category favorite',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      unawaited(workspace.toggleCategoryFavorite(category.id)),
                  icon: Icon(
                    favorite ? Icons.star : Icons.star_border,
                    color: favorite ? context.c.accent : context.c.meta,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DrScale.space1),
            Expanded(
              child: Text(
                category.title,
                style: context.t.title.copyWith(fontSize: 16),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: DrScale.space1),
            Text('$count tools', style: context.t.caption),
          ],
        ),
      );
    },
  );
}

class _DeviceAvailabilityNotice extends StatelessWidget {
  const _DeviceAvailabilityNotice({required this.controller});
  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => controller.state.toolsEnabled
        ? const SizedBox.shrink()
        : const Padding(
            padding: EdgeInsets.only(top: DrScale.space4),
            child: DrNotice(
              title: 'Device tools are unavailable',
              body: 'Connect a Proxmark3, or use Offline analysis now.',
              tone: DrNoticeTone.warn,
            ),
          ),
  );
}

class _CategoryPage extends StatefulWidget {
  const _CategoryPage({
    required this.category,
    required this.controller,
    required this.workspace,
  });
  final ToolCategory category;
  final Pm3Controller controller;
  final ToolWorkspace workspace;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

sealed class _CategoryItem {
  const _CategoryItem();
}

final class _CategoryGroupItem extends _CategoryItem {
  const _CategoryGroupItem(this.category);

  final ToolCategory category;
}

final class _CategoryToolItem extends _CategoryItem {
  const _CategoryToolItem(this.tool);

  final Pm3Tool tool;
}

class _CategoryPageState extends State<_CategoryPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final groups = widget.workspace.catalog
        .childrenOf(widget.category.id)
        .where(
          (group) =>
              query.isEmpty ||
              group.title.toLowerCase().contains(query) ||
              group.summary.toLowerCase().contains(query),
        );
    final tools = widget.workspace.catalog
        .toolsIn(widget.category.id)
        .where(
          (tool) =>
              query.isEmpty ||
              tool.name.toLowerCase().contains(query) ||
              tool.blurb.toLowerCase().contains(query),
        );
    final matches = <_CategoryItem>[
      ...groups.map(_CategoryGroupItem.new),
      ...tools.map(_CategoryToolItem.new),
    ];
    bool isFavorite(_CategoryItem item) => switch (item) {
      _CategoryGroupItem(:final category) =>
        widget.workspace.isCategoryFavorite(category.id),
      _CategoryToolItem(:final tool) => widget.workspace.isFavorite(tool.id),
    };
    final items = <_CategoryItem>[
      ...matches.where(isFavorite),
      ...matches.where((item) => !isFavorite(item)),
    ];
    return Scaffold(
      backgroundColor: context.c.bg,
      appBar: AppBar(
        title: Text(widget.category.title),
        actions: [
          IconButton(
            tooltip: widget.workspace.isCategoryFavorite(widget.category.id)
                ? 'Remove category favorite'
                : 'Add category favorite',
            onPressed: () => unawaited(
              widget.workspace.toggleCategoryFavorite(widget.category.id),
            ),
            icon: Icon(
              widget.workspace.isCategoryFavorite(widget.category.id)
                  ? Icons.star
                  : Icons.star_border,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _CategorySearch(
            hint: 'Search ${widget.category.title}',
            onChanged: (value) => setState(() => _query = value),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (items.isEmpty) return const _NoSearchResults();
                final gridColumns = constraints.maxWidth >= 720
                    ? 3
                    : constraints.maxWidth >= 360
                    ? 2
                    : 1;
                return GridView.builder(
                  key: PageStorageKey('category-${widget.category.id}'),
                  padding: const EdgeInsets.all(DrScale.space4),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: gridColumns,
                    mainAxisSpacing: DrScale.space3,
                    crossAxisSpacing: DrScale.space3,
                    childAspectRatio: gridColumns == 1 ? 1.25 : 0.88,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return switch (item) {
                      _CategoryGroupItem(:final category) => _CategoryTile(
                        category: category,
                        count: widget.workspace.catalog.toolCountUnder(
                          category.id,
                        ),
                        workspace: widget.workspace,
                        onTap: () => _openCategory(context, category),
                      ),
                      _CategoryToolItem(:final tool) => _ToolTile(
                        tool: tool,
                        workspace: widget.workspace,
                        onTap: () => _openTool(context, tool),
                      ),
                    };
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _openCategory(BuildContext context, ToolCategory category) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _CategoryPage(
          category: category,
          controller: widget.controller,
          workspace: widget.workspace,
        ),
      ),
    );
  }

  void _openTool(BuildContext context, Pm3Tool tool) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ToolPage(
          tool: tool,
          controller: widget.controller,
          workspace: widget.workspace,
        ),
      ),
    );
  }
}

class _CategorySearch extends StatelessWidget {
  const _CategorySearch({required this.hint, required this.onChanged});

  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      DrScale.space4,
      DrScale.space2,
      DrScale.space4,
      0,
    ),
    child: SizedBox(
      height: 42,
      child: TextField(
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          prefixIcon: const Icon(Icons.search, size: 19),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: DrScale.space3,
            vertical: DrScale.space2,
          ),
          filled: true,
          fillColor: context.c.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DrScale.radiusSm),
          ),
        ),
      ),
    ),
  );
}

class _NoSearchResults extends StatelessWidget {
  const _NoSearchResults();

  @override
  Widget build(BuildContext context) =>
      Center(child: Text('No matches', style: context.t.caption));
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.tool,
    required this.workspace,
    required this.onTap,
  });
  final Pm3Tool tool;
  final ToolWorkspace workspace;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final favorite = workspace.isFavorite(tool.id);
      final run = workspace.latestRunFor(tool.id);
      final running =
          run?.state is ToolRunQueued || run?.state is ToolRunRunning;
      return DrCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (running)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: context.c.accent,
                    ),
                  )
                else
                  Icon(Icons.build_outlined, size: 18, color: context.c.meta),
                const Spacer(),
                IconButton(
                  tooltip: favorite ? 'Remove favorite' : 'Add favorite',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => unawaited(workspace.toggleFavorite(tool.id)),
                  icon: Icon(
                    favorite ? Icons.star : Icons.star_border,
                    color: favorite ? context.c.accent : context.c.meta,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DrScale.space2),
            Text(
              tool.name,
              style: context.t.title.copyWith(fontSize: 17),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: DrScale.space1),
            Expanded(
              child: Text(
                tool.blurb,
                style: context.t.caption,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _ToolPage extends StatefulWidget {
  const _ToolPage({
    required this.tool,
    required this.controller,
    required this.workspace,
  });
  final Pm3Tool tool;
  final Pm3Controller controller;
  final ToolWorkspace workspace;

  @override
  State<_ToolPage> createState() => _ToolPageState();
}

class _ToolPageState extends State<_ToolPage> {
  late final Map<String, TextEditingController> _fields = {
    for (final arg in widget.tool.args)
      arg.key: TextEditingController(text: arg.defaultValue),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _values => {
    for (final entry in _fields.entries) entry.key: entry.value.text,
  };

  bool get _complete => widget.tool.args
      .where((arg) => arg.required)
      .every((arg) => _fields[arg.key]!.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.workspace, widget.controller]),
    builder: (context, _) {
      final run = widget.workspace.latestRunFor(widget.tool.id);
      final running =
          run?.state is ToolRunQueued || run?.state is ToolRunRunning;
      return Scaffold(
        backgroundColor: context.c.bg,
        appBar: AppBar(
          title: Text(widget.tool.name),
          actions: [
            IconButton(
              tooltip: widget.workspace.isFavorite(widget.tool.id)
                  ? 'Remove favorite'
                  : 'Add favorite',
              onPressed: () =>
                  unawaited(widget.workspace.toggleFavorite(widget.tool.id)),
              icon: Icon(
                widget.workspace.isFavorite(widget.tool.id)
                    ? Icons.star
                    : Icons.star_border,
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            DrScale.space4,
            DrScale.space4,
            DrScale.space4,
            DrScale.space8,
          ),
          children: [
            Text(
              widget.tool.blurb,
              style: context.t.bodySerif.copyWith(
                fontSize: 17,
                color: context.c.muted,
              ),
            ),
            if (widget.tool.risk != ToolRisk.readOnly) ...[
              const SizedBox(height: DrScale.space3),
              _RiskNotice(risk: widget.tool.risk),
            ],
            const SizedBox(height: DrScale.space5),
            for (final arg in widget.tool.args) ...[
              if (arg.toggle)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(arg.label, style: context.t.label),
                  subtitle: arg.hint.isEmpty
                      ? null
                      : Text(arg.hint, style: context.t.caption),
                  value: _fields[arg.key]!.text == 'true',
                  onChanged: (value) =>
                      setState(() => _fields[arg.key]!.text = value.toString()),
                )
              else ...[
                Text(
                  arg.required ? '${arg.label} · Required' : arg.label,
                  style: context.t.label,
                ),
                const SizedBox(height: DrScale.space2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _fields[arg.key],
                        onChanged: (_) => setState(() {}),
                        minLines: 1,
                        maxLines: 3,
                        style: context.t.mono.copyWith(color: context.c.fg),
                        decoration: InputDecoration(
                          hintText: arg.hint,
                          filled: true,
                          fillColor: context.c.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DrScale.radiusSm,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (arg.acceptsArtifacts) ...[
                      const SizedBox(width: DrScale.space2),
                      IconButton.outlined(
                        tooltip: 'Choose from Library',
                        onPressed: () => _pickArtifact(arg),
                        icon: const Icon(Icons.folder_open_outlined),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: DrScale.space4),
            ],
            DrCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const DrEyebrow('Command'),
                  const SizedBox(height: DrScale.space2),
                  SelectableText(
                    widget.tool.render(_values),
                    style: context.t.mono,
                  ),
                ],
              ),
            ),
            const SizedBox(height: DrScale.space4),
            DrButton(
              label: running ? 'Running' : 'Run',
              icon: running ? null : Icons.play_arrow_rounded,
              busy: running,
              expand: true,
              onPressed:
                  !running &&
                      _complete &&
                      (widget.tool.offline ||
                          widget.controller.state.toolsEnabled)
                  ? _run
                  : null,
            ),
            if (!widget.tool.offline &&
                !widget.controller.state.toolsEnabled) ...[
              const SizedBox(height: DrScale.space2),
              Text(
                'Connect a Proxmark3 to run this tool.',
                style: context.t.caption,
                textAlign: TextAlign.center,
              ),
            ],
            if (run != null) ...[
              const SizedBox(height: DrScale.space5),
              _RunPanel(run: run, workspace: widget.workspace),
            ],
          ],
        ),
      );
    },
  );

  Future<void> _run() async {
    if (widget.tool.risk == ToolRisk.destructive ||
        widget.tool.risk == ToolRisk.writesTag) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Run this tool?'),
          content: Text(
            widget.tool.risk == ToolRisk.destructive
                ? 'This operation can erase data on the tag.'
                : 'This operation writes to the tag.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Run'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await widget.workspace.run(widget.tool, _values);
  }

  Future<void> _pickArtifact(ToolArg arg) async {
    await widget.workspace.refreshArtifacts();
    if (!mounted) return;
    final artifact = await showModalBottomSheet<ToolArtifact>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final item in widget.workspace.artifacts)
              ListTile(
                leading: Icon(_artifactIcon(item.kind)),
                title: Text(item.name),
                subtitle: Text(
                  item.relativePath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (artifact == null) return;
    _fields[arg.key]!.text = widget.workspace.absoluteArtifactPath(artifact);
    setState(() {});
  }
}

class _RiskNotice extends StatelessWidget {
  const _RiskNotice({required this.risk});
  final ToolRisk risk;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        risk == ToolRisk.longRunning ? Icons.schedule : Icons.edit_outlined,
        size: 16,
        color: context.c.warn,
      ),
      const SizedBox(width: DrScale.space2),
      Expanded(
        child: Text(switch (risk) {
          ToolRisk.writesTag => 'Writes to the tag.',
          ToolRisk.destructive => 'Can erase data on the tag.',
          ToolRisk.longRunning => 'May take several minutes.',
          ToolRisk.readOnly => '',
        }, style: context.t.caption.copyWith(color: context.c.fg)),
      ),
    ],
  );
}

class _RunPanel extends StatelessWidget {
  const _RunPanel({required this.run, required this.workspace});
  final ToolRun run;
  final ToolWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final state = run.state;
    if (state is ToolRunQueued || state is ToolRunRunning) {
      return const DrNotice(
        title: 'Running',
        body: 'You can leave this page. The run will continue.',
      );
    }
    if (state is ToolRunFailed) {
      return DrNotice(
        title: 'Could not finish',
        body: state.message,
        tone: DrNoticeTone.danger,
      );
    }
    if (state is! ToolRunCompleted) return const SizedBox.shrink();
    final result = state.result;
    return DrCard(
      accented: !result.failed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(result.title, style: context.t.subhead),
          const SizedBox(height: DrScale.space4),
          for (final section in result.sections) ...[
            _ResultSectionView(section: section),
            const SizedBox(height: DrScale.space3),
          ],
          if (state.createdArtifactIds.isNotEmpty) ...[
            const Divider(),
            const SizedBox(height: DrScale.space2),
            Text(
              '${state.createdArtifactIds.length} saved file${state.createdArtifactIds.length == 1 ? '' : 's'} added to Library.',
              style: context.t.caption,
            ),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Raw output', style: context.t.label),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(
                  result.rawOutput,
                  style: context.t.monoSmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultSectionView extends StatelessWidget {
  const _ResultSectionView({required this.section});
  final ToolResultSection section;

  @override
  Widget build(BuildContext context) => switch (section) {
    ResultMessage(:final text, :final tone) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          tone == ToolResultTone.failure
              ? Icons.error_outline
              : Icons.check_circle_outline,
          size: 17,
          color: tone == ToolResultTone.failure
              ? context.c.danger
              : context.c.success,
        ),
        const SizedBox(width: DrScale.space2),
        Expanded(
          child: Text(text, style: context.t.bodySans.copyWith(fontSize: 14)),
        ),
      ],
    ),
    ResultFields(:final fields) => Column(
      children: [for (final field in fields) DrField(field.label, field.value)],
    ),
    ResultTable(:final rows) => _ResultTableView(rows: rows),
  };
}

class _ResultTableView extends StatelessWidget {
  const _ResultTableView({required this.rows});
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final width = rows
        .map((row) => row.length)
        .fold(0, (a, b) => a > b ? a : b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 0,
        columns: [
          for (var i = 0; i < width; i++)
            const DataColumn(label: SizedBox.shrink()),
        ],
        rows: [
          for (final row in rows)
            DataRow(
              cells: [
                for (var i = 0; i < width; i++)
                  DataCell(
                    Text(
                      i < row.length ? row[i] : '',
                      style: context.t.monoSmall,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

IconData _categoryIcon(String id) => switch (id) {
  'hf-mifare' ||
  'hf-mf' ||
  'hf-mfu' ||
  'hf-mfp' ||
  'hf-mfdes' => Icons.credit_card,
  'hf' => Icons.nfc,
  'lf' => Icons.sensors,
  'signals' => Icons.monitor_heart_outlined,
  'device' => Icons.memory_outlined,
  'smartcards' => Icons.sim_card_outlined,
  'analysis' => Icons.analytics_outlined,
  'utilities' => Icons.build_outlined,
  _ when id.startsWith('hf-') => Icons.contactless_outlined,
  _ when id.startsWith('lf-') => Icons.sensors_outlined,
  _ when id.startsWith('signals-') => Icons.timeline,
  _ when id.startsWith('smartcards-') => Icons.badge_outlined,
  _ => Icons.build_outlined,
};

IconData _artifactIcon(ArtifactKind kind) => switch (kind) {
  ArtifactKind.dump => Icons.inventory_2_outlined,
  ArtifactKind.keys => Icons.key_outlined,
  ArtifactKind.trace => Icons.timeline,
  ArtifactKind.capture => Icons.graphic_eq,
  ArtifactKind.dictionary => Icons.menu_book_outlined,
  ArtifactKind.image => Icons.image_outlined,
  ArtifactKind.report => Icons.description_outlined,
  ArtifactKind.file => Icons.insert_drive_file_outlined,
};
