import 'dart:async';
import 'dart:convert';

import '../../models/control.dart';
import '../../models/device.dart';
import '../../models/payment.dart';
import '../../models/receipt.dart';
import '../../providers/operation.dart';
import '../../transports/channel.dart';
import '../../yarsoft_acquiring_base.dart';

import '../shared/bpos_stage.dart';

part 'privatbank_progress.dart';

/// PrivatBank ECR JSON 1.0.0.7.
final class PrivatBankJson
    implements
        AcquiringTerminal,
        TerminalReports,
        TerminalDiagnostics,
        LastOperationReader,
        TerminalReceipts,
        MerchantDirectory {
  /// Registry key stored in a terminal profile.
  static const protocolId = 'privatbank.json';
  final String? _deviceId;
  final TerminalConnection? _configured;

  /// Binds financial requests to the profile ID and configured TCP or COM link.
  PrivatBankJson.fromDevice(TerminalDevice device)
    : _deviceId = device.id,
      _configured = device.connection,
      host = device.connection is TcpConnection
          ? (device.connection as TcpConnection).host
          : '',
      port = device.connection is TcpConnection
          ? (device.connection as TcpConnection).port
          : 0,
      _com = null,
      timeout = const Duration(seconds: 5),
      paymentTimeout = const Duration(minutes: 2) {
    if (device.protocol != protocolId ||
        (_configured is! TcpConnection && _configured is! SerialConnection)) {
      throw UnsupportedError('Unsupported PrivatBank configuration');
    }
  }

  /// Network host, empty for serial connections.
  final String host;

  /// Network port, zero for serial connections.
  final int port;
  final String? _com;

  /// Connection and routine command timeout, five seconds by default.
  final Duration timeout;

  /// Long command timeout, two minutes by default.
  final Duration paymentTimeout;

  /// Creates a TCP adapter with default port 2000.
  const PrivatBankJson(
    this.host, {
    this.port = 2000,
    this.timeout = const Duration(seconds: 5),
    this.paymentTimeout = const Duration(minutes: 2),
  }) : _deviceId = null,
       _configured = null,
       _com = null;

  /// Creates a Windows serial adapter for a COM port name.
  const PrivatBankJson.serial(
    String name, {
    this.timeout = const Duration(seconds: 5),
    this.paymentTimeout = const Duration(minutes: 2),
  }) : _deviceId = null,
       _configured = null,
       _com = name,
       host = '',
       port = 0;

  TerminalConnection get _connection =>
      _configured ??
      (_com == null ? TcpConnection(host, port: port) : SerialConnection(_com));
  @override
  Future<void> ping() => _session((_) async {});

  @override
  Future<String> getTerminalInfo() => _session((send) async {
    final params = await _command(send, 'GetTerminalInfo');
    final version = params['version'];
    if (version is! String || version.trim().isEmpty) throw _invalid;
    return version;
  });

  @override
  Future<Map<String, String>> getMerchantList() => _session((send) async {
    Future<Map<String, String>> directory(String type) async {
      final data = await _command(send, 'ServiceMessage', {'msgType': type});
      return {
        for (final entry in data.entries)
          if (RegExp(r'^\d+$').hasMatch(entry.key) && entry.value is String)
            entry.key: (entry.value as String).trim(),
      };
    }

    final ids = await directory('getMerchantList');
    if (ids.values.any((name) => name.isNotEmpty)) return ids;

    /// Section 6.4 shows blank labels on some terminals. Match IDs only.
    try {
      final labels = await directory('getMaskList');
      if (ids.isEmpty) return labels;
      return {for (final id in ids.keys) id: labels[id] ?? ''};
    } on Exception {
      if (ids.isEmpty) rethrow;
      return ids;
    }
  });

  @override
  Future<TerminalActivity> checkLastOperation() async {
    try {
      return await _session((send) async {
        final data = await _command(send, 'ServiceMessage', {
          'msgType': 'getLastResult',
        });
        return switch (data['LastResult']) {
          '0' => TerminalActivity.completed,
          '2' => TerminalActivity.inProgress,
          _ => TerminalActivity.unknown,
        };
      });
    } on TerminalException catch (error) {
      if (error.issue == TerminalIssue.busy) return TerminalActivity.busy;
      rethrow;
    }
  }

  /// Returns true for active and false for completed. Throws [TerminalException]
  /// when the terminal is busy or the activity cannot be determined.
  Future<bool> isLastOperationInProgress() async =>
      switch (await checkLastOperation()) {
        TerminalActivity.inProgress => true,
        TerminalActivity.completed => false,
        TerminalActivity.busy => throw const TerminalException(
          TerminalIssue.busy,
        ),
        TerminalActivity.unknown => throw _invalid,
      };

  @override
  Future<BankSlip> getReceipt(
    String invoiceNumber, {
    String? merchantId,
    bool printOnTerminal = false,
  }) {
    if (!RegExp(r'^[0-9]+$').hasMatch(invoiceNumber) ||
        !invoiceNumber.contains(RegExp('[1-9]'))) {
      throw ArgumentError('Explicit nonzero invoice number required');
    }
    return _slip(invoiceNumber, printOnTerminal);
  }

  /// Only for an explicitly requested latest slip, never for automatic matching.
  @override
  Future<BankSlip> getLastReceipt({bool printOnTerminal = false}) =>
      _slip('0', printOnTerminal);

  Future<BankSlip> _slip(String invoice, bool print) => _session((send) async {
    final data = await _command(send, 'PrintReceiptNum', {
      'invoiceNumber': invoice,
      'prnFlag': print ? '1' : '0',
    });
    final slip = BankSlip.fromText(data['receipt']);
    if (data['responseCode'] != '0000' || slip == null) throw _invalid;
    return slip;
  });

  @override
  Future<String> audit(String merchantId) => _report('Audit', merchantId);

  /// Explicit Z reconciliation. Do not retry on timeout.
  @override
  Future<String> settlement(String merchantId) => _report('Verify', merchantId);

  Future<String> _report(String method, String merchantId) async {
    if (!RegExp(r'^\d+$').hasMatch(merchantId)) {
      throw ArgumentError('Invalid merchant');
    }
    return _session((send) async {
      final data = await _command(send, method, {'merchantId': merchantId});
      final receipt = data['receipt'];
      if (data['responseCode'] != '0000' ||
          receipt is! String ||
          receipt.isEmpty) {
        throw _invalid;
      }
      return receipt;
    });
  }

  @override
  Future<PaymentResult> purchase(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  }) {
    if (request.isRefund) throw ArgumentError('Unexpected original payment');
    return _execute(request, journal, control: control);
  }

  @override
  Future<PaymentResult> refund(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  }) {
    if (!request.isRefund) throw ArgumentError('Original payment required');
    return _execute(request, journal, control: control);
  }

  Future<PaymentResult> _execute(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  }) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(request.merchantId)) {
      throw ArgumentError('Invalid PrivatBank merchant ID');
    }
    if (_deviceId != null && _deviceId != request.terminalId) {
      throw ArgumentError('Payment terminal ID mismatch');
    }
    Future<PaymentResult> execute(void Function(AcquiringStage) emit) =>
        runPayment(
          request: request,
          journal: journal,
          endpoint: _connection.endpoint,
          action: (rrn, markDispatched) =>
              withDuplexChannel(_connection, timeout, _decode, (channel) async {
                await _handshake(channel.exchange);
                final method = request.isRefund ? 'Refund' : 'Purchase';
                final params = {
                  'amount': request.amount,
                  'discount': '',
                  'merchantId': request.merchantId,
                  if (request.isRefund) 'rrn': rrn!,
                };
                markDispatched();
                final data = control == null
                    ? await _command(channel.exchange, method, params)
                    : await _watch(
                        channel,
                        method,
                        params,
                        control,
                        emit,
                        paymentTimeout,
                      );
                return _outcome(request, data);
              }),
        );
    return control == null
        ? execute((_) {})
        : monitorPayment(control, request, execute);
  }

  Future<Map<String, dynamic>> _command(
    Exchange send,
    String method, [
    Map<String, String>? params,
  ]) async {
    final packet = _packet(method, params);
    final long = {
      'Purchase',
      'Refund',
      'Audit',
      'Verify',
      'PrintReceiptNum',
    }.contains(method);
    final data = _parse(
      await send(packet, long ? paymentTimeout : timeout),
      method,
    );
    if (method == 'ServiceMessage' &&
        data['msgType']?.toString().trim() != params?['msgType']) {
      throw _invalid;
    }
    return data;
  }

  Future<void> _handshake(Exchange exchange) async {
    final reply = await _command(exchange, 'PingDevice');
    if (reply['responseCode'] != '0000' || reply['code'] != '00') {
      throw const TerminalException(TerminalIssue.rejected);
    }
  }

  Future<T> _session<T>(Future<T> Function(Exchange) ready) async {
    return withChannel(_connection, timeout, _decode, (exchange) async {
      await _handshake(exchange);
      return ready(exchange);
    });
  }
}

