# PrivatBank ECR JSON 1.0.0.7

[English guide](../../payments.md) · [Українською](../../uk.md)

```dart
final tcp = PrivatBankJson('192.0.2.10', port: 2000);
// For serial instead, use PrivatBankJson.serial('COM4').
print(await tcp.getTerminalInfo());
print((await tcp.getMerchantList()).keys);
```

Use one connection. The registry constructor binds the profile ID to payment requests. Direct constructors allow custom service and payment timeouts (defaults 5 s and 2 min). Serial uses 115200 baud, 8N1. Run `dart run example/yarsoft_acquiring_example.dart HOST 2000` from the source root.

| API | Wire operation | Interpretation / пояснення |
| --- | --- | --- |
| `ping` | `PingDevice` | Session handshake / перевірка зв’язку |
| `getTerminalInfo` | `GetTerminalInfo` | Firmware version / версія ПЗ |
| `getMerchantList` | `getMerchantList`, `getMaskList` | Numeric IDs, fallback labels / цифрові ID і резервні назви |
| `purchase`, `refund` | `Purchase`, `Refund` | Decimal amount, original RRN for returns / сума з двома знаками, RRN продажу |
| `checkLastOperation` | `getLastResult` | 0 completed, 2 active / 0 завершено, 2 виконується |
| `getReceipt`, `getLastReceipt` | `PrintReceiptNum` | Invoice or 0 for latest / номер або 0 для останнього сліпа |
| `audit`, `settlement` | `Audit`, `Verify` | Report and settlement / звіт і звірка підсумків |

UTF-8 JSON frames end with NUL. Ping also starts with NUL. The decoder buffers split frames up to 65536 bytes. The adapter checks the reply method and step, then validates response code, amount and transaction type when provided. Code `0000` with status `1` or missing/empty status means approval. Other combinations can produce an uncertain outcome.

With a control, `getLastStatMsgCode` and `interrupt` share the payment connection. `interruptTransmitted` acknowledges a request only. Use `printOnTerminal: true` to request device printing. Settlement can change the batch state. Never repeat it automatically after a timeout.

## Підключення та перевірка

Виберіть TCP (типовий порт 2000) або COM (115200, 8N1). Звичайний тайм-аут становить 5 с, фінансовий - 2 хв. Кожен сеанс починається з перевірки зв’язку. Для мерчанта використовуйте цифровий ключ. Коли назви порожні, адаптер запитує маски.

Для копії передайте ненульовий цифровий номер. Параметр `printOnTerminal: true` додатково запитує друк. Під час оплати `PaymentControl` дозволяє відстежувати стан і запитувати переривання. Після `interruptTransmitted` дочекайтеся фінального результату. Команду `Verify` запускайте свідомо для конкретного мерчанта. Не повторюйте її автоматично після втрати відповіді.
