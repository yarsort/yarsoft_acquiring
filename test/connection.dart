import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

const handshake = '\x00{"method":"PingDevice","step":0}\x00';
const ready =
    '{"method":"PingDevice","step":0,"error":false,"params":{"code":"00","responseCode":"0000"}}\x00';

Future<PrivatBankJson> localConnection(
  List<(String, String)> steps, {
  bool silent = false,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(server.close);
  server.listen(
    expectAsync1((Socket client) async {
      final received = StreamIterator<int>(
        client.expand<int>((chunk) => chunk),
      );
      try {
        for (final (request, response) in steps) {
          for (final byte in utf8.encode(request)) {
            expect(await received.moveNext(), isTrue);
            expect(received.current, byte);
          }
          final data = utf8.encode(response);
          final split = data.indexOf(0xd0);
          if (split >= 0) {
            client.add(data.sublist(0, split + 1));
            await client.flush();
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          client.add(data.sublist(split + 1));
          await client.flush();
        }
        if (silent) expect(await received.moveNext(), isFalse);
      } finally {
        await received.cancel();
        client.destroy();
      }
    }),
  );
  return PrivatBankJson(
    server.address.address,
    port: server.port,
    timeout: Duration(milliseconds: silent ? 400 : 3000),
  );
}
