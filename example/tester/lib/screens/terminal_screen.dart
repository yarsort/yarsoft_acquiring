import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' show Database, SqliteException;
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

import '../theme/app_theme.dart';
import '../widgets/dialogs/confirm.dart';
import '../widgets/dialogs/reconcile.dart';

const protocols = {
  PosApi.protocolId: 'Printec POSAPI',
  PrivatBankJson.protocolId: 'ПриватБанк JSON',
  Bpos.protocolId: 'Ingenico BPOS',
};
const statuses = {
  PaymentStatus.approved: 'Схвалено',
  PaymentStatus.pending: 'В обробці',
  PaymentStatus.unknown: 'Потрібна звірка',
  PaymentStatus.reversed: 'Сторновано',
  PaymentStatus.declined: 'Відмова',
  PaymentStatus.notSent: 'Не надіслано',
  PaymentStatus.canceled: 'Скасовано',
};
String money(int n) => '${n ~/ 100},${(n % 100).toString().padLeft(2, '0')} ₴';

class TerminalScreen extends StatefulWidget {
  final Database db;
  const TerminalScreen({super.key, required this.db});
  @override
  State<TerminalScreen> createState() => _TerminalState();
}

class _TerminalState extends State<TerminalScreen> {
  final registry = ProtocolRegistry();
  late final journal = SqlitePaymentJournal(widget.db);
  final name = TextEditingController(text: 'Verifone V200t'),
      port = TextEditingController(text: 'COM9'),
      host = TextEditingController(),
      tcpPort = TextEditingController(text: '2000'),
      merchant = TextEditingController(),
      amount = TextEditingController(),
      invoice = TextEditingController();
  var protocol = PosApi.protocolId, serial = true, busy = false, online = false;
  var status = 'Готово до перевірки', details = '', slip = '';
  var merchants = <String, String>{};
  final events = <String>[];
  PaymentControl? control;
  PaymentAttempt? selected;
  static const deviceId = 'tester-01';
  String get endpoint =>
      serial ? port.text.toUpperCase() : '${host.text}:${tcpPort.text}';
  bool get locked => journal.unresolved.isNotEmpty;
  bool get refundable =>
      selected?.result.status == PaymentStatus.approved &&
      !selected!.request.isRefund &&
      (selected!.result.rrn?.isNotEmpty ?? false) &&
      selected!.request.merchantId == merchant.text.trim() &&
      selected!.request.organizationId == profileKey;
  String get profileKey => '$protocol/$endpoint';

  @override
  void initState() {
    super.initState();
    final rows = widget.db.select('SELECT profile FROM settings WHERE id=1');
    if (rows.isNotEmpty) {
      final saved = TerminalDevice.fromJson(jsonDecode(rows.first['profile']));
      name.text = saved.name;
      protocol = saved.protocol;
      serial = saved.connection is SerialConnection;
      if (serial) {
        port.text = (saved.connection as SerialConnection).port;
      } else {
        final tcp = saved.connection as TcpConnection;
        host.text = tcp.host;
        tcpPort.text = tcp.port.toString();
      }
    }
    selected = journal.lastAttempt(
      terminalId: deviceId,
      organizationId: profileKey,
    );
    invoice.text = selected?.result.invoiceNumber ?? '';
  }

  @override
  void dispose() {
    for (final c in [name, port, host, tcpPort, merchant, amount, invoice]) {
      c.dispose();
    }
    super.dispose();
  }

