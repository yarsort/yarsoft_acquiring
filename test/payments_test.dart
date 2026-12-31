import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

import 'connection.dart';

PaymentRequest request(
  String id, {
  String receipt = 'sale',
  String? original,
  int amount = 105,
}) => PaymentRequest(
  attemptId: id,
  receiptId: receipt,
  organizationId: 'shop',
  terminalId: 'desk',
  merchantId: '0',
  amountMinor: amount,
  originalAttemptId: original,
);

const purchase =
    '{"method":"Purchase","step":0,"params":{"amount":"1.05","discount":"","merchantId":"0"}}\x00';
const success =
    '{"method":"Purchase","step":0,"error":false,"params":{"responseCode":"0000","txnType":"1","trnStatus":"1","amount":"1.05","rrn":"123"}}\x00';

void main() {
  late SqlitePaymentJournal journal;
  late Database db;
  setUp(() {
    db = sqlite3.openInMemory();
    journal = SqlitePaymentJournal(db);
  });
  /// sqlite3 2.x and 3.x both expose dispose().
  // ignore: deprecated_member_use
  tearDown(() => db.dispose());

  test('empty or invalid serial port never opens a path', () async {
    await expectLater(
      const PrivatBankJson.serial('COM1/../x').ping(),
      throwsArgumentError,
    );
  });

  test('reserve once, reject simultaneous and completed duplicates', () async {
    final terminal = await localConnection([
      (handshake, ready),
      (purchase, success),
    ]);
    final first = terminal.purchase(request('a'), journal);
    await expectLater(
      terminal.purchase(request('b'), journal),
      throwsA(isA<SqliteException>()),
    );
    expect((await first).status, PaymentStatus.approved);
    expect(journal.lookup('a')?.rrn, '123');
    expect(
      () => journal.reserve(request('b'), 'other'),
      throwsA(isA<SqliteException>()),
    );
    expect(journal.unresolved, isEmpty);
  });

  test('pending survives journal reconstruction, requires review', () {
    journal.reserve(request('a'), 'tcp');
    final restored = SqlitePaymentJournal(db);
    expect(restored.unresolved, ['a']);
    expect(
      () => restored.reserve(request('b', receipt: 'second'), 'tcp'),
      throwsA(isA<SqliteException>()),
    );
    restored.reconcile(
      'a',
      const PaymentResult(PaymentStatus.declined),
      evidenceId: 'review-1',
    );
    restored.reserve(request('b'), 'tcp');
    expect(restored.unresolved, ['b']);
  });

  test('refund uses original RRN and limits cumulative amount', () async {
    journal.reserve(request('a'), 'tcp');
    journal.finish(
      'a',
      const PaymentResult(PaymentStatus.approved, rrn: '123'),
    );
    final terminal = await localConnection([
      (handshake, ready),
      (
        '{"method":"Refund","step":0,"params":{"amount":"0.60","discount":"","merchantId":"0","rrn":"123"}}\x00',
        '{"method":"Refund","step":0,"error":false,"params":{"responseCode":"0000","txnType":"2"}}\x00',
      ),
    ]);
    expect(
      (await terminal.refund(
        request('b', receipt: 'r1', original: 'a', amount: 60),
        journal,
      )).status,
      PaymentStatus.approved,
    );
    expect(
      () => journal.reserve(
        request('c', receipt: 'r2', original: 'a', amount: 46),
        'tcp',
      ),
      throwsStateError,
    );
    expect(
      journal.reserve(
        request('d', receipt: 'r3', original: 'a', amount: 45),
        'tcp',
      ),
      '123',
    );
  });

  test('failed handshake never sends Purchase', () async {
    final terminal = await localConnection([(handshake, '')]);
    expect(
      (await terminal.purchase(request('a'), journal)).status,
      PaymentStatus.notSent,
    );
    expect(journal.unresolved, isEmpty);
  });

  for (final (name, reply, status) in [
    ('lost reply', '', PaymentStatus.unknown),
    ('malformed', '{}\x00', PaymentStatus.unknown),
    (
      'amount mismatch',
      success.replaceFirst('1.05', '1.06'),
      PaymentStatus.unknown,
    ),
    (
      'contradictory',
      success.replaceFirst('"trnStatus":"1"', '"trnStatus":"2"'),
      PaymentStatus.unknown,
    ),
    (
      'refused',
      success
          .replaceFirst('0000', '1000')
          .replaceFirst('"trnStatus":"1"', '"trnStatus":"2"'),
      PaymentStatus.declined,
    ),
    (
      'code only',
      '{"method":"Purchase","step":0,"error":false,"params":{"responseCode":"0000"}}\x00',
      PaymentStatus.approved,
    ),
  ]) {
    test(name, () async {
      final terminal = await localConnection([
        (handshake, ready),
        (purchase, reply),
      ]);
      expect((await terminal.purchase(request('a'), journal)).status, status);
      expect(journal.lookup('a')?.status, status);
      if (status == PaymentStatus.unknown) {
        expect(
          () => journal.reserve(request('b'), 'tcp'),
          throwsA(isA<SqliteException>()),
        );
      }
    });
  }

  test('invalid amount rejected before reserve', () {
    expect(
      () => journal.reserve(request('a', amount: 0), 'tcp'),
      throwsArgumentError,
    );
    expect(journal.unresolved, isEmpty);
  });

  test('wrong configured device is rejected before reservation', () async {
    final terminal = ProtocolRegistry().create(
      TerminalDevice(
        id: 'other',
        name: 'Desk 2',
        protocol: PrivatBankJson.protocolId,
        connection: SerialConnection('COM2'),
      ),
    );
    await expectLater(
      terminal.purchase(request('a'), journal),
      throwsArgumentError,
    );
    expect(journal.lookup('a'), isNull);
  });

  test('timed out payment remains locked after reconnection', () async {
    final local = await localConnection([
      (handshake, ready),
      (purchase, ''),
    ], silent: true);
    final terminal = PrivatBankJson(
      local.host,
      port: local.port,
      paymentTimeout: const Duration(milliseconds: 250),
    );
    expect(
      (await terminal.purchase(request('a'), journal)).status,
      PaymentStatus.unknown,
    );
    final restored = SqlitePaymentJournal(db);
    await expectLater(
      terminal.purchase(request('b'), restored),
      throwsA(isA<SqliteException>()),
    );
    expect(restored.unresolved, ['a']);
  });

  test('interrupt acknowledgement does not override approval', () async {
    final terminal = await localConnection([
      (handshake, ready),
      (purchase, ''),
      (
        '{"method":"ServiceMessage","step":0,"params":{"msgType":"getLastStatMsgCode"}}\x00',
        '{"method":"ServiceMessage","step":0,"params":{"msgType":"getLastStatMsgCode","LastStatMsgCode":"9"},"error":false}\x00',
      ),
      (
        '{"method":"ServiceMessage","step":0,"params":{"msgType":"interrupt"}}\x00',
        '{"method":"ServiceMessage","step":0,"params":{"msgType":" interruptTransmitted"},"error":false}\x00$success',
      ),
    ]);
    final control = PaymentControl();
    final events = control.events.map((event) {
      if (event.stage == AcquiringStage.waitingForCard) {
        expect(control.interrupt(), isTrue);
        expect(control.interrupt(), isFalse);
      }
      return event.stage;
    }).toList();
    final result = await terminal.purchase(
      request('a'),
      journal,
      control: control,
    );
    expect(
      await events,
      containsAllInOrder([
        AcquiringStage.waitingForCard,
        AcquiringStage.interruptRequested,
        AcquiringStage.interruptAcknowledged,
        AcquiringStage.finished,
      ]),
    );
    expect(result.status, PaymentStatus.approved);
    expect(journal.lookup('a')?.status, PaymentStatus.approved);
  });
}
