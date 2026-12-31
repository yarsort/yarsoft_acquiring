import 'dart:async';

import '../../models/control.dart';
import '../../models/device.dart';
import '../../models/payment.dart';
import '../../models/receipt.dart';
import '../../providers/operation.dart';
import '../../yarsoft_acquiring_base.dart';

/// Symbolic names from Printec POSAPI 1.31. The binding resolves native constants.
enum PosAction {
  /// Start a purchase.
  payment,

  /// Refund a referenced purchase.
  returnPayment,

  /// Query a saved transaction ID.
  status,

  /// Request a break when permitted.
  interrupt,

  /// Test connectivity.
  test,

  /// Read device information.
  info,

  /// Count configured hosts.
  hostCount,

  /// Read one host record.
  hostInfo,

  /// Count terminal transactions.
  txnCount,

  /// Read one transaction record.
  txnInfo,

  /// Request a receipt copy that may print.
  copy,
}

/// Normalized SDK reply types used by the session receive loop.
enum PosReply {
  /// No reply during this receive interval.
  timeout,

  /// A display message or break permission changed.
  message,

  /// A transaction identifier is available.
  identifier,

  /// The SDK is still waiting for a result.
  keepAlive,

  /// The SDK reports success. Validate transaction fields.
  confirm,

  /// The financial action was refused.
  decline,

  /// The SDK reports interruption.
  interrupted,

  /// Message authentication failed.
  wrongMac,

  /// The SDK response is unrecognized.
  unexpected,
}

/// An SDK binding must disable raw logging and perform blocking calls off the UI thread.
abstract interface class PosSession {
  /// Stages a native parameter for the next command.
  Future<void> set(String parameter, String value);

  /// Dispatches an SDK action with the staged parameters.
  Future<void> send(PosAction action);

  /// Waits for one reply and makes its fields available through [get].
  Future<PosReply> receive(Duration timeout);

  /// Returns a field from the latest reply, or null if absent.
  String? get(String parameter);

  /// Releases the session and its native resources.
  Future<void> close();
}

/// Opens a session for a COM port name or host:port address.
typedef OpenPosSession = Future<PosSession> Function(String address);

/// Only raised after sending ACTION_BREAK and polling for its final reply.
final class _BreakTimeout implements Exception {
  final bool beforeCard;
  const _BreakTimeout(this.beforeCard);
}

