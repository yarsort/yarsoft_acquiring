# YarSoft Acquiring

Connect a Windows checkout to a bank terminal from Dart or Flutter. Take a card payment, issue a partial or full refund, display progress and recover unresolved attempts from SQLite.

[Українська документація](doc/uk.md) · [Payment guide](doc/payments.md) · [PrivatBank JSON](doc/protocols/json/README.md) · [B-POS1](doc/protocols/bpos/README.md) · [POSAPI](doc/protocols/posapi/README.md)

## Choose an adapter

| Feature | PrivatBank ECR JSON 1.0.0.7 | Ingenico B-POS1 3.2.3 | Printec POSAPI 1.31 |
| --- | --- | --- | --- |
| Profile key | `privatbank.json` | `ingenico.bpos1` | `printec.posapi` |
| Windows dependency | Direct TCP or serial | ECRCommX ActiveX | CardPay.PosApi COM |
| Link | TCP or COM | COM or SDK-dependent TCP | COM or SDK-supported host:port |
| Merchant selection | Numeric directory key | Configured index 1-255 | Host directory key |
| Purchase / refund | Yes | Yes | Yes |
| Receipt copy | Text, optional print | Text only | Explicit terminal print |
| Activity / history | LastResult | Last transaction | Last transaction and lookup by saved ID |
| Audit / settlement | Audit / Verify | Unavailable | Unavailable |

Choose the protocol configured by the acquirer. The device model alone does not identify it. Vendor software is installed separately. The COM adapters launch 32-bit Windows PowerShell under SysWOW64. Confirm compatibility with the acquirer on the target workstation before live use.

## Install

Requires Dart 3.13.5 or a compatible later 3.x SDK. No Flutter runtime is required by the library.

```sh
dart pub add yarsoft_acquiring
```

For the bundled journal, also run `dart pub add "sqlite3:^3.5.2"`. Close the database with `db.close()` after all operations finish. See [database setup](doc/payments.md).

## First connection

Replace the documentation address with the configured terminal address. This example reads the firmware version and merchant IDs without sending a payment.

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

From a source checkout, run `dart run example/yarsoft_acquiring_example.dart HOST 2000`. Use `--bpos-probe` or `--posapi-probe` instead of the address to check COM activation. See the [example](example/yarsoft_acquiring_example.dart) for additional read-only checks.

## Integrate checkout

1. Persist `device.toJson()` and restore with `TerminalDevice.fromJson`. Keep the ID stable across renames. Assign a separate ID to a replacement device.
2. Create the adapter through `ProtocolRegistry`. For POSAPI first await `registry.enablePosApi()`. Check optional capabilities with `is MerchantDirectory`, `is TerminalReceipts`, `is TerminalDiagnostics`, `is LastOperationReader` or `is TerminalReports`.
3. Open a shared durable `SqlitePaymentJournal` and review `unresolved` before retrying any payment. Pass the journal to `purchase` or `refund`. Amounts are positive integers in minor units.
4. Await the final `PaymentResult`. Only `approved` confirms success. Keep `pending` and `unknown` blocked until independently verified. A timeout, interruption request or last slip cannot prove a decline.

[Payment examples, errors and recovery](doc/payments.md) cover the full flow. Import only `package:yarsoft_acquiring/yarsoft_acquiring.dart`. Protocol implementations under `lib/src` are internal.

## Verification

Run `dart analyze lib` and `dart test` from the package root. Automated tests use simulated exchanges and local journal checks. They do not certify a bank, firmware or printer. The separate Flutter Windows tester lives in `example/tester` in the source repository and can initiate real transactions. See [tester instructions](doc/tester.md).

## License

[MIT](LICENSE) © 2026 YarSoft. The license applies to this package. Vendor SDKs are distributed separately.
