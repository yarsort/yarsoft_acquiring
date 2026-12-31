import 'models/receipt.dart';
import 'models/control.dart';
import 'models/payment.dart';

/// Nonfinancial checks for adapters exposing a device handshake.
abstract interface class TerminalDiagnostics {
  /// Checks connectivity without starting a payment.
  Future<void> ping();

  /// Reads the adapter-specific device or firmware description.
  Future<String> getTerminalInfo();
}

/// Protocol-independent checkout operations.
abstract interface class AcquiringTerminal {
  /// Submits a sale without an original purchase reference.
  /// Use a new attempt ID and optional single-use control. Await the result
  /// even after requesting interruption. Reservation errors propagate.
  Future<PaymentResult> purchase(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  });

  /// Returns a positive amount against a verified original purchase.
  /// Supply its attempt ID and a separate return receipt identifier.
  Future<PaymentResult> refund(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  });
}

/// A terminal-wide snapshot cannot establish the outcome of a specific payment.
enum TerminalActivity {
  /// An operation is still running.
  inProgress,

  /// Activity has ended or a record exists. Approval is not implied.
  completed,

  /// The endpoint cannot be queried during another session.
  busy,

  /// The device did not provide conclusive activity information.
  unknown,
}

/// Read-only activity probe without automatic journal changes.
abstract interface class LastOperationReader {
  /// Reads terminal activity without identifying a specific attempt.
  Future<TerminalActivity> checkLastOperation();
}

/// Explicit bank slip copy requests with adapter-dependent printing.
abstract interface class TerminalReceipts {
  /// Requests a nonzero invoice. B-POS1 requires the merchant index.
  /// POSAPI requires printOnTerminal to be true and may print immediately.
  Future<BankSlip> getReceipt(
    String invoiceNumber, {
    String? merchantId,
    bool printOnTerminal = false,
  });

  /// Requests the latest slip without associating it with a local sale.
  Future<BankSlip> getLastReceipt({bool printOnTerminal = false});
}

/// Merchant reports with potential settlement side effects.
abstract interface class TerminalReports {
  /// Returns the merchant audit report for printing.
  Future<String> audit(String merchantId);

  /// Initiates merchant settlement. Never retry automatically on timeout.
  Future<String> settlement(String merchantId);
}

/// Merchant selection for multi-organization checkouts.
abstract interface class MerchantDirectory {
  /// Maps request keys to display labels. Labels may be empty.
  Future<Map<String, String>> getMerchantList();
}

/// Protocol-independent failures outside the financial outcome model.
enum TerminalIssue {
  /// The endpoint already has an active session.
  busy,

  /// The requested feature is unavailable.
  unsupported,

  /// The terminal rejected a command.
  rejected,

  /// A frame or required field failed validation.
  invalidResponse,

  /// The connection ended before the expected reply.
  disconnected,
}

/// Contains no raw terminal data.
final class TerminalException implements Exception {
  /// Machine-readable category for user feedback.
  final TerminalIssue issue;

  /// Creates a failure without attaching sensitive response data.
  const TerminalException(this.issue);

  @override
  String toString() => 'TerminalException: ${issue.name}';
}
