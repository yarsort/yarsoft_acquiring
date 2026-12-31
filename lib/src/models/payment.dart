import 'receipt.dart';

/// Outcome stored for one financial attempt.
enum PaymentStatus {
  /// Reserved before dispatch. A session may still be active.
  pending,

  /// The adapter confirmed the requested operation.
  approved,

  /// The terminal declined the request.
  declined,

  /// The terminal reported a reversal.
  reversed,

  /// The operation ended in cancellation.
  canceled,

  /// The outcome requires independent verification before a retry.
  unknown,

  /// The action failed before its dispatch marker.
  notSent,
}

/// The same receipt, organization and installment identify one payment across retries.
final class PaymentRequest {
  /// Unique journal key. Allocate a new key for each submission.
  final String attemptId;

  /// Host sale or return receipt, stable across retries.
  final String receiptId;

  /// Owner of the receipt and original purchase for a refund.
  final String organizationId;

  /// Protocol-specific merchant key or one-based B-POS1 index.
  final String merchantId;

  /// Stable local device ID, distinct from a bank-assigned ID.
  final String terminalId;

  /// Tender within a receipt. Defaults to 1 for a single card payment.
  final String partId;

  /// Positive integer in hundredths, for example 105 for 1.05.
  final int amountMinor;

  /// Approved sale key, or a stable receipt: key for an external sale.
  final String? originalAttemptId;

  /// Purchase reference supplied by the host for a refund only.
  final String? originalRrn;

  /// Card amount of a verified host receipt without a local acquiring attempt.
  final int? externalPurchaseMinor;

  /// Builds a request. Adapters validate it before reservation.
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

  /// Whether an original purchase reference was supplied.
  bool get isRefund => originalAttemptId != null;

  /// Two-decimal representation used by ECR JSON.
  String get amount =>
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}';

  /// Throws [ArgumentError] for invalid IDs, amounts or refund references.
  /// The journal separately verifies the original purchase and remaining balance.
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
  /// Financial outcome, independent of slip availability.
  final PaymentStatus status;

  /// Adapter-specific response code, if the device supplied one.
  final String? responseCode;

  /// Retrieval reference number used to identify the purchase for refunds.
  final String? rrn;

  /// Authorization code returned by the acquirer.
  final String? approvalCode;

  /// Terminal invoice reference used when requesting a slip copy.
  final String? invoiceNumber;

  /// Available masked details for a receipt.
  final CardPaymentData? card;

  /// Print-only content or acknowledgement, omitted from the journal.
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

  /// Describes one response, retaining only the available fields.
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

/// Persistence contract used by all financial adapters.
abstract interface class PaymentJournal {
  /// Atomically reserve the terminal and receipt part before any network I/O.
  /// Returns the verified original RRN for refunds.
  String? reserve(PaymentRequest request, String endpoint);

  /// Stores the outcome of a previously reserved attempt.
  void finish(String attemptId, PaymentResult result);

  /// Returns the stored result or null when the key is absent.
  PaymentResult? lookup(String attemptId);
}

/// Durable lookup for protocols that issue a transaction ID before completion.
abstract interface class TransactionJournal implements PaymentJournal {
  /// Associates the terminal transaction with its pending local attempt.
  void recordTransactionId(String attemptId, String transactionId);

  /// Returns recorded request fields for correlation, or null if absent.
  PaymentRequest? requestFor(String attemptId);

  /// Returns the terminal ID of the transaction once recorded.
  String? transactionIdFor(String attemptId);
}

/// Snapshot of a local attempt, independent of any terminal status response.
typedef PaymentAttempt = ({PaymentRequest request, PaymentResult result});