  void notify(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      status = message;
      if (error) online = false;
      events.insert(0, '${TimeOfDay.now().format(context)}   $message');
      if (events.length > 30) events.removeLast();
    });
  }

  void invalidate() {
    setState(() {
      online = false;
      merchants = {};
      merchant.clear();
      slip = '';
      details = '';
      selected = null;
      invoice.clear();
      status = 'Перевірте підключення';
    });
  }

  Future<void> run(
    String label,
    Future<void> Function(AcquiringTerminal) action,
  ) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = label;
    });
    try {
      final profile = TerminalDevice(
        id: deviceId,
        name: name.text.trim(),
        protocol: protocol,
        connection: serial
            ? SerialConnection(port.text)
            : TcpConnection(host.text, port: int.parse(tcpPort.text)),
      );
      if (protocol == PosApi.protocolId) await registry.enablePosApi();
      final terminal = registry.create(profile);
      widget.db.execute(
        'INSERT OR REPLACE INTO settings(id,profile) VALUES (1,?)',
        [jsonEncode(profile)],
      );
      await action(terminal);
    } catch (e) {
      notify(switch (e) {
        PosApiException() => e.toString(),
        TimeoutException() => 'Час очікування вичерпано. Перевірте журнал.',
        SqliteException() => 'Перевірте журнал. Можлива повторна операція.',
        ArgumentError() ||
        FormatException() => 'Перевірте параметри та введені значення.',
        TerminalException(issue: TerminalIssue.unsupported) =>
          'Команда недоступна на цьому терміналі.',
        TerminalException(issue: TerminalIssue.busy) => 'Термінал зайнятий.',
        StateError() =>
          'Перевірте початкову оплату, залишок до повернення та ID операції.',
        _ => 'Команду не виконано. Перевірте підключення та журнал.',
      }, error: true);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          control = null;
        });
      }
    }
  }

  Future<void> connect(AcquiringTerminal terminal) async {
    online = false;
    if (terminal is Bpos) {
      final caps = await Bpos.probe();
      if (!serial && !caps.tcp) {
        throw const TerminalException(TerminalIssue.unsupported);
      }
      details = 'ECRCommX · ${caps.bits} біт · індекс мерчанта від 1';
      notify('Компоненту знайдено. Порт не перевірено');
      return;
    }
    final diagnostics = terminal as TerminalDiagnostics;
    await diagnostics.ping();
    online = true;
    details = await diagnostics.getTerminalInfo();
    notify('Термінал відповідає');
    if (terminal is MerchantDirectory) await loadMerchants(terminal);
  }

  Future<void> loadMerchants(AcquiringTerminal terminal) async {
    merchants = await (terminal as MerchantDirectory).getMerchantList();
    merchant.text = merchants.length == 1 ? merchants.keys.single : '';
    notify('Знайдено мерчантів - ${merchants.length}');
  }

  void showResult(PaymentResult result) {
    invoice.text = result.invoiceNumber ?? '';
    slip = result.slip?.text ?? '';
    details = [
      statuses[result.status]!,
      if (result.rrn != null) 'RRN ${result.rrn}',
      if (result.invoiceNumber != null) 'Сліп №${result.invoiceNumber}',
      if (result.card?.maskedPan != null) result.card!.maskedPan!,
    ].join(' · ');
    notify(statuses[result.status]!);
  }

  Future<void> payment(bool refund) async {
    if (busy || locked) return;
    final text = amount.text.trim().replaceAll(',', '.');
    final parts = text.split('.');
    final sum = int.tryParse(
      parts.first + (parts.length == 2 ? parts.last.padRight(2, '0') : '00'),
    );
    if (!RegExp(r'^\d{1,8}([.]\d{1,2})?$').hasMatch(text) ||
        sum == null ||
        sum <= 0 ||
        merchant.text.trim().isEmpty) {
      notify('Вкажіть мерчанта й додатну суму у гривнях.');
      return;
    }
    final original = refund ? selected : null;
    if (refund && !refundable) return;
    final title = refund ? 'Повернути кошти' : 'Провести оплату';
    final ok = await confirmAction(
      context,
      title,
      '${money(sum)}\n${name.text} · $endpoint\nМерчант ${merchant.text}${refund ? '\nRRN ${original!.result.rrn}' : ''}\n\nЦе реальна банківська операція.',
      title,
    );
    if (!ok || !mounted) return;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final request = PaymentRequest(
      attemptId: id,
      receiptId: id,
      organizationId: profileKey,
      merchantId: merchant.text.trim(),
      terminalId: deviceId,
      amountMinor: sum,
      originalAttemptId: original?.request.attemptId,
    );
    await run(title, (terminal) async {
      slip = '';
      details = '';
      final current = PaymentControl();
      control = current;
      final listener = current.events.listen((event) {
        if (event.stage != AcquiringStage.finished) notify(event.message);
      });
      try {
        final result = refund
            ? await terminal.refund(request, journal, control: current)
            : await terminal.purchase(request, journal, control: current);
        selected = (request: request, result: result);
        amount.clear();
        showResult(result);
      } finally {
        await listener.cancel();
      }
    });
  }

  Future<void> last(AcquiringTerminal terminal) async {
    selected = null;
    slip = '';
    invoice.clear();
    if (terminal is PosApi) {
      final item = await terminal.lastTransaction();
      if (item != null) {
        showResult(item.result);
        details = '${item.action} ${money(item.amountMinor)} · $details';
      } else {
        details = 'Журнал термінала порожній';
      }
    } else if (terminal is Bpos) {
      final item = await terminal.lastTransaction();
      if (item != null) {
        showResult(item.result);
        details = '${money(item.amountMinor)} · $details';
      } else {
        details = 'Журнал термінала порожній';
      }
    } else {
      final activity = await (terminal as LastOperationReader)
          .checkLastOperation();
      details = switch (activity) {
        TerminalActivity.completed =>
          'Завершено. Результат платежу потребує звірки.',
        TerminalActivity.busy => 'Термінал зайнятий',
        TerminalActivity.inProgress => 'Виконується',
        _ => 'Стан невідомий',
      };
    }
    notify('Остання операція термінала');
  }

  Future<void> copySlip(bool latest) async {
    final prints = protocol == PosApi.protocolId;
    if (!latest && invoice.text.trim().isEmpty) {
      notify('Вкажіть номер сліпа');
      return;
    }
    if (prints &&
        !await confirmAction(
          context,
          'Друк копії',
          latest
              ? 'Надрукувати останній сліп термінала?'
              : 'Надрукувати сліп №${invoice.text}?',
          'Друкувати',
        )) {
      return;
    }
    if (!mounted) return;
    await run('Запит копії', (terminal) async {
      final receipts = terminal as TerminalReceipts;
      final result = latest
          ? await receipts.getLastReceipt(printOnTerminal: prints)
          : await receipts.getReceipt(
              invoice.text.trim(),
              merchantId: merchant.text,
              printOnTerminal: prints,
            );
      slip = result.text;
      notify(prints ? 'Команду друку прийнято' : 'Сліп отримано');
    });
  }

  Future<void> verify(AcquiringTerminal terminal) async {
    final attempt = selected;
    if (attempt == null || terminal is! PosApi) return;
    final id = attempt.request.attemptId;
    final result = await terminal.checkAttempt(id, journal);
    showResult(result);
    if (!mounted ||
        result.status != PaymentStatus.approved ||
        !journal.unresolved.contains(id)) {
      return;
    }
    if (await confirmAction(
      context,
      'Звірка з терміналом',
      '${money(attempt.request.amountMinor)} · ${attempt.request.merchantId}\nID ${journal.transactionIdFor(id)}\nRRN ${result.rrn ?? "відсутній"}\n\nПідтвердити збіг із записом у журналі? Кошти повторно не списуються.',
      'Підтвердити збіг',
    )) {
      journal.reconcile(
        id,
        result,
        evidenceId: 'posapi/${journal.transactionIdFor(id)}',
      );
      selected = (request: attempt.request, result: result);
      notify('Операцію звірено');
    }
  }

  Widget field(
    String label,
    TextEditingController controller, {
    bool config = false,
    String? hint,
  }) {
    return TextField(
      controller: controller,
      enabled: !busy,
      onChanged: (_) {
        if (config) {
          invalidate();
        } else {
          setState(() {});
        }
      },
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  Widget select(
    String label,
    String current,
    Map<String, String> values,
    ValueChanged<String> change,
  ) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: values.containsKey(current) ? current : null,
          hint: const Text('Оберіть'),
          isDense: true,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 19,
            color: subtle,
          ),
          style: const TextStyle(
            color: ink,
            fontFamily: 'Segoe UI',
            fontSize: 14,
          ),
          borderRadius: corners,
          dropdownColor: Colors.white,
          menuMaxHeight: 310,
          items: [
            for (final item in values.entries)
              DropdownMenuItem(
                value: item.key,
                child: Text(item.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: busy
              ? null
              : (v) {
                  if (v != null) change(v);
                },
        ),
      ),
    );
  }

  Widget panel(IconData icon, String title, List<Widget> children) => Container(
    decoration: panelStyle,
    padding: const EdgeInsets.all(18),
    margin: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: blue, size: 19),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
        for (final child in children) ...[const SizedBox(height: 15), child],
      ],
    ),
  );

  Widget pair(Widget left, Widget right) => Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: 10),
      Expanded(child: right),
    ],
  );

  Widget settings() => panel(
    Icons.settings_input_component_outlined,
    'Підключення',
    [
      field('Назва пристрою', name),
      select('Протокол', protocol, protocols, (v) {
        protocol = v;
        invalidate();
      }),
      pair(
        select(
          'Інтерфейс',
          serial ? 'com' : 'tcp',
          const {'com': 'COM', 'tcp': 'TCP/IP'},
          (v) {
            serial = v == 'com';
            invalidate();
          },
        ),
        serial
            ? field('Порт', port, config: true)
            : field('Порт', tcpPort, config: true),
      ),
      if (!serial) field('IP-адреса', host, config: true),
      OutlinedButton.icon(
        onPressed: busy ? null : () => run('Перевіряємо підключення…', connect),
        icon: const Icon(Icons.cable, size: 18),
        label: const Text('Перевірити зв’язок'),
      ),
      Row(
        children: [
          Expanded(
            child: merchants.isEmpty
                ? field(
                    protocol == Bpos.protocolId
                        ? 'Індекс мерчанта'
                        : 'ID мерчанта',
                    merchant,
                  )
                : select('Мерчант', merchant.text, {
                    for (final entry in merchants.entries)
                      entry.key: '${entry.key} · ${entry.value}',
                  }, (v) => setState(() => merchant.text = v)),
          ),
          if (protocol != Bpos.protocolId) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Отримати мерчантів',
              child: OutlinedButton(
                onPressed: busy
                    ? null
                    : () => run('Отримуємо мерчантів…', loadMerchants),
                child: const Icon(Icons.sync, size: 18),
              ),
            ),
          ],
        ],
      ),
      const Text(
        'Налаштування зберігаються під час підключення.',
        style: TextStyle(color: subtle, fontSize: 12),
      ),
    ],
  );

  Future<void> manualReview() async {
    if (busy || !locked) return;
    final id = journal.unresolved.first;
    final request = journal.requestFor(id)!;
    final verified = await reconcileDialog(
      context,
      '${request.isRefund ? "Повернення" : "Продаж"} · ${money(request.amountMinor)}\n${request.organizationId} · ${request.merchantId}\nСпроба $id',
    );
    if (verified == null || !mounted) return;
    try {
      journal.reconcile(id, verified.result, evidenceId: verified.evidence);
      selected = request.organizationId == profileKey
          ? (request: request, result: verified.result)
          : null;
      notify('Звірку збережено. Банківських команд не надсилали.');
    } catch (_) {
      notify('Не вдалося зберегти звірку. Перевірте журнал.', error: true);
    }
  }

  Widget actions() => panel(Icons.credit_card_outlined, 'Операція', [
    field('Сума, грн', amount, hint: '0,00'),
    if (locked && !busy)
      OutlinedButton(
        onPressed: manualReview,
        child: const Text('Звірити з підтвердженням банку'),
      ),
    if (locked && !busy)
      const Text(
        'Є незавершена операція. Звірте її перед наступним платежем.',
        style: TextStyle(color: danger),
      ),
    pair(
      ElevatedButton(
        onPressed: busy || locked ? null : () => payment(false),
        child: const Text('Оплатити'),
      ),
      OutlinedButton(
        onPressed: busy || locked || !refundable ? null : () => payment(true),
        child: const Text('Повернути'),
      ),
    ),
    if (!refundable)
      const Text(
        'Для повернення виберіть схвалений продаж із RRN в історії та його мерчанта.',
        style: TextStyle(color: subtle, fontSize: 12),
      ),
    if (control != null)
      OutlinedButton(
        onPressed: control!.interruptRequested
            ? null
            : () {
                if (control!.interrupt()) notify('Очікуємо переривання');
              },
        child: const Text(
          'Перервати операцію',
          style: TextStyle(color: danger),
        ),
      ),
    OutlinedButton(
      onPressed: busy ? null : () => run('Читаємо журнал…', last),
      child: const Text('Остання операція термінала'),
    ),
    if (protocol == PosApi.protocolId && selected != null)
      OutlinedButton(
        onPressed:
            busy ||
                journal.transactionIdFor(selected!.request.attemptId) == null
            ? null
            : () => run('Звіряємо ID…', verify),
        child: const Text('Перевірити вибрану за ID'),
      ),
    if (details.isNotEmpty)
      SelectableText(
        details,
        style: const TextStyle(color: subtle, height: 1.5),
      ),
  ]);

  Widget receipt() => panel(Icons.receipt_long_outlined, 'Банківський сліп', [
    field('Номер квитанції', invoice),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton(
          onPressed: busy ? null : () => copySlip(false),
          child: const Text('За номером'),
        ),
        OutlinedButton(
          onPressed: busy ? null : () => copySlip(true),
          child: const Text('Останній'),
        ),
      ],
    ),
    Container(
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(minHeight: 110),
      child: SelectableText(
        slip.isEmpty ? 'Текст з’явиться, якщо термінал передасть сліп.' : slip,
        style: TextStyle(
          color: slip.isEmpty ? subtle : ink,
          fontFamily: slip.isEmpty ? 'Segoe UI' : 'Consolas',
          height: 1.4,
        ),
      ),
    ),
  ]);

  Widget history() {
    final rows = widget.db.select(
      "SELECT id,created FROM acquiring_attempts WHERE organization=? ORDER BY rowid DESC LIMIT 50",
      [profileKey],
    );
    return panel(Icons.history, 'Історія спроб', [
      if (rows.isEmpty)
        const Text(
          'Ще немає операцій для цього підключення.',
          style: TextStyle(color: subtle),
        ),
      for (final row in rows)
        Builder(
          builder: (context) {
            final id = row['id'] as String;
            final request = journal.requestFor(id)!;
            final result = journal.lookup(id)!;
            final date = DateTime.parse('${row['created']}Z')
                .toLocal()
                .toString()
                .substring(0, 19);
            return Material(
              color: selected?.request.attemptId == id
                  ? const Color(0xffeaf6ff)
                  : paper,
              borderRadius: corners,
              child: InkWell(
                borderRadius: corners,
                onTap: busy
                    ? null
                    : () {
                        selected = (request: request, result: result);
                        if (merchants.isEmpty ||
                            merchants.containsKey(request.merchantId)) {
                          merchant.text = request.merchantId;
                        }
                        showResult(result);
                      },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${request.isRefund ? "Повернення" : "Продаж"} · ${money(request.amountMinor)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${statuses[result.status]} · $date',
                        style: const TextStyle(color: subtle, fontSize: 12),
                      ),
                      Text(
                        'Мерчант ${request.merchantId}',
                        style: const TextStyle(color: subtle, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final log = panel(Icons.format_list_bulleted_rounded, 'Події', [
      if (events.isEmpty)
        const Text('Подій ще немає', style: TextStyle(color: subtle)),
      for (final message in events.take(8))
        Text(message, style: const TextStyle(color: subtle, fontSize: 13)),
    ]);
    return Scaffold(
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 17),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: blue,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.point_of_sale_outlined,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 13),
                const Expanded(
                  child: Text(
                    'YarSoft Acquiring Tester',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 7,
                    horizontal: 12,
                  ),
                  decoration: BoxDecoration(
                    color: online ? const Color(0xffe2f6ee) : paper,
                    borderRadius: corners,
                  ),
                  child: Text(
                    online ? 'На зв’язку' : 'Не перевірено',
                    style: TextStyle(
                      color: online ? const Color(0xff137652) : subtle,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: line),
          if (busy) const LinearProgressIndicator(minHeight: 2, color: blue),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 1090;
                final narrow = box.maxWidth < 740;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(14),
                        decoration: panelStyle,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              size: 18,
                              color: blue,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                status,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (narrow) ...[
                        settings(),
                        actions(),
                        receipt(),
                        history(),
                        log,
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(children: [settings(), log]),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(children: [actions(), history()]),
                            ),
                            if (wide) ...[
                              const SizedBox(width: 16),
                              Expanded(child: receipt()),
                            ],
                          ],
                        ),
                      if (!wide && !narrow) receipt(),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
