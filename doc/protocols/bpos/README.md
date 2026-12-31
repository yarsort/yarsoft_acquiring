# Ingenico ECRCommX B-POS1 3.2.3

[English guide](../../payments.md) · [Українською](../../uk.md)

Install the vendor's x86 `ECRCommX.BPOS1Lib` ActiveX component. Run `dart run example/yarsoft_acquiring_example.dart --bpos-probe`. The probe creates the COM object and reports process bitness, the presence of `CommOpenTCP` and the `Receipt` property. It does not open the terminal. Some versions expose `ReceiptSlip` instead.

```dart
final capabilities = await Bpos.probe();
print(capabilities.bits);
final terminal = Bpos(TerminalDevice(
  id: 'desk-02',
  name: 'Checkout 2',
  protocol: Bpos.protocolId,
  connection: SerialConnection('COM4'),
));
final latest = await terminal.lastTransaction();
print(latest?.result.status);
```

- Use COM1-COM255 at 115200 baud by default. Override `baudRate` on `Bpos` when necessary. Select TCP only with compatible SDK support. The payment timeout defaults to 3 min.
- Use the configured merchant index as a decimal string from `1` to `255` without leading zeros. The SDK adapter does not enumerate merchants. Amounts must fit an unsigned 32-bit integer.
- `Purchase` or `Refund` runs after the worker opens the connection. The worker compares the amount, waits for `Confirm` and requests the current slip separately. A missing confirmation requires verification. A late slip failure does not invalidate a confirmed result.
- `Cancel` requests interruption. `GetTxnNum` and `GetTxnDataByOrder` return a snapshot or null for an empty journal. `getReceipt('42', merchantId: '1')` uses `ReqReceiptByInv`. `getLastReceipt()` uses `ReqCurrReceipt`. Terminal printing is unsupported.

## Порядок роботи

Перевірте реєстрацію 32-бітного компонента командою вище. Проба показує наявність методів SDK без відкриття порту. Для COM1-COM255 типова швидкість становить 115200, для TCP потрібен `CommOpenTCP`. Тайм-аут платежу - 3 хв.

Вкажіть індекс мерчанта від 1 до 255 без початкових нулів. Запиту довідника немає. Адаптер передає суму в копійках, перевіряє її у відповіді й очікує `Confirm`. Якщо підтвердження втрачено, звірте операцію. Сліп надходить окремо. Копія за номером потребує також індексу мерчанта. Отриманий текст друкує каса. `printOnTerminal: true` спричиняє `TerminalIssue.unsupported`.

Останній запис містить суму, тип і результат. Порожній журнал повертає `null`. Скасування через `Cancel` потребує фінальної відповіді.