PaymentResult _outcome(PaymentRequest request, Map<String, dynamic> data) {
  final code = data['responseCode'];
  final status = data['trnStatus'];
  final type = data['txnType'];
  final amount = data['amount'];
  if (code is! String || !RegExp(r'^\d{4}$').hasMatch(code)) throw _invalid;
  if (type != null && type != '' && type != (request.isRefund ? '2' : '1')) {
    throw _invalid;
  }
  if (amount != null &&
      amount != '' &&
      (amount is! String || amount.replaceAll(',', '.') != request.amount)) {
    throw _invalid;
  }
  final state = switch (status) {
    '1' || null || '' when code == '0000' => PaymentStatus.approved,
    '2' when code != '0000' => PaymentStatus.declined,
    '3' => PaymentStatus.reversed,
    '4' when code != '0000' => PaymentStatus.canceled,
    _ => PaymentStatus.unknown,
  };
  String? field(String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) return null;
    return value.trim();
  }

  final card = CardPaymentData(
    bankTerminalId: field('terminalId'),
    merchant: field('merchant'),
    issuerName: field('issuerName'),
    pan: field('pan'),
    date: field('date'),
    time: field('time'),
    entryMode: field('posEntryMode'),
    signatureRequired: switch (field('signVerif')) {
      '0' => false,
      '1' => true,
      _ => null,
    },
  );
  return PaymentResult(
    state,
    card: card.toJson().isEmpty ? null : card,
    slip: BankSlip.fromText(data['receipt']),
    responseCode: code,
    rrn: field('rrn'),
    approvalCode: field('approvalCode'),
    invoiceNumber: field('invoiceNumber'),
  );
}

