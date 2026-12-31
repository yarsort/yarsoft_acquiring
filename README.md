# YarSoft Acquiring

[English](README.md) · [Українська](README.uk.md) · [YarSoft](https://yarsoft.com.ua/) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

Connect a Windows checkout to a payment terminal over TCP or a serial port. Take payments, issue full or partial refunds and review unresolved attempts in SQLite.

## Installation

Windows · Dart `>=3.13.5 <4.0.0` · Flutter optional

```sh
dart pub add yarsoft_acquiring
```

For Flutter projects use `flutter pub add yarsoft_acquiring`. The library runs without Flutter.

## Protocols and drivers

Select the protocol configured by the bank. All three adapters support purchases and refunds. The terminal model alone does not identify the protocol.

| Feature | PrivatBank ECR JSON 1.0.0.7 | Ingenico B-POS1 3.2.3 | Printec POSAPI 1.31 |
|---|---|---|---|
| ID | `privatbank.json` | `ingenico.bpos1` | `printec.posapi` |
| Driver | Direct TCP or serial | ECRCommX ActiveX | CardPay.PosApi COM |
| Merchant | Numeric directory key | Index 1-255 | Host directory key |
| Slip | Text, optional printing | Text only | Terminal printing only |
| History | LastResult | Last transaction | Last transaction or saved ID |
| Audit / settlement | Audit / Verify | Unavailable | Unavailable |

Install the vendor components separately for B-POS1 and POSAPI. Both use 32-bit Windows PowerShell under `SysWOW64`. TCP support depends on the installed SDK. For POSAPI, call `await registry.enablePosApi()` before `registry.create(device)`.

## Read terminal details

Replace the example address and port. This request reads terminal information and merchant IDs without charging a card.

```dart
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

Future<void> main() async {
  final device = TerminalDevice(
    id: 'desk-01',
    name: 'Checkout 1',
    protocol: PrivatBankJson.protocolId,
    connection: TcpConnection('192.0.2.10', port: 2000),
  );
  final terminal = ProtocolRegistry().create(device) as PrivatBankJson;
  print(await terminal.getTerminalInfo());
  print((await terminal.getMerchantList()).keys);
}
```

## Before taking payments

1. Persist `device.toJson()` and restore with `TerminalDevice.fromJson`. Keep the ID across renames and assign a new ID when replacing hardware.
2. Run `dart pub add "sqlite3:^3.5.2"` to import SQLite directly. Share one durable `SqlitePaymentJournal` across clients of the same terminal. Check `journal.unresolved` before retrying. Close the database with `db.close()` after all calls finish.
3. Pass the journal to `purchase` or `refund`. Use positive minor units, for example `12550` for UAH 125.50. Give every attempt a unique ID. Keep the receipt and payment part IDs stable on retries.
4. Only `approved` confirms success. For `pending` or `unknown`, verify the outcome before another charge. A timeout or an interruption request does not establish a decline.

[Purchase, refund and recovery examples](doc/payments.md) · [Integration guide in Ukrainian](doc/uk.md) · [Diagnostics](example/yarsoft_acquiring_example.dart)

[JSON](doc/protocols/json/README.md) · [B-POS1](doc/protocols/bpos/README.md) · [POSAPI](doc/protocols/posapi/README.md) · [Windows tester](doc/tester.md)

Run `dart run example/yarsoft_acquiring_example.dart HOST 2000` from the source directory. For COM activation checks, replace both arguments with `--bpos-probe` or `--posapi-probe`. The tester can charge real cards and uses its own journal. Stop other clients first.

## Testing and support

[GitHub](https://github.com/yarsort/yarsoft_acquiring) · [Issues](https://github.com/yarsort/yarsoft_acquiring/issues) · [Windows tester](https://github.com/yarsort/yarsoft_acquiring/tree/master/example/tester)

These links require repository access while the repository is private. The Flutter tester is excluded from the pub.dev package. From the repository root, run the following commands with Flutter for Windows installed.

```sh
dart analyze lib
dart test
cd example/tester
flutter pub get
flutter run -d windows
```

Automated tests use simulated devices. Verify the actual model and firmware before deployment. When reporting an issue, include the package version, protocol and connection type. Remove sensitive data from logs.

## License

[MIT](LICENSE) © 2026 YarSoft. Vendor drivers and SDKs are supplied separately under their own terms.
