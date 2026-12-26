import 'models/receipt.dart';
import 'models/control.dart';
import 'models/payment.dart';

abstract interface class TerminalDiagnostics {
  Future<void> ping();
  Future<String> getTerminalInfo();
}

/// Protocol-independent checkout operations.
abstract interface class AcquiringTerminal {
  Future<PaymentResult> purchase(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  });
  Future<PaymentResult> refund(
    PaymentRequest request,
    PaymentJournal journal, {
    PaymentControl? control,
  });
}

/// A terminal-wide snapshot cannot establish the outcome of a specific payment.
enum TerminalActivity { inProgress, completed, busy, unknown }

abstract interface class LastOperationReader {
  Future<TerminalActivity> checkLastOperation();
}

abstract interface class TerminalReceipts {
  Future<BankSlip> getReceipt(
    String invoiceNumber, {
    String? merchantId,
    bool printOnTerminal = false,
  });
  Future<BankSlip> getLastReceipt({bool printOnTerminal = false});
}

abstract interface class TerminalReports {
  Future<String> audit(String merchantId);
  Future<String> settlement(String merchantId);
}

abstract interface class MerchantDirectory {
  Future<Map<String, String>> getMerchantList();
}

enum TerminalIssue {
  busy,
  unsupported,
  rejected,
  invalidResponse,
  disconnected,
}

/// Contains no raw terminal data.
final class TerminalException implements Exception {
  final TerminalIssue issue;
  const TerminalException(this.issue);

  @override
  String toString() => 'TerminalException: ${issue.name}';
}