/// Opt-in adapter. Register only when a compatible SDK binding is installed.
final class PosApi
    implements
        AcquiringTerminal,
        TerminalDiagnostics,
        MerchantDirectory,
        LastOperationReader,
        TerminalReceipts {
  /// Registry key enabled after a successful POSAPI probe.
  static const protocolId = 'printec.posapi';

  /// Profile used for connection and transaction correlation.
  final TerminalDevice device;

  /// SDK session factory invoked for each new connection.
  final OpenPosSession open;

  /// Maximum normal payment wait, three minutes by default.
  final Duration timeout;
  static final _active = <String>{};

  /// Creates a UAH adapter. Payments require a [TransactionJournal].
  PosApi(this.device, this.open, {this.timeout = const Duration(minutes: 3)}) {
    if (device.protocol != protocolId || timeout <= Duration.zero) {
      throw ArgumentError('Invalid POSAPI configuration');
    }
  }

  Future<T> _session<T>(Future<T> Function(PosSession) action) async {
    final address = switch (device.connection) {
      SerialConnection(:final port) => port,
      TcpConnection(:final host, :final port) => '$host:$port',
      _ => throw UnsupportedError('Unsupported POSAPI connection'),
    };
    if (!_active.add(address)) {
      throw const TerminalException(TerminalIssue.busy);
    }
    try {
      final session = await open(address);
      try {
        return await action(session);
      } finally {
        await session.close();
      }
    } finally {
      _active.remove(address);
    }
  }

  @override
  Future<void> ping() => testConnection();

  Future<T> _query<T>(
    PosAction action,
    T Function(PosSession) read, {
    Map<String, String> fields = const {},
  }) => _session((session) async {
    for (final entry in fields.entries) {
      await session.set(entry.key, entry.value);
    }
    await session.send(action);
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 20)) {
      switch (await session.receive(const Duration(milliseconds: 500))) {
        case PosReply.timeout:
        case PosReply.message:
        case PosReply.keepAlive:
          continue;
        case PosReply.confirm:
          return read(session);
        default:
          throw const TerminalException(TerminalIssue.rejected);
      }
    }
    throw TimeoutException(action.name);
  });

  String _field(PosSession s, String key) {
    final value = s.get(key)?.trim();
    if (value == null || value.isEmpty) {
      throw const TerminalException(TerminalIssue.invalidResponse);
    }
    return value;
  }

  @override
  Future<String> getTerminalInfo() => _query(PosAction.info, (s) {
    final version = _field(s, 'POS_SOFT_VER');
    final serial = _field(s, 'POS_SERIAL_NUMBER');
    return 'ПЗ $version · S/N $serial';
  });

  Future<int> _count(PosAction action) => _query(action, (s) {
    final n = int.tryParse(_field(s, 'POS_DATA'));
    if (n == null || n < 0) {
      throw const TerminalException(TerminalIssue.invalidResponse);
    }
    return n;
  });

  @override
  Future<Map<String, String>> getMerchantList() async {
    final n = await _count(PosAction.hostCount);
    if (n > 255) throw const TerminalException(TerminalIssue.invalidResponse);
    final merchants = <String, String>{};
    for (var i = 1; i <= n; i++) {
      await _query(PosAction.hostInfo, (s) {
        final id = _field(s, 'POS_MERCHANT_ID');
        final label = [
          s.get('POS_HOST_NAME'),
          s.get('POS_TERMINAL_ID'),
        ].whereType<String>().join(' · ');
        merchants[id] = merchants.containsKey(id)
            ? '${merchants[id]} / $label'
            : label;
      }, fields: {'POS_HOST_RECORD': i.toString()});
    }
    return merchants;
  }

  /// Read-only journal snapshot. Never use this to resolve an unrelated attempt.
  Future<
    ({
      String id,
      String merchantId,
      String action,
      int amountMinor,
      PaymentResult result,
    })?
  >
  lastTransaction() async {
    final count = await _count(PosAction.txnCount);
    if (count == 0) return null;
    return _query(PosAction.txnInfo, (s) {
      final amount = int.tryParse(_field(s, 'POS_AMOUNT'));
      if (amount == null || s.get('POS_CURRENCY') != '980') {
        throw const TerminalException(TerminalIssue.invalidResponse);
      }
      return (
        id: _field(s, 'POS_TRANS_ID'),
        merchantId: _field(s, 'POS_MERCHANT_ID'),
        action: s.get('POS_TRANS_ACTION_NAME') ?? '',
        amountMinor: amount,
        result: _approved(s),
      );
    }, fields: {'POS_TRANS_RECORD': count.toString()});
  }

  @override
  Future<TerminalActivity> checkLastOperation() async =>
      await lastTransaction() == null
      ? TerminalActivity.unknown
      : TerminalActivity.completed;

  /// ACTION_COPY_RECEIPT can print on the terminal. Never invoke silently.
  @override
  Future<BankSlip> getReceipt(
    String invoiceNumber, {
    String? merchantId,
    bool printOnTerminal = false,
  }) {
    if (!RegExp(r'^[0-9]+$').hasMatch(invoiceNumber) ||
        !invoiceNumber.contains(RegExp('[1-9]'))) {
      throw ArgumentError('Invalid invoice number');
    }
    return _copy(printOnTerminal, {'POS_TRANS_RECEIPT': invoiceNumber});
  }

  @override
  Future<BankSlip> getLastReceipt({bool printOnTerminal = false}) =>
      _copy(printOnTerminal, {});

  Future<BankSlip> _copy(bool print, Map<String, String> fields) {
    if (!print) throw const TerminalException(TerminalIssue.unsupported);
    return _query(
      PosAction.copy,
      (s) => BankSlip.fromText(s.get('POS_PRINT')) ?? BankSlip.printed(),
      fields: fields,
    );
  }

  /// Read-only link test. No merchant, amount or card data are sent.
  Future<void> testConnection() => _session((session) async {
    await session.send(PosAction.test);
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 10)) {
      final response = await session.receive(const Duration(milliseconds: 500));
      switch (response) {
        case PosReply.confirm:
          return;
        case PosReply.message:
        case PosReply.keepAlive:
        case PosReply.timeout:
          continue;
        default:
          throw const TerminalException(TerminalIssue.rejected);
      }
    }
    throw TimeoutException('POSAPI ACTION_TEST');
  });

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
    if (journal is! TransactionJournal || device.id != request.terminalId) {
      throw ArgumentError(
        'POSAPI requires a transaction journal and matching terminal',
      );
    }
    Future<PaymentResult> execute(
      void Function(AcquiringStage) emit,
    ) => runPayment(
      request: request,
      journal: journal,
      endpoint: device.connection.endpoint,
      action: (rrn, dispatch) async {
        try {
          return await _session((session) async {
            await session.set('POS_AMOUNT', request.amountMinor.toString());
            await session.set('POS_CURRENCY', '980');
            await session.set('POS_MERCHANT_ID', request.merchantId);
            if (request.isRefund) await session.set('POS_TRANS_CODE', rrn!);
            dispatch();
            await session.send(
              request.isRefund ? PosAction.returnPayment : PosAction.payment,
            );
            emit(AcquiringStage.processing);
            return _receive(session, request, journal, emit, control: control);
          });
        } on _BreakTimeout catch (e) {
          // Close the financial session before any read-only query.
          emit(AcquiringStage.checkingInterrupt);
          final id = journal.transactionIdFor(request.attemptId);
          if (id != null) {
            return _checkAttempt(request.attemptId, journal, _breakWait);
          }
          // POSAPI 1.31 §3 requires delivery of RESP_IDENTIFIER before
          // processing. Only release a pre-card attempt after reconnecting.
          if (e.beforeCard) {
            await getTerminalInfo();
            return const PaymentResult(PaymentStatus.canceled);
          }
          return const PaymentResult(PaymentStatus.unknown);
        }
      },
    );
    return control == null
        ? execute((_) {})
        : monitorPayment(control, request, execute);
  }

  /// Query the stored transaction, never the terminal's unrelated latest payment.
  /// The caller reviews the evidence before resolving an uncertain attempt.
  Future<PaymentResult> checkAttempt(
    String attemptId,
    TransactionJournal journal,
  ) => _checkAttempt(attemptId, journal, const Duration(seconds: 12));

  static const _breakWait = Duration(seconds: 5);

  Future<PaymentResult> _checkAttempt(
    String attemptId,
    TransactionJournal journal,
    Duration limit,
  ) async {
    final request = journal.requestFor(attemptId);
    final id = journal.transactionIdFor(attemptId);
    if (request == null || request.terminalId != device.id || id == null) {
      throw StateError('No matching terminal transaction');
    }
    return _session((session) async {
      await session.set('POS_TRANS_ID', id);
      await session.send(PosAction.status);
      return _receive(
        session,
        request,
        journal,
        (_) {},
        expectedId: id,
        limit: limit,
      );
    });
  }

  Future<PaymentResult> _receive(
    PosSession session,
    PaymentRequest request,
    TransactionJournal journal,
    void Function(AcquiringStage) emit, {
    PaymentControl? control,
    String? expectedId,
    Duration? limit,
  }) async {
    const unknown = PaymentResult(PaymentStatus.unknown);
    final timer = Stopwatch()..start();
    Duration? breakDeadline;
    var waitingForCard = false;
    var beforeCard = true;
    var canInterrupt = false;
    while (true) {
      if (breakDeadline == null &&
          control?.interruptRequested == true &&
          canInterrupt) {
        await session.send(PosAction.interrupt);
        breakDeadline = timer.elapsed + _breakWait;
        emit(AcquiringStage.interruptRequested);
      }
      final left = (breakDeadline ?? limit ?? timeout) - timer.elapsed;
      if (left.inMilliseconds < 1) {
        if (breakDeadline != null) {
          throw _BreakTimeout(beforeCard && waitingForCard);
        }
        return unknown;
      }
      const tick = Duration(milliseconds: 250);
      final reply = await session.receive(left < tick ? left : tick);
      switch (reply) {
        case PosReply.timeout:
        case PosReply.keepAlive:
          continue;
        case PosReply.identifier:
        case PosReply.message:
          canInterrupt = session.get('POS_MSG_BREAK')?.trim() == '1';
          if (reply == PosReply.identifier ||
              (session.get('POS_TRANS_ID') ?? '').isNotEmpty) {
            beforeCard = false;
          }
          if (reply == PosReply.identifier) {
            emit(AcquiringStage.cardRead);
          }
          if (reply == PosReply.message) {
            final body = (session.get('POS_MSG_BODY') ?? '').toLowerCase();
            if (RegExp('pin|пін|пин').hasMatch(body)) {
              beforeCard = false;
              emit(AcquiringStage.enterPin);
            } else if (body.contains('авториз')) {
              beforeCard = false;
              emit(AcquiringStage.authorizing);
            } else if (RegExp(
              'прикла|піднес|прилож|встав|present card|insert card|tap card',
            ).hasMatch(body)) {
              waitingForCard = true;
              emit(AcquiringStage.waitingForCard);
            } else if (RegExp('друк|печат|print').hasMatch(body)) {
              beforeCard = false;
              emit(AcquiringStage.printing);
            } else {
              emit(AcquiringStage.processing);
            }
          }
          if (reply == PosReply.identifier && expectedId == null) {
            final id = session.get('POS_TRANS_ID');
            if (id == null || id.isEmpty) return unknown;
            journal.recordTransactionId(request.attemptId, id);
          }
        case PosReply.interrupted:
          return expectedId == null
              ? const PaymentResult(PaymentStatus.canceled)
              : unknown;
        case PosReply.decline:
          if (expectedId != null) return unknown;
          return PaymentResult(
            PaymentStatus.declined,
            responseCode: session.get('POS_STATUS'),
            slip: BankSlip.fromText(session.get('POS_PRINT')),
          );
        case PosReply.confirm:
          final id = session.get('POS_TRANS_ID');
          if (id == null ||
              id.isEmpty ||
              (expectedId != null && id != expectedId)) {
            return unknown;
          }
          if (expectedId == null) {
            journal.recordTransactionId(request.attemptId, id);
          }
          if (int.tryParse(session.get('POS_AMOUNT') ?? '') !=
                  request.amountMinor ||
              session.get('POS_CURRENCY') != '980' ||
              session.get('POS_MERCHANT_ID') != request.merchantId) {
            return unknown;
          }
          return _approved(session);
        case PosReply.wrongMac:
          return unknown;
        case PosReply.unexpected:
          if (expectedId == null && breakDeadline == null) {
            await session.send(PosAction.interrupt);
          }
          return unknown;
      }
    }
  }

  PaymentResult _approved(PosSession session) {
    final stamp = session.get('POS_DATE_TIME');
    final valid = stamp != null && RegExp(r'^\d{14}$').hasMatch(stamp);
    return PaymentResult(
      PaymentStatus.approved,
      rrn: session.get('POS_TRANS_CODE'),
      approvalCode: session.get('POS_TRANS_APPROVAL'),
      invoiceNumber: session.get('POS_TRANS_RECEIPT'),
      slip: BankSlip.fromText(session.get('POS_PRINT')),
      card: CardPaymentData(
        merchant: session.get('POS_MERCHANT_ID'),
        bankTerminalId: session.get('POS_TERMINAL_ID'),
        pan: session.get('POS_CARD_PAN'),
        acquirerName: session.get('POS_BANK_ACQUIRER'),
        paymentSystem: session.get('POS_CARD_PAYMENT_SYS'),
        date: valid ? stamp.substring(0, 8) : null,
        time: valid ? stamp.substring(8) : null,
      ),
    );
  }
}
