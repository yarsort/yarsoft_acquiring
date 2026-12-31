import 'package:test/test.dart';
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

void main() {
  final device = TerminalDevice(
    id: 'desk-02',
    name: 'Checkout 2',
    protocol: Bpos.protocolId,
    connection: SerialConnection('COM4'),
  );

  test('B-POS1 registry and profile defaults require no COM activation', () {
    final restored = TerminalDevice.fromJson(device.toJson());
    final terminal = ProtocolRegistry().create(restored) as Bpos;
    expect(terminal.baudRate, 115200);
    expect(terminal.timeout, const Duration(minutes: 3));
    expect(terminal, isA<TerminalReceipts>());
    expect(terminal, isNot(isA<MerchantDirectory>()));
    expect(() => Bpos(device, baudRate: 0), throwsArgumentError);
  });

  test('B-POS1 rejects printing on the device before opening COM', () async {
    await expectLater(
      Bpos(device).getLastReceipt(printOnTerminal: true),
      throwsA(
        isA<TerminalException>().having(
          (e) => e.issue,
          'issue',
          TerminalIssue.unsupported,
        ),
      ),
    );
  });
}
