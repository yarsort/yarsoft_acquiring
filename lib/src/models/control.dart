import 'dart:async';

import 'payment.dart';

/// Advisory UI stages. Only the final payment result determines success.
enum AcquiringStage {
  /// A connection is being established.
  connecting,

  /// The financial request is being processed.
  processing,

  /// Present or insert a card.
  waitingForCard,

  /// The terminal detected a card.
  cardRead,

  /// A chip card is in use.
  chipCard,

  /// The terminal is requesting authorization.
  authorizing,

  /// Operator input is needed.
  cashierAction,

  /// Receipt printing is in progress.
  printing,

  /// Enter the PIN on the terminal.
  enterPin,

  /// The card was removed.
  cardRemoved,

  /// Choose a payment application.
  selectApplication,

  /// An interruption was requested.
  interruptRequested,

  /// The adapter is checking the interruption outcome.
  checkingInterrupt,

  /// Interruption was acknowledged. Continue awaiting the result.
  interruptAcknowledged,

  /// Interruption is unavailable. The payment may continue.
  interruptUnavailable,

  /// Progress data is unavailable. Keep waiting for the result.
  progressUnavailable,

  /// The operation returned a financial result.
  finished,

  /// An exception escaped the operation. Inspect the journal.
  failed,
}

/// One progress change associated with a single terminal and attempt.
final class AcquiringEvent {
  /// Journal key of the active attempt.
  final String attemptId;

  /// Local device that emitted the progress update.
  final String terminalId;

  /// Current interaction or processing stage.
  final AcquiringStage stage;

  /// Outcome on a finished event, otherwise normally null.
  final PaymentStatus? status;

  /// Creates a progress notification for a checkout listener.
  const AcquiringEvent(
    this.attemptId,
    this.terminalId,
    this.stage, {
    this.status,
  });

  /// Ukrainian display message. Use [stage] for another locale.
  String get message => switch (stage) {
    AcquiringStage.connecting => 'Підключення до термінала',
    AcquiringStage.processing => 'Зачекайте, триває обробка',
    AcquiringStage.waitingForCard => 'Прикладіть або вставте картку',
    AcquiringStage.cardRead => 'Картку зчитано',
    AcquiringStage.chipCard => 'Використовується чип картки',
    AcquiringStage.authorizing => 'Триває авторизація',
    AcquiringStage.cashierAction => 'Потрібна дія касира',
    AcquiringStage.printing => 'Друк квитанції',
    AcquiringStage.enterPin => 'Введіть PIN на терміналі',
    AcquiringStage.cardRemoved => 'Картку вийнято',
    AcquiringStage.selectApplication =>
      'Виберіть платіжний застосунок на терміналі',
    AcquiringStage.interruptRequested => 'Запит на переривання надіслано',
    AcquiringStage.checkingInterrupt => 'Перевіряємо результат переривання',
    AcquiringStage.interruptAcknowledged =>
      'Запит прийнято. Очікуємо результат операції',
    AcquiringStage.interruptUnavailable =>
      'Переривання недоступне. Очікуємо результат',
    AcquiringStage.progressUnavailable =>
      'Стан недоступний. Очікуємо результат',
    AcquiringStage.failed => 'Перевірте журнал операцій',
    AcquiringStage.finished => switch (status) {
      PaymentStatus.approved => 'Операцію схвалено',
      PaymentStatus.declined => 'В операції відмовлено',
      PaymentStatus.reversed => 'Операцію сторновано',
      PaymentStatus.canceled => 'Операцію скасовано',
      PaymentStatus.notSent => 'Операцію не надіслано',
      _ => 'Результат невідомий. Потрібна звірка',
    },
  };
}

/// Single-use control, scoped to one purchase or refund.
final class PaymentControl {
  final _events = StreamController<AcquiringEvent>.broadcast();
  bool _started = false, _active = false, _requested = false;

  /// Broadcast stream. Subscribe before dispatch. Closes when processing ends.
  Stream<AcquiringEvent> get events => _events.stream;

  /// Whether this control accepted a local interruption request.
  bool get interruptRequested => _requested;

  /// True means locally queued, not canceled by the terminal.
  bool interrupt() {
    if (!_active || _requested) return false;
    _requested = true;
    return true;
  }
}

Future<PaymentResult> monitorPayment(
  PaymentControl control,
  PaymentRequest request,
  Future<PaymentResult> Function(void Function(AcquiringStage) emit) action,
) async {
  if (control._started) {
    throw StateError('Use a new PaymentControl for each attempt');
  }
  control._started = true;
  AcquiringStage? previous;
  void emit(AcquiringStage stage, [PaymentStatus? status]) {
    if (previous == stage) return;
    previous = stage;
    control._events.add(
      AcquiringEvent(
        request.attemptId,
        request.terminalId,
        stage,
        status: status,
      ),
    );
  }

  try {
    emit(AcquiringStage.connecting);
    final result = await action((stage) {
      if (stage == AcquiringStage.processing) control._active = true;
      emit(stage);
    });
    emit(AcquiringStage.finished, result.status);
    return result;
  } catch (_) {
    emit(AcquiringStage.failed);
    rethrow;
  } finally {
    control._active = false;
    unawaited(control._events.close());
  }
}
