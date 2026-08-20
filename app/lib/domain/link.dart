import 'dart:convert';

import 'package:flutter/foundation.dart';

/// A Proxmark3 the app can see but is not necessarily talking to.
@immutable
class Pm3Device {
  const Pm3Device({
    required this.address,
    required this.name,
    required this.bonded,
    required this.bonding,
    this.rssi,
  });

  factory Pm3Device.fromMap(Map<Object?, Object?> map) => Pm3Device(
    address: map['address']! as String,
    name: (map['name'] as String?) ?? '',
    bonded: (map['bonded'] as bool?) ?? false,
    bonding: (map['bonding'] as bool?) ?? false,
    rssi: map['rssi'] as int?,
  );

  final String address;
  final String name;
  final bool bonded;
  final bool bonding;
  final int? rssi;

  /// Proxmark3 add-ons advertise themselves recognisably, which lets the
  /// discovery list put real candidates above the rest of the room.
  bool get looksLikeProxmark {
    final n = name.toUpperCase();
    return n.contains('PM3') || n.contains('PROXMARK') || n.contains('RDV4');
  }

  String get label => name.isEmpty ? address : name;

  @override
  bool operator ==(Object other) =>
      other is Pm3Device && other.address == address;

  @override
  int get hashCode => address.hashCode;
}

@immutable
class LinkFlow {
  const LinkFlow({required this.up, required this.down});
  static const zero = LinkFlow(up: 0, down: 0);

  final int up;
  final int down;
}

@immutable
class SessionId {
  const SessionId(this.value);
  final int value;

  @override
  bool operator ==(Object other) => other is SessionId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

@immutable
class ScanId {
  const ScanId(this.value);
  final int value;

  @override
  bool operator ==(Object other) => other is ScanId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

@immutable
class PairingId {
  const PairingId(this.value);
  final int value;

  @override
  bool operator ==(Object other) => other is PairingId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

@immutable
class ProcessId {
  const ProcessId(this.value);
  final int value;

  @override
  bool operator ==(Object other) => other is ProcessId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

@immutable
class NativeSession {
  const NativeSession({
    required this.id,
    required this.port,
    required this.describe,
  });

  final SessionId id;
  final int port;
  final String describe;
}

@immutable
class VerifiedSession {
  const VerifiedSession({
    required this.native,
    required this.process,
    required this.device,
    required this.identity,
  });

  final NativeSession native;
  final ProcessId process;
  final Pm3Device device;
  final DeviceIdentity identity;
}

enum SessionFailureStage {
  permission,
  scan,
  pair,
  transport,
  client,
  handshake,
  command,
  disconnected,
}

sealed class Pm3Phase {
  const Pm3Phase();

  Pm3Device? get device => switch (this) {
    SessionPairing(:final device) => device,
    SessionConnecting(:final device) => device,
    SessionClientStarting(:final device) => device,
    SessionHandshaking(:final device) => device,
    SessionReady(:final session) => session.device,
    SessionDisconnecting(:final device) => device,
    SessionFailed(:final device) => device,
    _ => null,
  };
}

final class SessionChecking extends Pm3Phase {
  const SessionChecking();
}

final class SessionUnsupported extends Pm3Phase {
  const SessionUnsupported();
}

final class SessionPermissionRequired extends Pm3Phase {
  const SessionPermissionRequired();
}

final class SessionRadioOff extends Pm3Phase {
  const SessionRadioOff();
}

final class SessionIdle extends Pm3Phase {
  const SessionIdle();
}

final class SessionScanning extends Pm3Phase {
  const SessionScanning(this.id);
  final ScanId id;
}

final class SessionPairing extends Pm3Phase {
  const SessionPairing(this.id, this.device);
  final PairingId id;
  @override
  final Pm3Device device;
}

final class SessionConnecting extends Pm3Phase {
  const SessionConnecting(this.id, this.device);
  final SessionId id;
  @override
  final Pm3Device device;
}

final class SessionClientStarting extends Pm3Phase {
  const SessionClientStarting(this.native, this.device);
  final NativeSession native;
  @override
  final Pm3Device device;
}

final class SessionHandshaking extends Pm3Phase {
  const SessionHandshaking(this.native, this.process, this.device);
  final NativeSession native;
  final ProcessId process;
  @override
  final Pm3Device device;
}

final class SessionReady extends Pm3Phase {
  const SessionReady({required this.session, this.atPrompt = true});

  final VerifiedSession session;
  final bool atPrompt;

  SessionReady withPrompt(bool next) =>
      SessionReady(session: session, atPrompt: next);
}

final class SessionDisconnecting extends Pm3Phase {
  const SessionDisconnecting(this.device);
  @override
  final Pm3Device? device;
}

final class SessionFailed extends Pm3Phase {
  const SessionFailed({required this.reason, required this.stage, this.device});

  final String reason;
  final SessionFailureStage stage;
  @override
  final Pm3Device? device;
}

@immutable
class Pm3State {
  Pm3State({required this.phase, List<Pm3Device> devices = const []})
    : devices = List.unmodifiable(devices);

  final Pm3Phase phase;
  final List<Pm3Device> devices;

  bool get toolsEnabled => switch (phase) {
    SessionReady(:final atPrompt) => atPrompt,
    _ => false,
  };

  Pm3State withPhase(Pm3Phase next) => Pm3State(phase: next, devices: devices);

  Pm3State withDevices(List<Pm3Device> next) =>
      Pm3State(phase: phase, devices: next);
}

/// What the device reported about itself, parsed from `hw version`.
@immutable
class DeviceIdentity {
  const DeviceIdentity({
    required this.model,
    required this.firmware,
    required this.bootrom,
    required this.os,
    required this.features,
  });

  final String model;
  final String firmware;
  final String bootrom;
  final String os;

  /// Optional hardware the device reported, such as the smartcard reader or
  /// external flash. Presented as-is; the client already normalises the names.
  final Map<String, bool> features;

  /// Reads the `hw version` block. The client prints aligned `label..... value`
  /// rows under bracketed section headers, which is stable across releases.
  static DeviceIdentity? parse(String output) {
    final fields = <String, String>{};
    final row = RegExp(r'^\s*([A-Za-z][A-Za-z0-9 /._-]*?)\.{2,}\s*(.+?)\s*$');
    for (final line in const LineSplitter().convert(output)) {
      final m = row.firstMatch(line);
      if (m != null) fields[m.group(1)!.trim()] = m.group(2)!.trim();
    }
    if (fields.isEmpty) return null;

    bool present(String key) => (fields[key] ?? '').toLowerCase() == 'present';

    return DeviceIdentity(
      model: fields['Device'] ?? 'Proxmark3',
      firmware: fields['Firmware'] ?? '',
      bootrom: fields['Bootrom'] ?? '',
      os: fields['OS'] ?? '',
      features: {
        'External flash': present('External flash'),
        'Smartcard reader': present('Smartcard reader'),
        'Bluetooth add-on': present('FPC USART for BT add-on'),
      },
    );
  }
}

/// The result of one command run through [Pm3Session.run].
class Pm3Result {
  const Pm3Result({required this.command, required this.output});
  final String command;
  final String output;

  /// The client prefixes failures with a red `[!]` or `[!!]` marker.
  bool get failed =>
      RegExp(r'^\s*\[!{1,2}\]', multiLine: true).hasMatch(output);
}
