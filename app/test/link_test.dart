import 'package:drprox/domain/link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeviceIdentity.parse', () {
    // Captured from the real RDV4 over the app's own bridge.
    const hwVersion = '''
 [ Client ]
  client.................. Iceman/master
 [ Proxmark3 RFID instrument ]
  Device.................. RDV4
  Firmware................ RDV4
  Bootrom................. Iceman/master/da50946-suspect 2026-08-09
  OS...................... Iceman/master/da50946-suspect 2026-08-09
  External flash.......... present
  Smartcard reader........ present
  FPC USART for BT add-on... present
''';

    test('reads the model and features from a real version block', () {
      final id = DeviceIdentity.parse(hwVersion)!;
      expect(id.model, 'RDV4');
      expect(id.features['External flash'], isTrue);
      expect(id.features['Smartcard reader'], isTrue);
      expect(id.features['Bluetooth add-on'], isTrue);
    });

    test('absent hardware reads as absent, not missing', () {
      final id = DeviceIdentity.parse(
        '  Device.................. RDV4\n'
        '  Smartcard reader........ absent',
      )!;
      expect(id.features['Smartcard reader'], isFalse);
    });

    test('returns null on output that has no fields', () {
      expect(DeviceIdentity.parse('no aligned rows here'), isNull);
    });
  });

  group('Pm3Device', () {
    test('recognises Proxmark add-ons by name', () {
      const pm3 = Pm3Device(
        address: 'AA',
        name: 'PM3_RDV4.0',
        bonded: false,
        bonding: false,
      );
      const other = Pm3Device(
        address: 'BB',
        name: 'Pixel Buds',
        bonded: false,
        bonding: false,
      );
      expect(pm3.looksLikeProxmark, isTrue);
      expect(other.looksLikeProxmark, isFalse);
    });
  });

  group('Pm3Result', () {
    test('flags client error markers', () {
      const ok = Pm3Result(command: 'hw status', output: '[+] all good');
      const bad = Pm3Result(command: 'hw status', output: '[!!] ERROR: nope');
      expect(ok.failed, isFalse);
      expect(bad.failed, isTrue);
    });
  });
}
