# Payment lifecycle

[Overview](../README.md) · [Українською](uk.md)

## Open one journal

Use the journal setup and purchase snippets inside an async function. The refund is a separate function for a confirmed return. Import `package:sqlite3/sqlite3.dart` and `package:yarsoft_acquiring/yarsoft_acquiring.dart`. Pass an application-owned writable database path and a configured `TerminalDevice device`. Run `dart pub add "sqlite3:^3.5.2"` to add the database dependency.

```dart
final db = sqlite3.open(path);
db.execute('PRAGMA busy_timeout=3000; PRAGMA synchronous=FULL;');
final journal = SqlitePaymentJournal(db);
final registry = ProtocolRegistry();
if (device.protocol == PosApi.protocolId) await registry.enablePosApi();
final terminal = registry.create(device);
if (journal.unresolved.isNotEmpty) {
  throw StateError('Review unresolved payments before continuing');
}
```

The constructor creates `acquiring_attempts`, `acquiring_transaction_ids` and partial unique indexes. It adds `card_data` to older attempts tables. The application owns the connection. Keep it open through every awaited call and call `db.close()` in a surrounding `finally` block. Avoid nesting payment calls inside a database transaction. All clients coordinating a terminal must share the same durable journal. Separate databases cannot prevent each other's duplicate charges.

## Submit a purchase

The next call can charge a real card. Replace all sample identifiers with stable application data and a valid merchant selected for this device.

```dart
final sale = PaymentRequest(
  attemptId: 'attempt-101',
  receiptId: 'order-51',
  organizationId: 'shop-1',
  partId: 'card-1',
  terminalId: device.id,
  merchantId: '1',
  amountMinor: 12550,
);
final control = PaymentControl();
final subscription = control.events.listen((event) => print(event.message));
late final PaymentResult result;
try {
  result = await terminal.purchase(sale, journal, control: control);
} finally {
  await subscription.cancel();
}
print(result.status);
```

12550 means 125.50 in a two-decimal currency. POSAPI explicitly sends UAH 980. IDs must be nonempty, trimmed and free of NUL. Use a globally unique attempt ID on each submission. Retain the receipt, organization and part for retries of the same tender. Give a second split payment its own part. The default part is `1`.

Subscribe before starting. Stages are advisory and messages are in Ukrainian. Use `event.stage` to localize. A fresh `PaymentControl` is required per attempt. A call to `control.interrupt()` returns true once during active processing when the request is queued. Keep waiting for the original future even after an acknowledgement. The stream closes at the end.

## Interpret the result

| Status | What the checkout should do |
| --- | --- |
| `pending` | Reservation exists. Check whether its session is still running. |
| `approved` | Record success once. Persist the link between receipt and attempt. |
| `declined` | Show the refusal. A new attempt can be initiated explicitly. |
| `canceled` | The operation ended as canceled. Do not treat an interrupt request as this result. |
| `reversed` | Record the reversal separately from a refund. |
| `notSent` | The adapter failed before its dispatch marker. Correct the cause before a new attempt. |
| `unknown` | Freeze this payment and check independent evidence. Never auto-retry. |

Validation and reservation errors propagate before the action. After reservation, `runPayment` maps thrown action errors to `notSent` before dispatch or `unknown` after dispatch. Journal write failures can propagate even after a terminal response. Inspect the durable row before taking further action.

The unique receipt key includes direction (sale or refund). `pending`, `unknown` and `approved` protect the part. Only the first two also block both terminal ID and endpoint. `lookup(id)` returns a stored result or null. `lastAttempt` filters by terminal and optionally organization and merchant, including attempts that never reached the device.

## Return 25.00 of the approved sale

```dart
Future<void> returnPartOfSale(PaymentResult result, PaymentRequest sale,
    AcquiringTerminal terminal, PaymentJournal journal) async {
  if (result.status != PaymentStatus.approved) {
    throw StateError('An approved sale is required');
  }
  final refund = PaymentRequest(
    attemptId: 'attempt-102',
    receiptId: 'return-52',
    originalAttemptId: sale.attemptId,
    organizationId: sale.organizationId,
    terminalId: sale.terminalId,
    merchantId: sale.merchantId,
    amountMinor: 2500,
  );
  final returned = await terminal.refund(refund, journal);
  print(returned.status);
}
// Bind returnPartOfSale to an explicit refund confirmation.
```

Use the same organization, merchant and terminal. Each separate return has its own receipt identity. Approved, pending and uncertain refunds all consume the available balance. A missing local purchase RRN may be supplied as `originalRrn` after verification. A conflicting RRN is rejected.

For an original sale outside this journal supply all three values together. Use `originalAttemptId: 'receipt:<stable-external-id>'`, `originalRrn` (1-13 ASCII letters or digits) and `externalPurchaseMinor` (original card portion, not total basket). Verify that amount in the host and reuse the identical reference and amount across partial refunds. The journal checks for conflicting local purchases, previous returns and endpoint changes. It cannot authenticate the external receipt.

## Recover after interruption

1. Read `journal.unresolved` in insertion order. Retrieve `requestFor(id)` and `lookup(id)`. The request snapshot omits the manual RRN and external amount. Do not resubmit it.
2. Ensure the original session has stopped. Compare device, merchant, amount, direction and transaction references against independent bank evidence. POSAPI can query `checkAttempt(id, journal)` when `transactionIdFor(id)` exists. A last transaction or `TerminalActivity.completed` alone is insufficient.
3. Only after verification call `journal.reconcile(id, verifiedResult, evidenceId: reference)`. Use a nonempty reference to the evidence. Allowed outcomes are approved, declined, reversed and canceled. Include the verified RRN for an approved sale. Already resolved rows reject further updates. If evidence is inconclusive keep the row blocked.

## Printing and data handling

`result.fiscalData` returns available RRN, approval code, invoice and card metadata only for approved payments. Map it to the fiscal provider's format. `CardPaymentData` retains at most the final four PAN digits. `BankSlip` is transient and omitted from SQLite. Print `result.slip?.text` if present. A print acknowledgement may contain no text. A missing slip does not justify another charge.

Do not log slips, report text, raw messages, PINs or card data. Restrict access to the database and backups. Prefer a copy by invoice number to the terminal's latest receipt. Confirm before printing or settling.

## Troubleshooting

| Failure | Check |
| --- | --- |
| `ArgumentError` / `FormatException` | Profile fields, request IDs, amount, direction and merchant format |
| `UnsupportedError` | Registry membership, POSAPI activation or custom connection decoder |
| `TerminalIssue.busy` | Another session on the endpoint. Wait for it to exit. |
| `unsupported` / `rejected` | Adapter capabilities and the command accepted by the device |
| `invalidResponse` / `disconnected` / timeout | Firmware, framing and link. Check the journal before retrying. |
| `StateError` / SQLite constraint | Existing reservation, refund balance, transaction ID or evidence conflict |

For custom adapters register a unique ID with `registry.register(id, factory)`. Implement `AcquiringTerminal` and only supported optional interfaces. Use `runPayment` with the configured endpoint. Call its dispatch callback immediately before the first financial write. Provide a `TransactionJournal` when the adapter needs durable correlation IDs.
