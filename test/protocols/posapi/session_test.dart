import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

class _Session implements PosSession {
  final fields = <String, String>{
    'POS_TRANS_ID': 'sample-id',
    'POS_TRANS_CODE': 'TEST1',
  };
  final actions = <PosAction>[];
  bool closed = false;

  @override
  Future<void> set(String parameter, String value) async {
    fields[parameter] = value;
  }

  @override
  String? get(String parameter) => fields[parameter];

  @override
  Future<void> send(PosAction action) async => actions.add(action);

  @override
  Future<PosReply> receive(Duration timeout) async => PosReply.confirm;

  @override
  Future<void> close() async => closed = true;
}

void main() {
  final device = TerminalDevice(
    id: 'desk-03',
    name: 'Checkout 3',
    protocol: PosApi.protocolId,
    connection: SerialConnection('COM9'),
  );

  test(
    'POSAPI records a sale and references its RRN for a partial refund',
    () async {
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      final journal = SqlitePaymentJournal(db);
      final sessions = <_Session>[];
      final terminal = PosApi(device, (address) async {
        expect(address, 'COM9');
        final session = _Session();
        sessions.add(session);
        return session;
      });
      const sale = PaymentRequest(
        attemptId: 'attempt-101',
        receiptId: 'order-51',
        organizationId: 'shop-1',
        partId: 'card-1',
        terminalId: 'desk-03',
        merchantId: '1',
        amountMinor: 12550,
      );
      final result = await terminal.purchase(
        sale,
        journal,
        control: PaymentControl(),
      );
      expect(result.status, PaymentStatus.approved);
      expect(journal.transactionIdFor(sale.attemptId), 'sample-id');
      expect(sessions.single.actions, [PosAction.payment]);
      expect(sessions.single.fields['POS_CURRENCY'], '980');
      expect(sessions.single.fields['POS_AMOUNT'], '12550');
      const refund = PaymentRequest(
        attemptId: 'attempt-102',
        receiptId: 'return-52',
        originalAttemptId: 'attempt-101',
        organizationId: 'shop-1',
        terminalId: 'desk-03',
        merchantId: '1',
        amountMinor: 2500,
      );
      final returned = await terminal.refund(refund, journal);
      expect(returned.status, PaymentStatus.approved);
      expect(sessions.last.actions, [PosAction.returnPayment]);
      expect(sessions.last.fields['POS_TRANS_CODE'], 'TEST1');
      expect(sessions.last.fields['POS_AMOUNT'], '2500');
      expect(sessions.every((s) => s.closed), isTrue);
      expect(journal.unresolved, isEmpty);
    },
  );

  test('POSAPI copy requires explicit consent before starting a session', () {
    final terminal = PosApi(device, (_) async => fail('Unexpected session'));
    expect(
      () => terminal.getLastReceipt(),
      throwsA(
        isA<TerminalException>().having(
          (e) => e.issue,
          'issue',
          TerminalIssue.unsupported,
        ),
      ),
    );
  });
}
