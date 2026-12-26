import 'dart:async';

import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';
import 'package:test/test.dart';

import 'connection.dart';

void main() {
  test('handshake only', () async {
    final terminal = await localConnection([(handshake, ready)]);
    await terminal.ping();
  });
  test('version after handshake, split UTF-8, no second prefix', () async {
    final terminal = await localConnection([
      (handshake, ready),
      (
        '{"method":"GetTerminalInfo","step":0}\x00',
        '{"method":"GetTerminalInfo","step":0,"error":false,"params":{"version":"ПЗ 1"}}\x00',
      ),
    ]);
    expect(await terminal.getTerminalInfo(), 'ПЗ 1');
  });
  for (final (response, issue) in [
    ('', TerminalIssue.disconnected),
    ('{', TerminalIssue.invalidResponse),
    ('bad\x00', TerminalIssue.invalidResponse),
    (ready.replaceFirst('PingDevice', 'Other'), TerminalIssue.invalidResponse),
    (ready.replaceFirst('0000', '0001'), TerminalIssue.rejected),
    (ready.replaceFirst('false', 'true'), TerminalIssue.rejected),
    (
      '{"method":"ServiceMessage","step":0,"params":{"msgType":"deviceBusy"}}\x00',
      TerminalIssue.busy,
    ),
    (
      '{"method":"ServiceMessage","step":0,"params":{"msgType":" methodNotImplemented"}}\x00',
      TerminalIssue.unsupported,
    ),
  ]) {
    test('reject $issue ($response)', () async {
      final terminal = await localConnection([(handshake, response)]);
      await expectLater(
        terminal.ping(),
        throwsA(
          isA<TerminalException>().having((e) => e.issue, 'issue', issue),
        ),
      );
    });
  }
  test('silent peer times out and socket closes', () async {
    final terminal = await localConnection([(handshake, '')], silent: true);
    await expectLater(terminal.ping(), throwsA(isA<TimeoutException>()));
  });
}
