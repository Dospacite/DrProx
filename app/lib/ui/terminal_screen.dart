import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import 'widgets.dart';

/// A terminal, plus the keys a soft keyboard does not have.
///
/// Ctrl, Tab, Esc and the arrows are not optional for the proxmark3 client or
/// for a shell, and no Android keyboard offers them. The key bar is what makes
/// the difference between a terminal you can demo and one you can work in.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({
    super.key,
    required this.terminal,
    required this.onSend,
    this.header,
    this.quickCommands = const [],
    this.explicitInput = false,
  });

  final Terminal terminal;
  final ValueChanged<String> onSend;
  final Widget? header;

  /// Command chips offered above the key bar, inserted at the prompt.
  final List<String> quickCommands;
  final bool explicitInput;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _controller = TerminalController();
  final _commandController = TextEditingController();
  final _commandFocus = FocusNode();
  double _fontSize = 12;

  @override
  void dispose() {
    _controller.dispose();
    _commandController.dispose();
    _commandFocus.dispose();
    super.dispose();
  }

  void _send(String data) => widget.onSend(data);

  void _key(String data) {
    if (widget.explicitInput && data.length == 1 && data.codeUnitAt(0) >= 32) {
      _insertCommandText(data);
      return;
    }
    _send(data);
  }

  void _ctrlLetter(String letter) {
    // Ctrl+A is 0x01, so a control code is the letter's position in the alphabet.
    _send(String.fromCharCode(letter.toUpperCase().codeUnitAt(0) - 64));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    if (widget.explicitInput) {
      _insertCommandText(text);
    } else {
      _send(text);
    }
  }

  void _insertCommandText(String text) {
    final value = _commandController.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final updated = value.text.replaceRange(
      selection.start,
      selection.end,
      text,
    );
    _commandController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
    _commandFocus.requestFocus();
  }

  void _submitCommand() {
    final command = _commandController.text.trim();
    if (command.isEmpty) return;
    _send('$command\r');
    _commandController.clear();
    _commandFocus.unfocus();
  }

  void _pickQuickCommand(String command) {
    if (!widget.explicitInput) {
      _send(command);
      return;
    }
    _commandController.text = command;
    _commandController.selection = TextSelection.collapsed(
      offset: command.length,
    );
    _commandFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.header != null) widget.header!,
        _TextSizeBar(
          fontSize: _fontSize,
          onChanged: (value) => setState(() => _fontSize = value),
        ),
        Expanded(
          child: TerminalView(
            widget.terminal,
            controller: _controller,
            autofocus: !widget.explicitInput,
            readOnly: widget.explicitInput,
            hardwareKeyboardOnly: widget.explicitInput,
            backgroundOpacity: 1,
            padding: const EdgeInsets.symmetric(
              horizontal: DrScale.space3,
              vertical: DrScale.space2,
            ),
            textStyle: TerminalStyle(
              fontSize: _fontSize,
              fontFamily: DrFonts.mono,
              height: 1.25,
            ),
            theme: _terminalTheme(context),
          ),
        ),
        if (widget.explicitInput)
          _CommandComposer(
            controller: _commandController,
            focusNode: _commandFocus,
            onSubmit: _submitCommand,
          ),
        if (widget.quickCommands.isNotEmpty)
          _QuickBar(commands: widget.quickCommands, onPick: _pickQuickCommand),
        _KeyBar(onKey: _key, onCtrlLetter: _ctrlLetter, onPaste: _paste),
      ],
    );
  }

  /// The terminal palette is the design system's, so the transcript sits inside
  /// the app rather than looking like a console pasted on top of it.
  TerminalTheme _terminalTheme(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TerminalTheme(
      cursor: c.accent,
      selection: c.accent.withValues(alpha: 0.25),
      foreground: c.fg,
      background: c.bg,
      black: dark ? const Color(0xFF1A1915) : const Color(0xFF26251E),
      red: c.danger,
      green: c.success,
      yellow: c.warn,
      blue: dark ? const Color(0xFF9FBBE0) : const Color(0xFF3E6FA8),
      magenta: dark ? const Color(0xFFC0A8DD) : const Color(0xFF7A4FA8),
      cyan: dark ? const Color(0xFF8FC7C7) : const Color(0xFF2C7A7A),
      white: c.fg,
      brightBlack: c.meta,
      brightRed: c.danger,
      brightGreen: c.success,
      brightYellow: c.warn,
      brightBlue: dark ? const Color(0xFFBBD2EE) : const Color(0xFF2F5C93),
      brightMagenta: dark ? const Color(0xFFD6C4EC) : const Color(0xFF633D8C),
      brightCyan: dark ? const Color(0xFFAEDCDC) : const Color(0xFF1F6363),
      brightWhite: c.fg,
      searchHitBackground: c.warn,
      searchHitBackgroundCurrent: c.accent,
      searchHitForeground: c.bg,
    );
  }
}

