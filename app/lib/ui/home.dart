import 'dart:async';

import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import '../domain/link.dart';
import '../services/pm3_controller.dart';
import '../services/tool_workspace.dart';
import 'device_screen.dart';
import 'library_screen.dart';
import 'link_rail.dart';
import 'terminal_screen.dart';
import 'tools_screen.dart';

/// The five destinations, in the order a session moves through them.
enum DrTab {
  device('Device', Icons.nfc_outlined),
  tools('Tools', Icons.build_outlined),
  library('Library', Icons.folder_outlined),
  pm3('Proxmark3', Icons.terminal_outlined),
  shell('Shell', Icons.code_outlined);

  const DrTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.controller,
    required this.workspace,
    required this.onToggleTheme,
  });

  final Pm3Controller controller;
  final ToolWorkspace workspace;
  final VoidCallback onToggleTheme;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  DrTab _tab = DrTab.device;
  bool _shellStarted = false;

  Pm3Controller get controller => widget.controller;

  void _go(DrTab tab) {
    if (tab == DrTab.shell && !_shellStarted) {
      unawaited(controller.shell.launch());
      _shellStarted = true;
    }
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: _tab == DrTab.pm3 || _tab == DrTab.shell
          ? null
          : _appBar(context),
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _tab.index,
              children: [
                DeviceScreen(controller: controller),
                ToolsScreen(
                  controller: controller,
                  workspace: widget.workspace,
                  active: _tab == DrTab.tools,
                ),
                LibraryScreen(workspace: widget.workspace),
                _tab == DrTab.pm3
                    ? _Pm3Terminal(controller: controller)
                    : const SizedBox.shrink(),
                _tab == DrTab.shell
                    ? _ShellTerminal(controller: controller)
                    : const SizedBox.shrink(),
              ],
            ),
          ),
          LinkRail(controller: controller, onTap: () => _go(DrTab.device)),
        ],
      ),
      bottomNavigationBar: _nav(context),
    );
  }

  PreferredSizeWidget _appBar(BuildContext context) {
    final c = context.c;
    return AppBar(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleSpacing: DrScale.space4,
      title: Row(
        children: [
          Text('Dr', style: context.t.title.copyWith(color: c.accent)),
          Text('Prox', style: context.t.title),
        ],
      ),
      actions: [
        IconButton(
          onPressed: widget.onToggleTheme,
          icon: Icon(
            Theme.of(context).brightness == Brightness.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            color: c.fg,
          ),
          tooltip: 'Switch theme',
        ),
        const SizedBox(width: DrScale.space2),
      ],
    );
  }

  Widget _nav(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = context.c;
        return Container(
          decoration: BoxDecoration(
            color: c.surfaceWarm,
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 60,
              child: Row(
                children: [
                  for (final tab in DrTab.values)
                    Expanded(
                      child: _NavItem(
                        tab: tab,
                        selected: _tab == tab,
                        badge:
                            tab == DrTab.device &&
                            controller.phase is SessionReady,
                        onTap: () => _go(tab),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
    this.badge = false,
  });

  final DrTab tab;
  final bool selected;
  final VoidCallback onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = selected ? c.accent : c.muted;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(tab.icon, size: 22, color: color),
              if (badge)
                Positioned(
                  right: -4,
                  top: -2,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: c.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            tab.label,
            style: context.t.micro.copyWith(
              color: color,
              letterSpacing: 0.3,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _Pm3Terminal extends StatelessWidget {
  const _Pm3Terminal({required this.controller});
  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      bottom: false,
      child: TerminalScreen(
        terminal: controller.pm3Terminal,
        onSend: controller.sendTerminalInput,
        quickCommands: const [
          'hw status',
          'hw tune',
          'auto',
          'hf search',
          'lf search',
          'hf mf autopwn',
          'data plot',
          'help',
        ],
        header: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => _TerminalHeader(
            title: 'Proxmark3',
            subtitle: switch (controller.phase) {
              SessionReady(:final session) => session.device.label,
              SessionConnecting() => 'Connecting',
              SessionClientStarting() => 'Starting',
              SessionHandshaking() => 'Checking device',
              SessionFailed() => 'Disconnected',
              _ => 'Not connected',
            },
            accent: controller.phase is SessionReady ? c.success : c.meta,
          ),
        ),
        explicitInput: true,
      ),
    );
  }
}

class _ShellTerminal extends StatelessWidget {
  const _ShellTerminal({required this.controller});
  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: TerminalScreen(
        terminal: controller.shell.terminal,
        onSend: controller.shell.send,
        quickCommands: const [
          'ls',
          'pwd',
          'cd ~',
          'cat ',
          'clear',
          'ps',
          'df -h',
        ],
        header: const _TerminalHeader(title: 'Shell', subtitle: 'Ready'),
      ),
    );
  }
}

class _TerminalHeader extends StatelessWidget {
  const _TerminalHeader({
    required this.title,
    required this.subtitle,
    this.accent,
  });
  final String title;
  final String subtitle;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        DrScale.space4,
        DrScale.space3,
        DrScale.space4,
        DrScale.space3,
      ),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: accent ?? c.meta,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: DrScale.space2),
          Text(title, style: context.t.label),
          const SizedBox(width: DrScale.space3),
          Expanded(
            child: Text(
              subtitle,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.t.monoSmall.copyWith(color: c.muted, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
