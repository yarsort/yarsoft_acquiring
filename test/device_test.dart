import 'dart:convert';

import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';
import 'package:test/test.dart';

import 'protocols/json/connection.dart';

void main() {
  final device = TerminalDevice(
    id: 'desk-1',
    name: 'Каса 1',
    protocol: PrivatBankJson.protocolId,
    connection: SerialConnection('com12'),
  );

  test('serial settings round trip and rename preserve identity', () {
    final copy = TerminalDevice.fromJson(jsonDecode(jsonEncode(device)))
        .copyWith(name: 'Каса 2');
    expect(copy.id, device.id);
    expect(copy.name, 'Каса 2');
    expect(copy.connection.endpoint, 'COM12');
    expect(ProtocolRegistry().create(copy), isA<PrivatBankJson>());
  });

  test('no silent fallback or duplicate registrations', () {
    final registry = ProtocolRegistry();
    final other = device.copyWith(protocol: 'custom');
    expect(() => registry.create(other), throwsUnsupportedError);
    registry.register('custom', (settings) {
      expect(settings.id, device.id);
      return const PrivatBankJson('localhost');
    });
    expect(registry.create(other), isA<AcquiringTerminal>());
    expect(
      () => registry.register('custom', PrivatBankJson.fromDevice),
      throwsArgumentError,
    );
  });

  test('invalid connection settings', () {
    expect(() => TcpConnection('', port: 2000), throwsArgumentError);
    expect(() => TcpConnection('host', port: 65536), throwsArgumentError);
    expect(() => SerialConnection('COM0'), throwsArgumentError);
  });

  test('registry selects TCP endpoint and merchant directory', () async {
    final local = await localConnection([
      (handshake, ready),
      (
        '{"method":"ServiceMessage","step":0,"params":{"msgType":"getMerchantList"}}\x00',
        '{"method":"ServiceMessage","step":0,"params":{"msgType":"getMerchantList","1":" Test ","2":" "},"error":false}\x00',
      ),
    ]);
    final tcp = device.copyWith(
      connection: TcpConnection(local.host, port: local.port),
    );
    final terminal = ProtocolRegistry().create(
      TerminalDevice.fromJson(jsonDecode(jsonEncode(tcp))),
    );
    expect(await (terminal as MerchantDirectory).getMerchantList(), {
      '1': 'Test',
      '2': '',
    });
  });

  for (final method in ['Audit', 'Verify']) {
    test('explicit $method report', () async {
      final terminal = await localConnection([
        (handshake, ready),
        (
          '{"method":"$method","step":0,"params":{"merchantId":"1"}}\x00',
          '{"method":"$method","step":0,"params":{"responseCode":"0000","receipt":"report"},"error":false}\x00',
        ),
      ]);
      expect(
        await (method == 'Audit'
            ? terminal.audit('1')
            : terminal.settlement('1')),
        'report',
      );
    });
  }
}
