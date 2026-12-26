import 'dart:async';

import 'payment.dart';

enum AcquiringStage {
  connecting,
  processing,
  waitingForCard,
  cardRead,
  chipCard,
  authorizing,
  cashierAction,
  printing,
  enterPin,
  cardRemoved,
  selectApplication,
  interruptRequested,
  checkingInterrupt,
  interruptAcknowledged,
  interruptUnavailable,
  progressUnavailable,
  finished,
  failed,
}

final class AcquiringEvent {
  final String attemptId, terminalId;
  final AcquiringStage stage;
  final PaymentStatus? status;
  const AcquiringEvent(
    this.attemptId,
    this.terminalId,
    this.stage, {
    this.status,
  });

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
  Stream<AcquiringEvent> get events => _events.stream;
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