class _TextSizeBar extends StatelessWidget {
  const _TextSizeBar({required this.fontSize, required this.onChanged});
  final double fontSize;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: DrScale.space2),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.borderSoft)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          IconButton(
            tooltip: 'Smaller text',
            visualDensity: VisualDensity.compact,
            onPressed: fontSize > 8 ? () => onChanged(fontSize - 1) : null,
            icon: const Icon(Icons.text_decrease, size: 18),
          ),
          IconButton(
            tooltip: 'Larger text',
            visualDensity: VisualDensity.compact,
            onPressed: fontSize < 22 ? () => onChanged(fontSize + 1) : null,
            icon: const Icon(Icons.text_increase, size: 18),
          ),
        ],
      ),
    );
  }
}

class _CommandComposer extends StatelessWidget {
  const _CommandComposer({
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(DrScale.space2),
      decoration: BoxDecoration(
        color: c.surfaceWarm,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSubmit(),
              style: context.t.mono.copyWith(color: c.fg),
              decoration: InputDecoration(
                hintText: 'Enter a command',
                isDense: true,
                filled: true,
                fillColor: c.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: DrScale.space3,
                  vertical: DrScale.space3,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DrScale.radiusSm),
                  borderSide: BorderSide(color: c.border),
                ),
              ),
            ),
          ),
          const SizedBox(width: DrScale.space2),
          IconButton.filled(
            tooltip: 'Run command',
            onPressed: onSubmit,
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ],
      ),
    );
  }
}

class _QuickBar extends StatelessWidget {
  const _QuickBar({required this.commands, required this.onPick});
  final List<String> commands;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.borderSoft)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: DrScale.space3,
          vertical: 6,
        ),
        itemCount: commands.length,
        separatorBuilder: (_, __) => const SizedBox(width: DrScale.space2),
        itemBuilder: (context, i) => InkWell(
          onTap: () => onPick(commands[i]),
          borderRadius: BorderRadius.circular(DrScale.radiusPill),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: DrScale.space3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DrScale.radiusPill),
              border: Border.all(color: c.border),
            ),
            child: Text(
              commands[i],
              style: context.t.monoSmall.copyWith(color: c.muted),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyBar extends StatelessWidget {
  const _KeyBar({
    required this.onKey,
    required this.onCtrlLetter,
    required this.onPaste,
  });

  final ValueChanged<String> onKey;
  final ValueChanged<String> onCtrlLetter;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceWarm,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: DrScale.space2,
              vertical: 6,
            ),
            children: [
              _Key('ESC', onTap: () => onKey('\x1b')),
              _Key('TAB', onTap: () => onKey('\t')),
              _Key('^C', onTap: () => onCtrlLetter('c')),
              _Key('^D', onTap: () => onCtrlLetter('d')),
              _Key('^L', onTap: () => onCtrlLetter('l')),
              _Key('^Z', onTap: () => onCtrlLetter('z')),
              _Key.icon(Icons.arrow_upward, onTap: () => onKey('\x1b[A')),
              _Key.icon(Icons.arrow_downward, onTap: () => onKey('\x1b[B')),
              _Key.icon(Icons.arrow_back, onTap: () => onKey('\x1b[D')),
              _Key.icon(Icons.arrow_forward, onTap: () => onKey('\x1b[C')),
              _Key('HOME', onTap: () => onKey('\x1b[H')),
              _Key('END', onTap: () => onKey('\x1b[F')),
              _Key('|', onTap: () => onKey('|')),
              _Key('-', onTap: () => onKey('-')),
              _Key('/', onTap: () => onKey('/')),
              _Key.icon(Icons.content_paste, onTap: onPaste),
            ],
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key(this.label, {required this.onTap}) : iconData = null;
  const _Key.icon(this.iconData, {required this.onTap}) : label = '';

  final String label;
  final IconData? iconData;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(DrScale.radiusSm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DrScale.radiusSm),
          child: Container(
            constraints: const BoxConstraints(minWidth: 42),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: DrScale.space2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DrScale.radiusSm),
              border: Border.all(color: c.border),
            ),
            child: iconData != null
                ? Icon(iconData, size: 16, color: c.fg)
                : Text(
                    label,
                    style: context.t.monoSmall.copyWith(
                      color: c.fg,
                      fontSize: 11,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shown above a terminal when its process is not running.
class TerminalIdleBanner extends StatelessWidget {
  const TerminalIdleBanner({
    super.key,
    required this.message,
    required this.action,
  });
  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(DrScale.space4),
    child: DrCard(
      child: Row(
        children: [
          Expanded(child: Text(message, style: context.t.caption)),
          const SizedBox(width: DrScale.space3),
          action,
        ],
      ),
    ),
  );
}
