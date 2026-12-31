import '../models/payment.dart';

/// A protocol marks dispatch immediately before the first financial write.
typedef PaymentAction = Future<PaymentResult> Function(
  String? originalRrn,
  void Function() markDispatched,
);

/// Validates and reserves before invoking the adapter, then persists its result.
/// Action errors become notSent before dispatch or unknown afterwards.
/// Validation, reservation and journal completion failures propagate.
Future<PaymentResult> runPayment({
  required PaymentRequest request,
  required PaymentJournal journal,
  required String endpoint,
  required PaymentAction action,
}) async {
  request.validate();
  final rrn = journal.reserve(request, endpoint);
  var dispatched = false;
  PaymentResult result;
  try {
    if (request.isRefund && (rrn == null || rrn.trim().isEmpty)) {
      throw StateError('Missing RRN');
    }
    result = await action(rrn, () => dispatched = true);
  } catch (_) {
    /// Even a partial write can lead to approval. Never retry automatically.
    result = PaymentResult(
      dispatched ? PaymentStatus.unknown : PaymentStatus.notSent,
    );
  }
  journal.finish(request.attemptId, result);
  return result;
}
