import 'package:flutter/material.dart';

import '../design/theme.dart';
import '../design/tokens.dart';
import '../domain/link.dart';
import '../services/pm3_controller.dart';
import 'widgets.dart';

class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key, required this.controller});

  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final c = context.c;
    final phase = controller.phase;
    final ready =
        phase is! SessionChecking &&
        phase is! SessionUnsupported &&
        phase is! SessionPermissionRequired &&
        phase is! SessionRadioOff;

    return RefreshIndicator(
      color: c.accent,
      backgroundColor: c.surface,
      onRefresh: controller.reconcile,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          DrScale.space4,
          DrScale.space5,
          DrScale.space4,
          DrScale.space8,
        ),
        children: [
          const DrEyebrow('Device'),
          const SizedBox(height: DrScale.space2),
          Text(
            'Find your Proxmark3',
            style: context.t.section.copyWith(fontSize: 32),
          ),
          const SizedBox(height: DrScale.space2),
          Text(
            'Bluetooth add-ons pair with the PIN 1234.',
            style: context.t.bodySerif.copyWith(fontSize: 17, color: c.muted),
          ),
          const SizedBox(height: DrScale.space6),
          switch (phase) {
            SessionChecking() => const DrNotice(
              title: 'Checking Bluetooth',
              body: 'Looking for available devices.',
            ),
            SessionUnsupported() => const DrNotice(
              title: 'No Bluetooth radio',
              body: 'This device cannot reach a wireless Proxmark3.',
              tone: DrNoticeTone.danger,
            ),
            SessionPermissionRequired() => DrNotice(
              title: 'Bluetooth access needed',
              body: 'Allow nearby-device access to scan, pair, and connect.',
              action: DrButton(
                label: 'Grant access',
                icon: Icons.bluetooth_searching,
                onPressed: controller.requestPermissions,
              ),
            ),
            SessionRadioOff() => DrNotice(
              title: 'Bluetooth is off',
              body: 'Turn Bluetooth on, then check again.',
              tone: DrNoticeTone.warn,
              action: DrButton(
                label: 'Check again',
                icon: Icons.refresh,
                kind: DrButtonKind.secondary,
                onPressed: controller.reconcile,
              ),
            ),
            _ => _ScanControls(controller: controller),
          },
          if (phase case SessionFailed(:final reason)) ...[
            const SizedBox(height: DrScale.space4),
            DrNotice(
              title: 'Connection failed',
              body:
                  '$reason\n\nCheck that the add-on is powered, advertising, '
                  'and in range, then try again.',
              tone: DrNoticeTone.danger,
            ),
          ],
          if (phase case SessionReady(:final session)) ...[
            const SizedBox(height: DrScale.space6),
            _IdentityCard(session: session),
          ],
          const SizedBox(height: DrScale.space6),
          if (ready) ...[
            DrEyebrow(
              controller.devices.isEmpty ? 'Nothing found yet' : 'Nearby',
            ),
            const SizedBox(height: DrScale.space3),
            if (controller.devices.isEmpty)
              DrNotice(
                title: 'No devices yet',
                body:
                    'Power the Proxmark3 add-on and start a scan. Likely '
                    'Proxmark3 devices are listed first.',
                action: DrButton(
                  label: 'Scan',
                  icon: Icons.radar,
                  onPressed: phase is SessionIdle || phase is SessionFailed
                      ? controller.startScan
                      : null,
                ),
              )
            else
              ...controller.devices.map(
                (device) => Padding(
                  padding: const EdgeInsets.only(bottom: DrScale.space3),
                  child: _DeviceTile(device: device, controller: controller),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ScanControls extends StatelessWidget {
  const _ScanControls({required this.controller});

  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) {
    final phase = controller.phase;
    final scanning = phase is SessionScanning;
    final hasSession =
        phase is SessionConnecting ||
        phase is SessionClientStarting ||
        phase is SessionHandshaking ||
        phase is SessionReady ||
        phase is SessionDisconnecting;
    final canScan = phase is SessionIdle || phase is SessionFailed || scanning;
    return Row(
      children: [
        Expanded(
          child: DrButton(
            label: scanning ? 'Scanning' : 'Scan for devices',
            icon: scanning ? null : Icons.radar,
            busy: scanning,
            expand: true,
            onPressed: canScan
                ? (scanning ? controller.stopScan : controller.startScan)
                : null,
          ),
        ),
        if (hasSession) ...[
          const SizedBox(width: DrScale.space3),
          DrButton(
            label: phase is SessionReady ? 'Disconnect' : 'Cancel',
            kind: DrButtonKind.danger,
            busy: phase is SessionDisconnecting,
            onPressed: phase is SessionDisconnecting
                ? null
                : controller.disconnect,
          ),
        ],
      ],
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.controller});

  final Pm3Device device;
  final Pm3Controller controller;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final phase = controller.phase;
    final current = phase.device == device;
    final busy =
        current &&
        (phase is SessionPairing ||
            phase is SessionConnecting ||
            phase is SessionClientStarting ||
            phase is SessionHandshaking);
    final connected = current && phase is SessionReady;
    final canAct = phase is SessionIdle || phase is SessionFailed;

    return DrCard(
      accented: connected,
      onTap: canAct ? () => _act(context) : null,
      child: Row(
        children: [
          Icon(
            device.looksLikeProxmark ? Icons.nfc : Icons.bluetooth,
            size: 20,
            color: device.looksLikeProxmark ? c.accent : c.meta,
          ),
          const SizedBox(width: DrScale.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.label,
                  style: context.t.title.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    device.address,
                    if (device.rssi != null) '${device.rssi} dBm',
                    if (device.bonded) 'paired',
                  ].join('  ·  '),
                  style: context.t.monoSmall.copyWith(
                    color: c.muted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DrScale.space3),
          if (connected)
            DrEyebrow('Connected', color: c.success)
          else if (busy)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: c.accent,
              ),
            )
          else
            DrButton(
              label: device.bonded ? 'Connect' : 'Pair',
              kind: device.looksLikeProxmark
                  ? DrButtonKind.primary
                  : DrButtonKind.secondary,
              onPressed: canAct ? () => _act(context) : null,
            ),
        ],
      ),
    );
  }

  void _act(BuildContext context) {
    if (device.bonded) {
      controller.connect(device);
      return;
    }
    controller.pair(device);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Enter 1234 if Android asks for a PIN.')),
    );
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.session});

  final VerifiedSession session;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final identity = session.identity;
    return DrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceReportHeader(deviceLabel: session.device.label),
          const SizedBox(height: DrScale.space3),
          Text(identity.model, style: context.t.subhead),
          const SizedBox(height: DrScale.space3),
          Divider(color: c.borderSoft, height: 1),
          const SizedBox(height: DrScale.space2),
          if (identity.os.isNotEmpty) DrField('Firmware', identity.os),
          if (identity.bootrom.isNotEmpty) DrField('Bootrom', identity.bootrom),
          for (final entry in identity.features.entries)
            DrField(
              entry.key,
              entry.value ? 'present' : 'absent',
              valueColor: entry.value ? c.success : c.meta,
            ),
        ],
      ),
    );
  }
}

class DeviceReportHeader extends StatelessWidget {
  const DeviceReportHeader({super.key, required this.deviceLabel});
  final String deviceLabel;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const DrEyebrow('Reported by the device'),
      const SizedBox(width: DrScale.space3),
      Expanded(
        child: Text(
          deviceLabel,
          textAlign: TextAlign.right,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.t.monoSmall.copyWith(
            color: context.c.muted,
            fontSize: 10,
          ),
        ),
      ),
    ],
  );
}
