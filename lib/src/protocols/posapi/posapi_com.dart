import 'dart:async';
import 'dart:convert';

import '../shared/com_worker.dart';

import 'posapi.dart';
import 'posapi_worker.dart';

/// COM activation, connection and exchange failure categories.
enum PosApiIssue {
  /// The x86 COM class is not registered.
  unregistered,

  /// The native module or one of its dependencies could not load.
  missingModule,

  /// COM object creation failed.
  component,

  /// The installed interface lacks required members.
  interfaceMismatch,

  /// The SDK could not open the terminal address.
  port,

  /// The worker exchange failed.
  protocol,
}

/// POSAPI failure with a Ukrainian diagnostic message.
final class PosApiException implements Exception {
  /// Programmatic cause for troubleshooting.
  final PosApiIssue issue;

  /// Wraps a categorized failure without raw SDK data.
  const PosApiException(this.issue);

  @override
  String toString() => switch (issue) {
    PosApiIssue.unregistered =>
      'CardPay.PosApi не зареєстровано для 32-бітних застосунків.',
    PosApiIssue.missingModule =>
      'Не вдалося завантажити posapi2.dll або її залежності (0x8007007E).',
    PosApiIssue.component => 'Не вдалося створити CardPay.PosApi.',
    PosApiIssue.interfaceMismatch =>
      'Компонента не підтримує потрібний інтерфейс POSAPI.',
    PosApiIssue.port =>
      'POSAPI не відкрив підключення. Перевірте адресу та доступність порту.',
    PosApiIssue.protocol => 'Помилка обміну з POSAPI.',
  };
}

/// One 32-bit process per POSAPI session, shared by all calls of that session.
final class PosApiCom implements PosSession {
  final ComWorker _worker;
  final StreamIterator<String> _lines;
  Map<String, dynamic> _fields = const {};
  bool _closed = false;
  PosApiCom._(this._worker) : _lines = _worker.lines;

  static Future<PosApiCom> _start() async {
    final session = PosApiCom._(await ComWorker.start(posApiWorker));
    try {
      await session._response();
      return session;
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  /// Verifies COM activation without opening a terminal.
  static Future<void> probe() async {
    final session = await _start();
    await session.close();
  }

  /// Creates a 32-bit worker and opens the requested terminal address.
  static Future<PosApiCom> open(String address) async {
    final session = await _start();
    try {
      await session._call({'cmd': 'open', 'address': address});
      return session;
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _response() async {
    if (!await _lines.moveNext().timeout(const Duration(seconds: 12))) {
      throw const PosApiException(PosApiIssue.protocol);
    }
    final msg = jsonDecode(_lines.current) as Map<String, dynamic>;
    if (msg['ok'] != true) {
      throw PosApiException(
        PosApiIssue.values.firstWhere(
          (v) => v.name == msg['error'],
          orElse: () => PosApiIssue.protocol,
        ),
      );
    }
    return msg;
  }

  Future<Map<String, dynamic>> _call(Map<String, Object> msg) async {
    if (_closed) throw StateError('Closed POSAPI session');
    _worker.send(jsonEncode(msg));
    return _response();
  }

  @override
  Future<void> set(String parameter, String value) async {
    await _call({'cmd': 'set', 'name': parameter, 'value': value});
  }

  @override
  Future<void> send(PosAction action) async {
    await _call({'cmd': 'send', 'action': action.name});
  }

  @override
  Future<PosReply> receive(Duration timeout) async {
    _fields = const {};
    final msg = await _call({
      'cmd': 'receive',
      'ms': timeout.inMilliseconds.clamp(1, 5000),
    });
    _fields = msg['fields'] as Map<String, dynamic>;
    return PosReply.values.byName(msg['kind']);
  }

  @override
  String? get(String parameter) => _fields[parameter] as String?;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _fields = const {};
    await _worker.close();
  }
}
