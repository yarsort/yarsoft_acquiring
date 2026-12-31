/// Read-only Windows diagnostics. Pass HOST and optional PORT, --bpos-probe, or
/// --posapi-probe optionally followed by a COM port and --last.
library;

import 'dart:io';

import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

/// Probes the component or device without submitting financial commands.
Future<void> main(List<String> args) async {
  if (args.length == 1 && args.single == '--bpos-probe') {
    try {
      final info = await Bpos.probe();
      stdout.writeln(
        'ECRCommX: ${info.bits} bit, TCP: ${info.tcp}, Receipt: ${info.receipt}',
      );
    } on Exception catch (e) {
      stderr.writeln('Помилка перевірки ECRCommX - $e');
      exitCode = 1;
    }
    return;
  }
  if (args.isNotEmpty && args.first == '--posapi-probe') {
    try {
      final registry = ProtocolRegistry();
      await registry.enablePosApi();
      stdout.writeln('CardPay.PosApi OK');
      if (args.length == 2 || args.length == 3 && args.last == '--last') {
        final device = TerminalDevice(
          id: 'diagnostics',
          name: 'Printec',
          protocol: PosApi.protocolId,
          connection: SerialConnection(args[1]),
        );
        final terminal = registry.create(device) as PosApi;
        if (args.length == 3) {
          final last = await terminal.lastTransaction();
          stdout.writeln(
            last == null ? 'Empty terminal journal' : 'Transaction retrieved',
          );
          return;
        }
        await terminal.testConnection();
        stdout.writeln('POSAPI ACTION_TEST OK');
        final info = await terminal.getTerminalInfo();
        final merchants = await terminal.getMerchantList();
        stdout.writeln(
          'POSAPI INFO: ${info.isNotEmpty}, merchants: ${merchants.length}',
        );
      }
    } on Exception catch (e) {
      stderr.writeln('POSAPI - $e');
      exitCode = 1;
    }
    return;
  }
  final port = args.length == 2 ? int.tryParse(args.last) : 2000;
  if (args.isEmpty ||
      args.length > 2 ||
      port == null ||
      port < 1 ||
      port > 65535) {
    stderr.writeln('Вкажіть адресу термінала та за потреби порт.');
    exitCode = 64;
    return;
  }
  try {
    final version = await PrivatBankJson(
      args.first,
      port: port,
    ).getTerminalInfo();
    stdout.writeln('Термінал готовий. Версія ПЗ - $version');
  } on Exception catch (e) {
    stderr.writeln('Помилка перевірки - $e');
    exitCode = 1;
  }
}
