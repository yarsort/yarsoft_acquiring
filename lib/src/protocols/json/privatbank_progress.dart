part of 'privatbank_json.dart';

Future<Map<String, dynamic>> _watch(
  TerminalChannel channel,
  String method,
  Map<String, String> params,
  PaymentControl control,
  void Function(AcquiringStage) emit,
  Duration limit,
) async {
  final timer = Stopwatch()..start();
  const interval = Duration(milliseconds: 750);
  var next = interval;
  var awaitingStatus = false, interrupted = false, polling = true;
  Future<void> service(String type) => channel.write(
    _packet('ServiceMessage', {'msgType': type}),
    limit - timer.elapsed,
  );
  await channel.write(_packet(method, params), limit);
  emit(AcquiringStage.processing);
  while (timer.elapsed < limit) {
    final remaining = limit - timer.elapsed;
    const tick = Duration(milliseconds: 100);
    final frame = await channel.poll(remaining < tick ? remaining : tick);
    if (frame != null) {
      final data = _readJson(frame);
      if (data['method'] != 'ServiceMessage') return _validate(data, method);
      final fields = data['params'];
      if (fields is! Map || data['step'] != 0) throw _invalid;
      final type = fields['msgType'];
      if (type is! String) throw _invalid;
      switch (type.trim()) {
        case 'interruptTransmitted':
          if (interrupted) {
            emit(
              data['error'] == false
                  ? AcquiringStage.interruptAcknowledged
                  : AcquiringStage.interruptUnavailable,
            );
          }
        case 'getLastStatMsgCode':
          awaitingStatus = false;
          if (!interrupted) {
            emit(
              data['error'] == false
                  ? bposStage(fields['LastStatMsgCode'])
                  : AcquiringStage.progressUnavailable,
            );
          }
        case 'methodNotImplemented':
        case 'deviceBusy':
          if (!interrupted && !awaitingStatus) throw _invalid;
          polling = false;
          emit(
            interrupted
                ? AcquiringStage.interruptUnavailable
                : AcquiringStage.progressUnavailable,
          );
      }
    }
    if (control.interruptRequested && !interrupted) {
      interrupted = true;
      await service('interrupt');
      emit(AcquiringStage.interruptRequested);
    } else if (!interrupted &&
        polling &&
        !awaitingStatus &&
        timer.elapsed >= next) {
      await service('getLastStatMsgCode');
      next = timer.elapsed + interval;
      awaitingStatus = true;
    }
  }
  throw TimeoutException('Terminal response', limit);
}
