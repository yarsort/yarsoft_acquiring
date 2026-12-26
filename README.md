# YarSoft Acquiring

Dart-бібліотека для банківських терміналів у Windows. [План розробки та перевірки](docs/ROADMAP.md).

Windows payment terminal library for Dart. [Development and verification plan](docs/ROADMAP.md).

## Перевірка без оплати / Read-only diagnostics

З каталогу пакета вкажіть IP-адресу термінала замість HOST. Порт за замовчуванням - 2000.
Replace HOST with the terminal IP address. The port defaults to 2000.

```powershell
dart run example/yarsoft_acquiring_example.dart HOST 2000
```

PrivatBank ECR JSON 1.0.0.7 - PingDevice + GetTerminalInfo.

## Пристрої / Device profiles

```dart
final registry = ProtocolRegistry();
final device = TerminalDevice(
  id: 'desk-01',
  name: 'Термінал біля входу',
  protocol: PrivatBankJson.protocolId,
  connection: TcpConnection('192.0.2.10', port: 2000),
);
final terminal = registry.create(device);
final renamed = device.copyWith(name: 'Каса 1');
final serial = device.copyWith(connection: SerialConnection('COM4'));
```

Зберігайте device.toJson() і відновлюйте через TerminalDevice.fromJson(). Список доступних протоколів дає registry.protocols. Реєструйте новий адаптер через registry.register(id, factory). Для іншого фізичного пристрою створюйте окремий ID. Мерчант задається в запиті для конкретної організації.

Persist the profile as JSON. Keep the same ID when renaming a terminal. Register a factory for each new protocol. PrivatBank ECR JSON and BPOS are registered by default. Enable POSAPI after probing its COM server. The address above is illustrative.

## Платежі / Payments

Використовуйте SqlitePaymentJournal з постійною спільною базою sqlite3 поза зовнішньою транзакцією. Суми в копійках. Для кожної нової спроби потрібен новий attemptId. Ключ частини чека (receiptId, organizationId, partId) має залишатися сталим. Для refund передайте originalAttemptId і окремий ідентифікатор чека повернення.

Не повторюйте оплату при pending чи unknown. Перевірте unresolved після запуску. Звірте результат із банком, переконайтеся, що попередня операція завершена, і лише тоді викликайте reconcile з ідентифікатором підтвердження. Відповідь без RRN не дає виконати автоматичне повернення. Текст звітів може містити конфіденційні дані, не записуйте його в журнал.

Use one persistent SQLite database across all clients. Reserve each attempt before sending. Keep receipt, organization and part IDs stable. Resolve pending or unknown attempts independently before retrying. LastResult cannot identify the original payment. Hardware validation is still pending.

## Керування операцією / Payment control

Для кожної спроби створіть окремий PaymentControl. Підписуйтеся перед викликом purchase або refund. Для кнопки переривання викликайте control.interrupt(). Значення true означає прийняття локального запиту. Остаточний статус повертає сама операція.

```dart
final control = PaymentControl();
final subscription = control.events.listen((event) => showStatus(event.message));
try {
  final result = await terminal.purchase(request, journal, control: control);
  handleResult(result);
} finally {
  await subscription.cancel();
}
```

Use a fresh control per attempt. The stream closes when the operation ends. Bind the cancel button to control.interrupt() once processing starts. Neither a progress code nor interruptTransmitted confirms the outcome. Without a control, no periodic status queries are sent.

## Сліпи та звірка / Receipts and transaction lookup

- Для продажу та повернення використовуйте result.slip?.text. Текст доступний лише в поточній відповіді. Не записуйте його в журнал. Поле result.fiscalData містить наявні реквізити схваленої операції, а не готовий запит до ПРРО. Якщо банк повернув лише код, додаткових реквізитів може не бути.
- Для повторного друку за номером використовуйте TerminalReceipts.getReceipt(invoiceNumber). Окремий виклик getLastReceipt() стосується останнього сліпа термінала. У POSAPI потрібне явне printOnTerminal: true, бо ACTION_COPY_RECEIPT може друкувати на терміналі. Поле POS_PRINT необов’язкове.
- MerchantDirectory.getMerchantList() повертає відповідність ID та назв. Не підміняйте ID позицією у списку. Якщо термінал не повернув назви, показуйте ID.
- SqlitePaymentJournal.lastAttempt(terminalId: id, organizationId: org, merchantId: merchant) повертає локальну спробу, включно з невідправленою. LastOperationReader.checkLastOperation() показує активність термінала. completed не підтверджує схвалення конкретної спроби.
- Для перевірки доступних можливостей використовуйте типи TerminalReceipts, LastOperationReader, TerminalDiagnostics і MerchantDirectory. Основний контракт AcquiringTerminal містить purchase та refund.

