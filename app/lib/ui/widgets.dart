import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';

/// A lifted surface with the system's ring-and-diffusion depth. The design
/// system has no crisp drop shadow anywhere; edges are a 1px warm ring.
class DrCard extends StatelessWidget {
  const DrCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(DrScale.space4),
    this.onTap,
    this.accented = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool accented;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(DrScale.radiusMd),
        border: Border.all(color: accented ? c.accent : c.border),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DrScale.radiusMd),
        splashColor: c.accent.withValues(alpha: 0.08),
        highlightColor: c.accent.withValues(alpha: 0.04),
        child: content,
      ),
    );
  }
}

/// Uppercase micro label. Used where a section needs naming without competing
/// with the content underneath it.
class DrEyebrow extends StatelessWidget {
  const DrEyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: context.t.micro.copyWith(color: color));
}

enum DrButtonKind { primary, secondary, ghost, danger }

/// The system's button. Hover on Cursor shifts the label to crimson rather than
/// darkening the fill; on touch the equivalent is the pressed state, so the
/// label shift lands on press instead.
class DrButton extends StatefulWidget {
  const DrButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.kind = DrButtonKind.primary,
    this.busy = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final DrButtonKind kind;
  final bool busy;
  final bool expand;

  @override
  State<DrButton> createState() => _DrButtonState();
}

class _DrButtonState extends State<DrButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = widget.onPressed != null && !widget.busy;

    final (bg, fg, border) = switch (widget.kind) {
      DrButtonKind.primary => (c.accent, c.accentOn, c.accent),
      DrButtonKind.secondary => (c.surfaceWarm, c.fg, c.border),
      DrButtonKind.ghost => (Colors.transparent, c.fg, c.border),
      DrButtonKind.danger => (Colors.transparent, c.danger, c.danger),
    };

    final labelColor = !enabled
        ? c.meta
        : (_pressed && widget.kind != DrButtonKind.primary ? c.danger : fg);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onPressed : null,
        child: ExcludeSemantics(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.ease,
            width: widget.expand ? double.infinity : null,
            padding: const EdgeInsets.symmetric(
              horizontal: DrScale.space4,
              vertical: DrScale.space3,
            ),
            decoration: BoxDecoration(
              color: enabled ? bg : c.borderSoft,
              borderRadius: BorderRadius.circular(DrScale.radiusSm),
              border: Border.all(color: enabled ? border : c.border),
            ),
            child: Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.busy)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: labelColor,
                    ),
                  )
                else if (widget.icon != null)
                  Icon(widget.icon, size: 16, color: labelColor),
                if (widget.busy || widget.icon != null)
                  const SizedBox(width: DrScale.space2),
                Flexible(
                  child: Text(
                    widget.label,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.label.copyWith(color: labelColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A labelled value row, set in mono so figures line up down the column.
class DrField extends StatelessWidget {
  const DrField(this.label, this.value, {super.key, this.valueColor});
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DrScale.space1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 2, child: Text(label, style: context.t.caption)),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: context.t.monoSmall.copyWith(color: valueColor ?? c.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Empty and error states get direction, not decoration.
class DrNotice extends StatelessWidget {
  const DrNotice({
    super.key,
    required this.title,
    required this.body,
    this.action,
    this.tone = DrNoticeTone.neutral,
  });

  final String title;
  final String body;
  final Widget? action;
  final DrNoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final accent = switch (tone) {
      DrNoticeTone.neutral => c.meta,
      DrNoticeTone.warn => c.warn,
      DrNoticeTone.danger => c.danger,
    };
    return DrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: DrScale.space2),
              Expanded(
                child: Text(
                  title,
                  style: context.t.title.copyWith(fontSize: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: DrScale.space2),
          Text(
            body,
            style: context.t.bodySerif.copyWith(fontSize: 16, color: c.muted),
          ),
          if (action != null) ...[
            const SizedBox(height: DrScale.space4),
            action!,
          ],
        ],
      ),
    );
  }
}

enum DrNoticeTone { neutral, warn, danger }
