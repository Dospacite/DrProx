import 'dart:async';

import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import '../domain/artifacts.dart';
import '../services/tool_workspace.dart';
import 'widgets.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.workspace});
  final ToolWorkspace workspace;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  ArtifactKind? _filter;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.workspace,
    builder: (context, _) {
      final items = widget.workspace.artifacts
          .where((item) => _filter == null || item.kind == _filter)
          .toList();
      return RefreshIndicator(
        onRefresh: widget.workspace.refreshArtifacts,
        color: context.c.accent,
        backgroundColor: context.c.surface,
        child: CustomScrollView(
          key: const PageStorageKey('library'),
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Library',
                          style: context.t.section.copyWith(fontSize: 32),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh Library',
                        onPressed: () =>
                            unawaited(widget.workspace.refreshArtifacts()),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: DrScale.space2),
                  Text(
                    'Dumps, keys, traces, captures, and reports saved by Proxmark3.',
                    style: context.t.bodySerif.copyWith(
                      fontSize: 17,
                      color: context.c.muted,
                    ),
                  ),
                  const SizedBox(height: DrScale.space4),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _FilterChip(
                          label: 'All',
                          selected: _filter == null,
                          onTap: () => setState(() => _filter = null),
                        ),
                        for (final kind in ArtifactKind.values)
                          _FilterChip(
                            label: _kindLabel(kind),
                            selected: _filter == kind,
                            onTap: () => setState(() => _filter = kind),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (items.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.all(DrScale.space4),
                sliver: SliverToBoxAdapter(
                  child: DrNotice(
                    title: _filter == null
                        ? 'Nothing saved yet'
                        : 'No ${_kindLabel(_filter!).toLowerCase()}',
                    body: _filter == null
                        ? 'Files created by tools will appear here.'
                        : 'Choose another file type or pull down to refresh.',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  DrScale.space4,
                  0,
                  DrScale.space4,
                  DrScale.space8,
                ),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: DrScale.space3),
                  itemBuilder: (context, index) => _ArtifactTile(
                    artifact: items[index],
                    onTap: () => _showArtifact(items[index]),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  void _showArtifact(ToolArtifact artifact) {
    final compatible = widget.workspace.catalog.tools
        .where((tool) => tool.args.any((arg) => arg.acceptsArtifacts))
        .take(8)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            DrScale.space4,
            0,
            DrScale.space4,
            DrScale.space5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(artifact.name, style: context.t.subhead),
              const SizedBox(height: DrScale.space3),
              DrField('Type', _kindLabel(artifact.kind)),
              DrField('Size', _formatBytes(artifact.bytes)),
              DrField('Saved', _formatDate(artifact.modifiedAt)),
              const SizedBox(height: DrScale.space3),
              SelectableText(artifact.relativePath, style: context.t.monoSmall),
              if (compatible.isNotEmpty) ...[
                const SizedBox(height: DrScale.space5),
                const DrEyebrow('Available in tools'),
                const SizedBox(height: DrScale.space2),
                Text(
                  compatible.map((tool) => tool.name).join(', '),
                  style: context.t.caption,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: DrScale.space2),
    child: FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    ),
  );
}

class _ArtifactTile extends StatelessWidget {
  const _ArtifactTile({required this.artifact, required this.onTap});
  final ToolArtifact artifact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => DrCard(
    onTap: onTap,
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.c.surfaceWarm,
            borderRadius: BorderRadius.circular(DrScale.radiusSm),
          ),
          child: Icon(_kindIcon(artifact.kind), color: context.c.accent),
        ),
        const SizedBox(width: DrScale.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                artifact.name,
                style: context.t.title.copyWith(fontSize: 17),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: DrScale.space1),
              Text(
                '${_kindLabel(artifact.kind)} · ${_formatBytes(artifact.bytes)}',
                style: context.t.caption,
              ),
            ],
          ),
        ),
        const SizedBox(width: DrScale.space2),
        Icon(Icons.chevron_right, color: context.c.meta),
      ],
    ),
  );
}

String _kindLabel(ArtifactKind kind) => switch (kind) {
  ArtifactKind.dump => 'Dumps',
  ArtifactKind.keys => 'Keys',
  ArtifactKind.trace => 'Traces',
  ArtifactKind.capture => 'Captures',
  ArtifactKind.dictionary => 'Dictionaries',
  ArtifactKind.image => 'Images',
  ArtifactKind.report => 'Reports',
  ArtifactKind.file => 'Files',
};

IconData _kindIcon(ArtifactKind kind) => switch (kind) {
  ArtifactKind.dump => Icons.inventory_2_outlined,
  ArtifactKind.keys => Icons.key_outlined,
  ArtifactKind.trace => Icons.timeline,
  ArtifactKind.capture => Icons.graphic_eq,
  ArtifactKind.dictionary => Icons.menu_book_outlined,
  ArtifactKind.image => Icons.image_outlined,
  ArtifactKind.report => Icons.description_outlined,
  ArtifactKind.file => Icons.insert_drive_file_outlined,
};

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _formatDate(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} '
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