## Printec POSAPI 1.31

Для Windows використовується 32-бітний COM-сервер CardPay.PosApi (posapi2.dll) із комплекту Printec, розділ 6.2. Метод await registry.enablePosApi() перевіряє активацію перед реєстрацією. Старий запис реєстру без самої бібліотеки не дає створити COM-об’єкт. Параметри та код операції надходять із властивостей компоненти. Журнал SDK вимкнений.

Перевірка лише активації - dart run example/yarsoft_acquiring_example.dart --posapi-probe
Перевірка підключення через ACTION_TEST - dart run example/yarsoft_acquiring_example.dart --posapi-probe COM9

Приклад налаштування поточного робочого місця, порт можна змінити.

```dart
final registry = ProtocolRegistry();
await registry.enablePosApi();
final device = TerminalDevice(
  id: 'printec-v200t-01',
  name: 'Verifone V200t',
  protocol: PosApi.protocolId,
  connection: SerialConnection('COM9'),
);
final terminal = registry.create(device);
```

Для POSAPI merchantId є ідентифікатором торговця банку. Номер COM-порту та індекс BPOS не можна підставляти замість нього.

PosApi.checkAttempt(attemptId, journal) перевіряє збережений POS_TRANS_ID. Відсутність підтвердження потребує ручної звірки. Метод не змінює статус у журналі.

Use the returned slip only for printing. Never associate an uncorrelated last receipt with a sale. POSAPI requires the registered x86 CardPay.PosApi component. The COM9 argument checks the link, terminal information and merchant directory. Add --last to read the last transaction instead. A missing journal entry on the terminal does not establish a decline.

## Ingenico B-POS1 / ECRCommX 3.2.3

Для 64-бітної каси компоненту ECRCommX.BPOS1Lib запускає окремий 32-бітний процес Windows PowerShell. Запускайте dart run example/yarsoft_acquiring_example.dart --bpos-probe для перевірки без відкриття порту.

Виберіть Bpos.protocolId і SerialConnection. Типова швидкість 115200, параметр baudRate можна змінити. Підключення TCP доступне лише за наявності CommOpenTCP. Версія 1.6.9.3 на цьому ПК не надає цього методу. У BPOS merchantId - індекс від 1 до 255. Автоматичний список не заявлений. Для копії за номером передавайте merchantId разом із invoiceNumber. Текст повертається для друку касою. Друк на POS через цей адаптер недоступний.

Bpos.lastTransaction() повертає останню операцію журналу пристрою без автоматичної прив’язки до чека. Після успішної фінансової відповіді модуль викликає Confirm, потім окремо запитує сліп. Невідомий результат підтвердження потребує звірки.

Use an explicit one-based merchant index. Check the installed component with --bpos-probe. Validate amount units, confirmation, receipts and terminal journal behavior on compatible hardware before deployment.

## Windows Tester

Проєкт Flutter у example/tester. Запуск із цієї папки через flutter run -d windows. Для готового налагоджувального запуску залишайте весь каталог Debug разом із DLL і data. Стиль REUI. Material 3 завжди вимкнений.

1. Виберіть Printec POSAPI, COM та COM9 і натисніть «Перевірити зв’язок». Для одного мерчанта вибір автоматичний.
2. «Остання операція термінала» читає журнал пристрою. Для конкретного платежу з локальної історії використовуйте «Перевірити вибрану за ID». Результат за сумою чи останнім записом автоматично не зараховується.
3. Кнопки оплати й повернення надсилають реальні банківські команди після підтвердження. Для повернення виберіть схвалений продаж з RRN у локальній історії й задайте суму. Під час очікування можна надіслати запит на переривання. Остаточне рішення повертає термінал.
4. При невизначеному результаті новий платіж заблоковано. Стан зберігається в %LOCALAPPDATA%\YarSoft\AcquiringTester\journal.sqlite. Звіряйте з відповіддю банку. Не видаляйте журнал для зняття блокування.
5. На POSAPI повторний сліп може друкуватися на самому терміналі. Відсутність тексту не означає помилку оплати.

Run the Flutter Windows project from example/tester. This is a live device utility. Payments, refunds and POSAPI copy requests require explicit confirmation. The initial V200t check covered connectivity, device information, one merchant and a journal lookup. No financial operation or printing was performed.
