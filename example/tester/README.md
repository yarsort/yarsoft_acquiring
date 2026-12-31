# Windows Tester

Проєкт Flutter у example/tester. Запуск із цієї папки через flutter run -d windows. Для готового налагоджувального запуску залишайте весь каталог Debug разом із DLL і data. Стиль REUI. Material 3 завжди вимкнений.

1. Виберіть Printec POSAPI, COM та COM9 і натисніть «Перевірити зв’язок». Для одного мерчанта вибір автоматичний.
2. «Остання операція термінала» читає журнал пристрою. Для конкретного платежу з локальної історії використовуйте «Перевірити вибрану за ID». Результат за сумою чи останнім записом автоматично не зараховується.
3. Кнопки оплати й повернення надсилають реальні банківські команди після підтвердження. Для повернення виберіть схвалений продаж з RRN у локальній історії й задайте суму. Під час очікування можна надіслати запит на переривання. Остаточне рішення повертає термінал.
4. При невизначеному результаті новий платіж заблоковано. Стан зберігається в %LOCALAPPDATA%\YarSoft\AcquiringTester\journal.sqlite. Звіряйте з відповіддю банку. Не видаляйте журнал для зняття блокування.
5. На POSAPI повторний сліп може друкуватися на самому терміналі. Відсутність тексту не означає помилку оплати.

Run the Flutter Windows project from example/tester. This is a live device utility. Payments, refunds and POSAPI copy requests require explicit confirmation. The initial V200t check covered connectivity, device information, one merchant and a journal lookup. No financial operation or printing was performed.
