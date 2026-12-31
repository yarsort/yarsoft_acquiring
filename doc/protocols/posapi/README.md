# Printec POSAPI 1.31

[English guide](../../payments.md) · [Українською](../../uk.md)

Install the vendor's x86 `CardPay.PosApi` component, `posapi2.dll` and its dependencies. The bridge uses a separate PowerShell process per session. The SDK supplies native constants. A serial address is passed as `COM9` and a network address as `host:port`.

```sh
dart run example/yarsoft_acquiring_example.dart --posapi-probe
dart run example/yarsoft_acquiring_example.dart --posapi-probe COM9
dart run example/yarsoft_acquiring_example.dart --posapi-probe COM9 --last
```

The first command checks activation. The second tests the link, information and host directory. The third reads the last transaction instead. Replace COM9 with the actual port.

```dart
final registry = ProtocolRegistry();
await registry.enablePosApi();
final terminal = registry.create(TerminalDevice(
  id: 'desk-03',
  name: 'Checkout 3',
  protocol: PosApi.protocolId,
  connection: SerialConnection('COM9'),
)) as PosApi;
await terminal.testConnection();
print((await terminal.getMerchantList()).keys);
```

- `ACTION_TEST` waits up to 10 s. The payment timeout defaults to 3 min. The adapter sets `POS_AMOUNT` in minor units, `POS_CURRENCY` to 980, `POS_MERCHANT_ID` to the selected host key and `POS_TRANS_CODE` to the original RRN for a refund.
- A `TransactionJournal` is mandatory. `RESP_IDENTIFIER` associates `POS_TRANS_ID` with the attempt. `checkAttempt(id, journal)` uses that saved ID and the matching device. A confirmation must match ID, amount, currency and merchant. The call does not reconcile the row.
- An interruption waits for `POS_MSG_BREAK` to allow `ACTION_BREAK`. After a 5 s break timeout the adapter closes the session and queries a saved ID if available. With no ID it can return canceled after a verified pre-card wait and successful information query. Other ambiguous cases remain unknown.
- `lastTransaction()` reads the most recent record, including ID, merchant, action and amount. Receipt copies require `printOnTerminal: true`. `ACTION_COPY_RECEIPT` may return only a print acknowledgement when `POS_PRINT` is empty.

## Перевірка та відновлення

Виконайте пробу без параметрів для перевірки COM-компонента, з портом для тесту зв’язку та списку мерчантів або з `--last` для останньої транзакції. У реєстрі спочатку викличте `enablePosApi()`. Тест зв’язку очікує до 10 с, платіж - до 3 хв. Валюта фіксована - гривня, код 980.

Використовуйте `SqlitePaymentJournal` або власний `TransactionJournal`. Після отримання ідентифікатора адаптер зберігає його для перевірки через `checkAttempt`. Цей метод не закриває спробу в журналі. Коли термінал дозволяє переривання, адаптер надсилає `ACTION_BREAK`. Після 5 с без відповіді він перевіряє збережений ID. Не запускайте оплату повторно під час перевірки.

Копію запитуйте лише після згоди на друк. Якщо `printAcknowledged` дорівнює `true`, термінал підтвердив команду без тексту.

| `PosApiIssue` | Check / що перевірити |
| --- | --- |
| `unregistered` | x86 COM registration / реєстрацію компонента |
| `missingModule` | DLL and dependencies / наявність залежностей |
| `component`, `interfaceMismatch` | Activation and SDK version / створення об’єкта й версію SDK |
| `port`, `protocol` | Address, availability and replies / адресу, доступність порту та відповіді |
