import 'dart:io';

/// One session with a bounded connect time. Never retries a command.
Future<T> withTcpConnection<T>(
  String host,
  int port,
  Duration timeout,
  Future<T> Function(Socket) run,
) async {
  final socket = await Socket.connect(host, port, timeout: timeout);
  try {
    return await run(socket);
  } finally {
    socket.destroy();
  }
}
