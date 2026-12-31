# YarSoft Acquiring

[English](README.md) · [Українська](README.uk.md) · [YarSoft](https://yarsoft.com.ua/) · [Історія змін](CHANGELOG.md) · [MIT](LICENSE)

Підключайте платіжний термінал до каси Windows через TCP або COM-порт. Приймайте оплати, оформлюйте повні й часткові повернення та перевіряйте незавершені операції в SQLite.

## Встановлення

Windows · Dart `>=3.13.5 <4.0.0` · Flutter за бажанням

```sh
dart pub add yarsoft_acquiring
```

Для Flutter-проєктів виконайте `flutter pub add yarsoft_acquiring`. Сама бібліотека працює без Flutter.

## Протоколи та драйвери

Вибирайте протокол, який налаштував банк. Усі три адаптери підтримують оплату та повернення. Для вибору протоколу самої назви моделі недостатньо.

| Можливість | ПриватБанк ECR JSON 1.0.0.7 | Ingenico B-POS1 3.2.3 | Printec POSAPI 1.31 |
|---|---|---|---|
| ID | `privatbank.json` | `ingenico.bpos1` | `printec.posapi` |
| Драйвер | Пряме підключення TCP або COM | ECRCommX ActiveX | CardPay.PosApi COM |
| Мерчант | Числовий ключ зі списку | Індекс 1-255 | Ключ зі списку хостів |
| Сліп | Текст і друк за запитом | Лише текст | Лише друк на терміналі |
| Історія | LastResult | Остання операція | Остання операція або пошук за збереженим ID |
| Аудит / звірка | Audit / Verify | Немає | Немає |

Для B-POS1 і POSAPI окремо встановіть компоненти постачальника. Обидва адаптери використовують 32-бітний Windows PowerShell із `SysWOW64`. Підтримка TCP залежить від SDK. Для POSAPI викличте `await registry.enablePosApi()` перед `registry.create(device)`.

## Отримання даних термінала

Замініть адресу й порт на свої. Приклад читає інформацію про термінал та ідентифікатори мерчантів без списання коштів.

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

## Перед прийманням оплат

1. Зберігайте `device.toJson()` і відновлюйте профіль через `TerminalDevice.fromJson`. При перейменуванні залишайте ID, при заміні обладнання призначайте новий.
2. Для прямого імпорту SQLite виконайте `dart pub add "sqlite3:^3.5.2"`. Усі клієнти одного термінала мають використовувати спільний постійний `SqlitePaymentJournal`. Перед повтором перевірте `journal.unresolved`. Після завершення всіх викликів закрийте базу через `db.close()`.
3. Передавайте журнал у `purchase` або `refund`. Суму вказуйте додатним числом у копійках, наприклад `12550` для 125,50 грн. Кожній спробі призначайте унікальний ID. При повторі зберігайте ID чека та частини оплати.
4. Лише `approved` підтверджує успіх. Для `pending` або `unknown` перевірте результат перед новим списанням. Тайм-аут або запит на переривання не підтверджує відмову.

[Приклади оплати, повернення та відновлення](doc/payments.md) · [Інструкція з інтеграції](doc/uk.md) · [Діагностика](example/yarsoft_acquiring_example.dart)

[JSON](doc/protocols/json/README.md) · [B-POS1](doc/protocols/bpos/README.md) · [POSAPI](doc/protocols/posapi/README.md) · [Windows tester](doc/tester.md)

З каталогу вихідного коду виконайте `dart run example/yarsoft_acquiring_example.dart HOST 2000`. Для перевірки COM замініть обидва аргументи на `--bpos-probe` або `--posapi-probe`. Тестер може списати реальні кошти й веде окремий журнал. Спочатку зупиніть інші клієнти.

## Тестування та підтримка

[GitHub](https://github.com/yarsort/yarsoft_acquiring) · [Issues](https://github.com/yarsort/yarsoft_acquiring/issues) · [Тестер для Windows](https://github.com/yarsort/yarsoft_acquiring/tree/master/example/tester)

Поки репозиторій приватний, ці посилання потребують доступу. Тестер на Flutter не входить до пакета pub.dev. Встановіть Flutter для Windows і виконайте команди з кореня репозиторію.

```sh
dart analyze lib
dart test
cd example/tester
flutter pub get
flutter run -d windows
```

Автоматичні тести імітують обладнання. Перед запуском перевірте роботу на потрібній моделі та версії прошивки. У повідомленні про помилку вкажіть версію пакета, протокол і тип підключення. Вилучіть конфіденційні дані з журналів.

## Ліцензія

[MIT](LICENSE) © 2026 YarSoft. Драйвери та SDK постачальників розповсюджуються окремо на їхніх умовах.
