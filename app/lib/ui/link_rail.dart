import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import '../domain/link.dart';
import '../services/pm3_controller.dart';

/// A static connection summary. It redraws only when connection state changes.
class LinkRail extends StatelessWidget {
  const LinkRail({super.key, required this.controller, this.onTap});

  final Pm3Controller controller;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = context.c;
      final phase = controller.phase;
      final (dot, label, detail) = switch (phase) {
        SessionChecking() => (c.meta, 'Bluetooth', 'Checking availability'),
        SessionUnsupported() => (c.danger, 'Bluetooth', 'Not supported'),
        SessionPermissionRequired() => (
          c.warn,
          'Bluetooth',
          'Permission needed',
        ),
        SessionRadioOff() => (c.warn, 'Bluetooth', 'Radio is off'),
        SessionIdle() => (c.meta, 'No device', 'Pick one on Device'),
        SessionScanning() => (c.warn, 'Bluetooth', 'Scanning'),
        SessionPairing(:final device) => (c.warn, device.label, 'Pairing'),
        SessionConnecting(:final device) => (
          c.warn,
          device.label,
          'Connecting',
        ),
        SessionClientStarting(:final device) => (
          c.warn,
          device.label,
          'Connecting',
        ),
        SessionHandshaking(:final device) => (
          c.warn,
          device.label,
          'Connecting',
        ),
        SessionReady(:final session) => (
          c.success,
          session.device.label,
          'Connected',
        ),
        SessionDisconnecting(:final device) => (
          c.warn,
          device?.label ?? 'Device',
          'Disconnecting',
        ),
        SessionFailed(:final device, :final reason) => (
          c.danger,
          device?.label ?? 'Connection failed',
          reason,
        ),
      };

      return Material(
        color: c.surfaceWarm,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: DrScale.space4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: DrScale.space3),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.label.copyWith(fontSize: 13),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.monoSmall.copyWith(
                          color: c.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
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
