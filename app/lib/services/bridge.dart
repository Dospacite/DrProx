import 'dart:async';

import 'package:flutter/services.dart';

import '../domain/link.dart';

enum AdapterAvailability { unsupported, permissionRequired, radioOff, ready }

/// Something the platform side reported without being asked.
sealed class BridgeEvent {
  const BridgeEvent();
}

class DeviceFound extends BridgeEvent {
  const DeviceFound(this.scan, this.device);
  final ScanId scan;
  final Pm3Device device;
}

class BondChanged extends BridgeEvent {
  const BondChanged(this.device);
  final Pm3Device device;
}

class ScanFinished extends BridgeEvent {
  const ScanFinished(this.scan);
  final ScanId scan;
}

class FlowChanged extends BridgeEvent {
  const FlowChanged(this.session, this.flow);
  final SessionId session;
  final LinkFlow flow;
}

class LinkClosed extends BridgeEvent {
  const LinkClosed(this.session, this.reason);
  final SessionId session;
  final String? reason;
}

class AdapterChanged extends BridgeEvent {
  const AdapterChanged(this.availability);
  final AdapterAvailability availability;
}

abstract interface class Pm3BridgeApi {
  Stream<BridgeEvent> get events;
  Future<AdapterAvailability> adapterAvailability();
  Future<bool> requestPermissions();
  Future<List<Pm3Device>> bondedDevices();
  Future<void> startScan(ScanId id);
  Future<void> stopScan(ScanId id);
  Future<Pm3Device> pair(PairingId id, Pm3Device device);
  Future<NativeSession> connect(SessionId id, Pm3Device device);
  Future<void> disconnect(SessionId id);
}

class Pm3Bridge implements Pm3BridgeApi {
  Pm3Bridge._();
  static final instance = Pm3Bridge._();

  static const _methods = MethodChannel('drprox/bridge');
  static const _events = EventChannel('drprox/bridge/events');

  Stream<BridgeEvent>? _stream;
  Future<bool>? _permissionRequest;

  @override
  Stream<BridgeEvent> get events => _stream ??= _events
      .receiveBroadcastStream()
      .map(_decode)
      .where((e) => e != null)
      .cast<BridgeEvent>();

  static BridgeEvent? _decode(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      throw const FormatException('bridge event is not a map');
    }
    final data = raw['data'];
    final map = data is Map<Object?, Object?>
        ? data
        : const <Object?, Object?>{};
    int requiredInt(String key) {
      final value = map[key];
      if (value is! num) throw FormatException('bridge event missing $key');
      return value.toInt();
    }

    Pm3Device requiredDevice() {
      final value = map['device'];
      if (value is! Map<Object?, Object?>) {
        throw const FormatException('bridge event missing device');
      }
      return Pm3Device.fromMap(value);
    }

    return switch (raw['type']) {
      'found' => DeviceFound(ScanId(requiredInt('scanId')), requiredDevice()),
      'bondChanged' => BondChanged(requiredDevice()),
      'scanFinished' => ScanFinished(ScanId(requiredInt('scanId'))),
      'flow' => FlowChanged(
        SessionId(requiredInt('sessionId')),
        LinkFlow(up: requiredInt('up'), down: requiredInt('down')),
      ),
      'linkClosed' => LinkClosed(
        SessionId(requiredInt('sessionId')),
        map['reason'] as String?,
      ),
      'adapterChanged' => AdapterChanged(
        _parseAvailability(map['availability']),
      ),
      _ => null,
    };
  }

  static AdapterAvailability _parseAvailability(Object? raw) => switch (raw) {
    'unsupported' => AdapterAvailability.unsupported,
    'permissionRequired' => AdapterAvailability.permissionRequired,
    'radioOff' => AdapterAvailability.radioOff,
    'ready' => AdapterAvailability.ready,
    _ => throw FormatException('unknown adapter availability: $raw'),
  };

  @override
  Future<AdapterAvailability> adapterAvailability() async {
    final m =
        await _methods.invokeMapMethod<String, Object?>('adapterState') ?? {};
    return _parseAvailability(m['availability']);
  }

  @override
  Future<bool> requestPermissions() {
    final current = _permissionRequest;
    if (current != null) return current;
    final request = _methods
        .invokeMethod<bool>('requestPermissions')
        .then((value) => value ?? false);
    _permissionRequest = request;
    return request.whenComplete(() => _permissionRequest = null);
  }

  @override
  Future<List<Pm3Device>> bondedDevices() async {
    final list =
        await _methods.invokeListMethod<Object?>('bondedDevices') ?? [];
    return list
        .cast<Map<Object?, Object?>>()
        .map(Pm3Device.fromMap)
        .toList(growable: false);
  }

  @override
  Future<void> startScan(ScanId id) async {
    final started =
        await _methods.invokeMethod<bool>('startScan', {'scanId': id.value}) ??
        false;
    if (!started) {
      throw StateError('Android could not start Bluetooth discovery');
    }
  }

  @override
  Future<void> stopScan(ScanId id) =>
      _methods.invokeMethod<void>('stopScan', {'scanId': id.value});

  @override
  Future<Pm3Device> pair(PairingId id, Pm3Device device) async {
    final map = await _methods.invokeMapMethod<String, Object?>('pair', {
      'pairingId': id.value,
      'address': device.address,
    });
    if (map == null) throw StateError('Android returned no pairing result');
    return Pm3Device.fromMap(map);
  }

  @override
  Future<NativeSession> connect(SessionId id, Pm3Device device) async {
    final m = await _methods.invokeMapMethod<String, Object?>('connect', {
      'sessionId': id.value,
      'address': device.address,
    });
    if (m == null) throw StateError('bridge returned no port');
    final returnedId = (m['sessionId'] as num).toInt();
    if (returnedId != id.value) {
      throw StateError('bridge returned a stale session');
    }
    return NativeSession(
      id: id,
      port: (m['port'] as num).toInt(),
      describe: m['describe'] as String,
    );
  }

  @override
  Future<void> disconnect(SessionId id) =>
      _methods.invokeMethod<void>('disconnect', {'sessionId': id.value});
}

/// Filesystem locations the app was given by Android.
class RuntimePaths {
  const RuntimePaths({
    required this.nativeLibraryDir,
    required this.filesDir,
    required this.cacheDir,
  });

  final String nativeLibraryDir;
  final String filesDir;
  final String cacheDir;

  static const _channel = MethodChannel('drprox/runtime');

  static Future<RuntimePaths> load() async {
    final m = await _channel.invokeMapMethod<String, Object?>('paths');
    if (m == null) throw StateError('runtime paths unavailable');
    return RuntimePaths(
      nativeLibraryDir: m['nativeLibraryDir']! as String,
      filesDir: m['filesDir']! as String,
      cacheDir: m['cacheDir']! as String,
    );
  }
}