const _invalid = TerminalException(TerminalIssue.invalidResponse);

List<int>? _decode(List<int> buffer, int byte) {
  if (byte == 0) return buffer.isEmpty ? null : buffer;
  if (buffer.length >= 65536) throw _invalid;
  buffer.add(byte);
  return null;
}

List<int> _packet(String method, Map<String, String>? params) => [
  if (method == 'PingDevice') 0,
  ...utf8.encode(jsonEncode({'method': method, 'step': 0, 'params': ?params})),
  0,
];

Map<String, dynamic> _parse(List<int> bytes, String method) =>
    _validate(_readJson(bytes), method);

Map<String, dynamic> _readJson(List<int> bytes) {
  final dynamic data;
  try {
    data = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw _invalid;
  }
  if (data is! Map<String, dynamic>) throw _invalid;
  return data;
}

Map<String, dynamic> _validate(Map<String, dynamic> data, String method) {
  if (data['method'] == 'ServiceMessage' && data['params'] is Map) {
    final type = data['params']['msgType'];
    if (type is! String) throw _invalid;
    switch (type.trim()) {
      case 'deviceBusy':
        throw const TerminalException(TerminalIssue.busy);
      case 'methodNotImplemented':
        throw const TerminalException(TerminalIssue.unsupported);
    }
  }
  if (data['method'] != method || data['step'] != 0) throw _invalid;
  if (data['error'] == true) {
    throw const TerminalException(TerminalIssue.rejected);
  }
  final params = data['params'];
  if (data['error'] != false || params is! Map<String, dynamic>) throw _invalid;
  return params;
}
