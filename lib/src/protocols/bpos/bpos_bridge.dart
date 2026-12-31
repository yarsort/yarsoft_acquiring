import 'dart:async';
import 'dart:convert';

import '../../models/control.dart';
import '../../yarsoft_acquiring_base.dart';
import '../shared/bpos_stage.dart';
import 'bpos_worker.dart';
import '../shared/com_worker.dart';

typedef BposMessage = Map<String, dynamic>;

/// Only the fixed worker script goes on the command line. Each session owns
/// one COM instance, including the confirmation and optional bank slip.
Future<BposMessage> runBposWorker(
  BposMessage request,
  Duration timeout, {
  void Function()? dispatch,
  PaymentControl? control,
  void Function(AcquiringStage)? emit,
}) async {
  final worker = await ComWorker.start(bposWorker);
  final lines = worker.lines;
  final timer = Stopwatch()..start();
  var deadline = timeout;
  Timer? cancel;
  BposMessage? decision;
  var started = false;
  try {
    worker.send(jsonEncode(request));
    while (timer.elapsed < deadline &&
        await lines.moveNext().timeout(deadline - timer.elapsed)) {
      final msg = jsonDecode(lines.current) as BposMessage;
      switch (msg['event']) {
        case 'ready':
          if (started || dispatch == null) {
            throw const TerminalException(TerminalIssue.invalidResponse);
          }
          started = true;
          dispatch();
          worker.send('start');
          emit?.call(AcquiringStage.processing);
          if (control != null) {
            cancel = Timer.periodic(const Duration(milliseconds: 100), (timer) {
              if (control.interruptRequested) {
                timer.cancel();
                try {
                  worker.send('interrupt');
                } on Object {
                  return;
                }
              }
            });
          }
        case 'progress':
          emit?.call(bposStage(msg['code']));
        case 'interrupted':
          emit?.call(AcquiringStage.interruptRequested);
        case 'confirmed':
        case 'rejected':
          if (!started || decision != null) {
            throw const TerminalException(TerminalIssue.invalidResponse);
          }
          decision = msg;
          cancel?.cancel();
          deadline = timer.elapsed + const Duration(seconds: 9);
          worker.endInput();
        case 'slip':
          if (decision != null) {
            decision['text'] = msg['text'];
          } else if (request['action'] == 'slip') {
            return msg;
          }
        case 'probe':
        case 'last':
        case 'empty':
          return msg;
        case 'unsupported':
          throw const TerminalException(TerminalIssue.unsupported);
        default:
          throw const TerminalException(TerminalIssue.disconnected);
      }
    }
    if (decision != null) return decision;
    throw const TerminalException(TerminalIssue.disconnected);
  } catch (_) {
    /// Receipt retrieval is optional and cannot undo a confirmed operation.
    if (decision != null) return decision;
    rethrow;
  } finally {
    cancel?.cancel();
    await worker.close();
  }
}
