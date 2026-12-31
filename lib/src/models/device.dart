/// A stable local ID links transactions to a device even after a rename.
final class TerminalDevice {
  /// Local identity used for matching financial requests.
  final String id;

  /// Operator-facing label. Renaming preserves [id].
  final String name;

  /// Registered adapter key, such as privatbank.json.
  final String protocol;

  /// Transport address used to open and reserve the endpoint.
  final TerminalConnection connection;

  /// Creates a profile with nonempty, trimmed identifiers and label.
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

  /// Returns a modified profile preserving the same local identity.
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

  /// Encodes the profile and its nested connection for persistence.
  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol,
    'connection': connection.toJson(),
  };

  /// Restores a profile. Supply decodeConnection for nonstandard transports.
  /// Throws [FormatException] for missing fields or unknown connection types.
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
  /// Stable address key used to guard concurrent operations.
  String get endpoint;

  /// Encodes a transport discriminator and its address fields.
  Map<String, Object> toJson();
}

/// Network endpoint for a terminal accepting TCP connections.
final class TcpConnection implements TerminalConnection {
  /// Trimmed lowercase host without a URL scheme.
  final String host;

  /// TCP port in the range 1 through 65535.
  final int port;

  /// Validates and normalizes a host and port.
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

/// Windows COM port profile. Individual adapters may impose lower limits.
final class SerialConnection implements TerminalConnection {
  /// Uppercase COM name, for example COM9.
  final String port;

  /// Normalizes a COM port name and rejects device paths.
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
