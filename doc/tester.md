# Windows tester / Тестер Windows

Use a source checkout with Flutter for Windows. The tester is separate from the published Dart library. It opens live devices and has its own journal. Stop any checkout using the same terminal before starting.

```sh
cd example/tester
flutter pub get
flutter run -d windows
```

1. Select a protocol and endpoint. Verify the component where applicable. Select a merchant or supply the B-POS1 index.
2. Check the connection and available information before any financial action. Use an acquirer-approved test environment. Payments, refunds and print requests can affect a real terminal.
3. Review unresolved attempts before leaving. The tester stores its profile and journal in `%LOCALAPPDATA%/YarSoft/AcquiringTester/journal.sqlite`. An exclusive `tester.lock` prevents a second instance.

## Робота з тестером

Запускайте з вихідного коду. Зупиніть касу, що працює з цим терміналом. Тестер має власну базу й не бачить блокувань іншої бази. Виберіть протокол, підключення та мерчанта. Спочатку перевірте зв’язок. Оплати, повернення й друк виконуються на підключеному пристрої.

Профіль і спроби зберігаються у файлі вище. Якщо програма заблокована під час запуску, перевірте, чи закрито інший екземпляр і чи є доступ до журналу. Не видаляйте базу для зняття блокування. Звірте невизначені результати за даними банку.
