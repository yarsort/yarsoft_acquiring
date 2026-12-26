/// A stable local ID links transactions to a device even after a rename.
final class TerminalDevice {
  final String id;
  final String name;
  final String protocol;
  final TerminalConnection connection;

  TerminalDevice({
    required this.id,
    required this.name,
    required this.protocol,
    required this.connection,
  }) {
    for (final field in [id, name, protocol]) {
      if (field.trim().isEmpty || field.trim() != field) {
        throw ArgumentError('Invalid terminal setting');
      }
    }
  }

  TerminalDevice copyWith({
    String? name,
    String? protocol,
    TerminalConnection? connection,
  }) => TerminalDevice(
    id: id,
    name: name ?? this.name,
    protocol: protocol ?? this.protocol,
    connection: connection ?? this.connection,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol,
    'connection': connection.toJson(),
  };

  factory TerminalDevice.fromJson(
    Map<String, dynamic> json, {
    TerminalConnection Function(Map<String, dynamic>)? decodeConnection,
  }) {
    final connection = json['connection'];
    if (json['id'] is! String ||
        json['name'] is! String ||
        json['protocol'] is! String ||
        connection is! Map<String, dynamic>) {
      throw const FormatException('Invalid device settings');
    }
    return TerminalDevice(
      id: json['id'],
      name: json['name'],
      protocol: json['protocol'],
      connection: switch (connection) {
        {'type': 'tcp', 'host': String host, 'port': int port} => TcpConnection(
          host,
          port: port,
        ),
        {'type': 'serial', 'port': String port} => SerialConnection(port),
        _ =>
          decodeConnection?.call(connection) ??
              (throw const FormatException('Unknown connection')),
      },
    );
  }
}

/// Additional drivers may provide their own connection types.
abstract interface class TerminalConnection {
  String get endpoint;
  Map<String, Object> toJson();
}

final class TcpConnection implements TerminalConnection {
  final String host;
  final int port;
  TcpConnection(String address, {required this.port})
    : host = address.trim().toLowerCase() {
    if (host.isEmpty ||
        RegExp(r'[\s/\\]').hasMatch(host) ||
        port < 1 ||
        port > 65535) {
      throw ArgumentError('Invalid TCP settings');
    }
  }
  @override
  String get endpoint => 'tcp://$host:$port';
  @override
  Map<String, Object> toJson() => {'type': 'tcp', 'host': host, 'port': port};
}

final class SerialConnection implements TerminalConnection {
  final String port;
  SerialConnection(String name) : port = name.trim().toUpperCase() {
    if (!RegExp(r'^COM[1-9][0-9]{0,4}$').hasMatch(port)) {
      throw ArgumentError('Invalid COM port');
    }
  }
  @override
  String get endpoint => port;
  @override
  Map<String, Object> toJson() => {'type': 'serial', 'port': port};
}
