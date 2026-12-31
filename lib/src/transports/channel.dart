import 'dart:async';
import 'dart:collection';

import '../models/device.dart';
import '../yarsoft_acquiring_base.dart';
import 'serial.dart';
import 'tcp.dart';

/// Sends one packet and awaits one frame within a shared time limit.
typedef Exchange = Future<List<int>> Function(List<int>, Duration);

/// Consumes a byte, updating the buffer until it can return a full frame.
typedef FrameDecoder = List<int>? Function(List<int> buffer, int byte);

final _active = <String>{};

/// Keep one reader for both payment and service replies.
final class TerminalChannel {
  final Future<void> Function(List<int>, Duration) _write;
  final Future<List<int>> Function(Duration) _read;
  final FrameDecoder _decode;
  final _frames = Queue<List<int>>();
  var _buffer = <int>[];

  TerminalChannel._(this._write, this._read, this._decode);

  /// Writes one packet without consuming a response.
  Future<void> write(List<int> packet, Duration limit) async {
    if (limit <= Duration.zero) throw TimeoutException('Write deadline');
    await _write(packet, limit);
  }

  /// Returns null on an idle interval. Partial frames remain buffered.
  Future<List<int>?> poll(Duration interval) async {
    if (_frames.isNotEmpty) return _frames.removeFirst();
    final List<int> chunk;
    try {
      chunk = await _read(interval);
    } on TerminalException catch (error) {
      if (error.issue == TerminalIssue.disconnected && _buffer.isNotEmpty) {
        throw const TerminalException(TerminalIssue.invalidResponse);
      }
      rethrow;
    }
    for (final byte in chunk) {
      final frame = _decode(_buffer, byte);
      if (frame != null) {
        _frames.add(frame);
        _buffer = <int>[];
      }
    }
    return _frames.isEmpty ? null : _frames.removeFirst();
  }

  /// Writes once and waits for a frame within the remaining deadline.
  Future<List<int>> exchange(List<int> packet, Duration limit) async {
    final timer = Stopwatch()..start();
    await write(packet, limit);
    while (timer.elapsed < limit) {
      final reply = await poll(limit - timer.elapsed);
      if (reply != null) return reply;
    }
    throw TimeoutException('Terminal response', limit);
  }
}

/// Opens one exclusive endpoint for sequential request-response exchanges.
/// The transport closes when the callback returns or throws.
Future<T> withChannel<T>(
  TerminalConnection connection,
  Duration timeout,
  FrameDecoder decode,
  Future<T> Function(Exchange) run,
) => withDuplexChannel(
  connection,
  timeout,
  decode,
  (channel) => run(channel.exchange),
);

/// Shares a single framed reader across financial and service messages.
/// Rejects concurrent use of this endpoint in the current isolate.
Future<T> withDuplexChannel<T>(
  TerminalConnection connection,
  Duration timeout,
  FrameDecoder decode,
  Future<T> Function(TerminalChannel) run,
) async {
  if (!_active.add(connection.endpoint)) {
    throw const TerminalException(TerminalIssue.busy);
  }
  try {
    if (connection is SerialConnection) {
      final serial = await SerialPort.open(connection.port);
      try {
        return await run(
          TerminalChannel._(
            (packet, _) => serial.write(packet),
            (_) => serial.read(),
            decode,
          ),
        );
      } finally {
        serial.close();
      }
    }
    if (connection is! TcpConnection) {
      throw UnsupportedError('Unsupported transport');
    }
    return await withTcpConnection(connection.host, connection.port, timeout, (
      socket,
    ) async {
      final chunks = StreamIterator<List<int>>(socket);
      Future<bool>? pending;
      Future<List<int>> read(Duration interval) async {
        pending ??= chunks.moveNext();
        final more = await pending!
            .then<bool?>((value) => value)
            .timeout(interval, onTimeout: () => null);
        if (more == null) return const [];
        pending = null;
        if (!more) throw const TerminalException(TerminalIssue.disconnected);
        return chunks.current;
      }

      try {
        final channel = TerminalChannel._(
          (packet, limit) async {
            socket.add(packet);
            await socket.flush().timeout(limit);
          },
          read,
          decode,
        );
        return await run(channel);
      } finally {
        socket.destroy();
        await chunks.cancel();
      }
    });
  } finally {
    _active.remove(connection.endpoint);
  }
}
