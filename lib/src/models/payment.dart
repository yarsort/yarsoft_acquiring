import 'receipt.dart';

enum PaymentStatus {
  pending,
  approved,
  declined,
  reversed,
  canceled,
  unknown,
  notSent,
}

/// The same receipt, organization and installment identify one payment across retries.
final class PaymentRequest {
  final String attemptId,
      receiptId,
      organizationId,
      merchantId,
      terminalId,
      partId;
  final int amountMinor;
  final String? originalAttemptId;

  /// Purchase slip supplied by the host for a refund only.
  final String? originalRrn;

  /// Card amount of a verified host receipt without a local acquiring attempt.
  final int? externalPurchaseMinor;

  const PaymentRequest({
    required this.attemptId,
    required this.receiptId,
    required this.organizationId,
    required this.merchantId,
    required this.terminalId,
    required this.amountMinor,
    this.partId = '1',
    this.originalAttemptId,
    this.originalRrn,
    this.externalPurchaseMinor,
  });

  bool get isRefund => originalAttemptId != null;
  String get amount =>
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}';

  void validate() {
    for (final id in [
      attemptId,
      receiptId,
      organizationId,
      terminalId,
      partId,
      ?originalAttemptId,
    ]) {
      if (id.trim().isEmpty || id.trim() != id || id.contains('\x00')) {
        throw ArgumentError('Invalid identifier');
      }
    }
    if (merchantId.trim().isEmpty ||
        merchantId.trim() != merchantId ||
        merchantId.contains('\x00')) {
      throw ArgumentError('Invalid merchant');
    }
    if (originalRrn != null &&
        (!isRefund || !RegExp(r'^[A-Za-z0-9]{1,13}$').hasMatch(originalRrn!))) {
      throw ArgumentError('Invalid purchase RRN');
    }
    if (externalPurchaseMinor != null &&
        (originalRrn == null ||
            !originalAttemptId!.startsWith('receipt:') ||
            externalPurchaseMinor! < amountMinor)) {
      throw ArgumentError('Invalid external purchase');
    }
    if (amountMinor <= 0) throw ArgumentError('Invalid amount');
  }
}

/// The slip is transient. Only allowlisted transaction data can be serialized.
final class PaymentResult {
  final PaymentStatus status;
  final String? responseCode, rrn, approvalCode, invoiceNumber;
  final CardPaymentData? card;
  final BankSlip? slip;

  /// Neutral payment details, not a provider-specific fiscal request.
  Map<String, Object>? get fiscalData {
    if (status != PaymentStatus.approved) return null;
    return {
      'rrn': ?rrn,
      'approvalCode': ?approvalCode,
      'invoiceNumber': ?invoiceNumber,
      ...?card?.toJson(),
    };
  }

  const PaymentResult(
    this.status, {
    this.responseCode,
    this.rrn,
    this.approvalCode,
    this.invoiceNumber,
    this.card,
    this.slip,
  });
}

abstract interface class PaymentJournal {
  /// Atomically reserve the terminal and receipt part before any network I/O.
  /// Returns the verified original RRN for refunds.
  String? reserve(PaymentRequest request, String endpoint);
  void finish(String attemptId, PaymentResult result);
  PaymentResult? lookup(String attemptId);
}

/// Durable lookup for protocols that issue a transaction ID before completion.
abstract interface class TransactionJournal implements PaymentJournal {
  void recordTransactionId(String attemptId, String transactionId);
  PaymentRequest? requestFor(String attemptId);
  String? transactionIdFor(String attemptId);
}

/// Snapshot of a local attempt, independent of any terminal status response.
typedef PaymentAttempt = ({PaymentRequest request, PaymentResult result});
