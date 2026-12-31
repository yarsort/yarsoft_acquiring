import '../../models/control.dart';
import '../../models/device.dart';
import '../../models/payment.dart';
import '../../models/receipt.dart';
import '../../providers/operation.dart';
import '../../yarsoft_acquiring_base.dart';
import 'bpos_bridge.dart';

/// Ingenico ECRCommX B-POS1, document 3.2.3.
final class Bpos
    implements AcquiringTerminal, TerminalReceipts, LastOperationReader {
  /// Registry key for the ECRCommX B-POS1 adapter.
  static const protocolId = 'ingenico.bpos1';

  /// Profile used to validate the local device ID and select the link.
  final TerminalDevice device;

  /// Serial line speed. Ignored for TCP.
  final int baudRate;

  /// Financial worker time limit, three minutes by default.
  final Duration timeout;
  static final _active = <String>{};

  /// Configures an adapter for COM1 through COM255 or SDK-supported TCP.
  /// Supply a merchant index from 1 through 255 for financial requests.
  Bpos(
    this.device, {
    this.baudRate = 115200,
    this.timeout = const Duration(minutes: 3),
  }) {
    if (device.protocol != protocolId ||
        baudRate <= 0 ||
        timeout <= Duration.zero) {
      throw ArgumentError('Invalid BPOS configuration');
    }
  }

  /// Inspects the installed ActiveX interface without opening any terminal.
  static Future<({int bits, bool tcp, bool receipt})> probe() async {
    final data = await runBposWorker({
      'action': 'probe',
    }, const Duration(seconds: 12));
    return (
      bits: data['bits'] as int,
      tcp: data['tcp'] as bool,
      receipt: data['receipt'] as bool,
    );
  }

  static int _merchant(String? value) {
    final id = int.tryParse(value ?? '');
    if (id == null || id < 1 || id > 255 || id.toString() != value) {
      throw ArgumentError('BPOS requires a merchant index from 1 to 255');
    }
    return id;
  }

  Future<BposMessage> _run(
    BposMessage request, {
    PaymentControl? control,
    void Function()? dispatch,
    void Function(AcquiringStage)? emit,
  }) async {
    final connection = device.connection;
    switch (connection) {
      case SerialConnection(:final port):
        final number = int.parse(port.substring(3));
        if (number > 255) throw ArgumentError('BPOS supports COM1 to COM255');
        request.addAll({'port': number, 'baud': baudRate});
      case TcpConnection(:final host, :final port):
        request.addAll({'host': host, 'port': port});
      default:
        throw UnsupportedError('Unsupported BPOS connection');
    }
    if (!_active.add(connection.endpoint)) {
      throw const TerminalException(TerminalIssue.busy);
    }
    try {
      return await runBposWorker(
        request,
        dispatch == null ? const Duration(seconds: 25) : timeout,
        dispatch: dispatch,
        control: control,
        emit: emit,
      );
    } finally {
      _active.remove(connection.endpoint);
    }
  }

  @override
  Future<PaymentResult> purchase(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  }) {
    if (request.isRefund) throw ArgumentError('Unexpected original payment');
    return _execute(request, journal, control);
  }

  @override
  Future<PaymentResult> refund(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  }) {
    if (!request.isRefund) throw ArgumentError('Original payment required');
    return _execute(request, journal, control);
  }

  Future<PaymentResult> _execute(
    PaymentRequest request,
    PaymentJournal journal,
    PaymentControl? control,
  ) async {
    if (request.terminalId != device.id || request.amountMinor > 0xffffffff) {
      throw ArgumentError('Invalid BPOS request');
    }
    final merchant = _merchant(request.merchantId);
    Future<PaymentResult> execute(void Function(AcquiringStage) emit) =>
        runPayment(
          request: request,
          journal: journal,
          endpoint: device.connection.endpoint,
          action: (rrn, dispatch) async {
            final reply = await _run(
              {
                'action': 'payment',
                'merchant': merchant,
                'amount': request.amountMinor,
                'refund': request.isRefund,
                'rrn': rrn,
              },
              dispatch: dispatch,
              control: control,
              emit: emit,
            );
            return _result(reply);
          },
        );
    return control == null
        ? execute((_) {})
        : monitorPayment(control, request, execute);
  }

  /// A snapshot of the terminal journal. Does not change any local attempt.
  Future<({PaymentResult result, int amountMinor, int type})?>
  lastTransaction() async {
    final reply = await _run({'action': 'last'});
    if (reply['event'] == 'empty') return null;
    final fields = reply['fields'] as Map;
    final amount = int.tryParse(fields['Amount'] ?? '');
    final type = int.tryParse(fields['TxnType'] ?? '');
    if (amount == null || type == null) {
      throw const TerminalException(TerminalIssue.invalidResponse);
    }
    return (result: _result(reply), amountMinor: amount, type: type);
  }

  @override
  Future<TerminalActivity> checkLastOperation() async {
    if (_active.contains(device.connection.endpoint)) {
      return TerminalActivity.busy;
    }
    final last = await lastTransaction();
    if (last == null || last.result.status == PaymentStatus.unknown) {
      return TerminalActivity.unknown;
    }
    return TerminalActivity.completed;
  }

  @override
  Future<BankSlip> getReceipt(
    String invoiceNumber, {
    String? merchantId,
    bool printOnTerminal = false,
  }) {
    final invoice = int.tryParse(invoiceNumber, radix: 10);
    if (invoice == null || invoice <= 0 || invoice > 0xffffffff) {
      throw ArgumentError('Invalid invoice');
    }
    return _slip({
      'invoice': invoice,
      'merchant': _merchant(merchantId),
    }, printOnTerminal);
  }

  @override
  Future<BankSlip> getLastReceipt({bool printOnTerminal = false}) =>
      _slip({}, printOnTerminal);

  Future<BankSlip> _slip(BposMessage params, bool print) async {
    if (print) throw const TerminalException(TerminalIssue.unsupported);
    final reply = await _run({'action': 'slip', ...params});
    final slip = BankSlip.fromText(reply['text']);
    if (slip == null) {
      throw const TerminalException(TerminalIssue.invalidResponse);
    }
    return slip;
  }

  PaymentResult _result(BposMessage reply) {
    final fields = reply['fields'] as Map;
    String? field(String name) {
      final value = fields[name];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final code = field('ResponseCode');
    final status = switch (reply['event']) {
      'confirmed' => PaymentStatus.approved,
      'rejected' => switch (code) {
        '1001' => PaymentStatus.canceled,
        '1002' => PaymentStatus.declined,
        _ =>
          field('TrnStatus') == '2'
              ? PaymentStatus.declined
              : PaymentStatus.unknown,
      },
      'last' => switch (field('TrnStatus')) {
        '1' => PaymentStatus.approved,
        '2' => PaymentStatus.declined,
        '3' => PaymentStatus.reversed,
        '4' => PaymentStatus.canceled,
        _ => PaymentStatus.unknown,
      },
      _ => PaymentStatus.unknown,
    };
    final stamp = field('DateTime');
    final valid = stamp != null && RegExp(r'^\d{12}$').hasMatch(stamp);
    return PaymentResult(
      status,
      responseCode: code,
      rrn: field('rrn'),
      approvalCode: field('AuthCode'),
      invoiceNumber: field('InvoiceNum'),
      slip: BankSlip.fromText(reply['text']),
      card: CardPaymentData(
        bankTerminalId: field('TerminalID'),
        merchant: field('MerchantID'),
        pan: field('last4'),
        issuerName: field('IssuerName'),
        entryMode: field('EntryMode'),
        date: valid ? stamp.substring(0, 6) : null,
        time: valid ? stamp.substring(6) : null,
      ),
    );
  }
}
