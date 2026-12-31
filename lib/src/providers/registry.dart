import '../protocols/posapi/posapi.dart';
import '../protocols/posapi/posapi_com.dart';
import '../protocols/bpos/bpos.dart';
import '../models/device.dart';
import '../protocols/json/privatbank_json.dart';
import '../yarsoft_acquiring_base.dart';

/// Builds a checkout adapter from a validated terminal profile.
typedef ProtocolFactory = AcquiringTerminal Function(TerminalDevice device);

/// Maps persisted protocol IDs to adapter factories for one application.
final class ProtocolRegistry {
  final _factories = <String, ProtocolFactory>{};

  /// Registers PrivatBank JSON and B-POS1 without connecting to hardware.
  ProtocolRegistry() {
    register(PrivatBankJson.protocolId, PrivatBankJson.fromDevice);
    register(Bpos.protocolId, Bpos.new);
  }

  /// Only expose POSAPI to checkout after successful COM activation.
  Future<void> enablePosApi() async {
    if (_factories.containsKey(PosApi.protocolId)) return;
    await PosApiCom.probe();
    _factories.putIfAbsent(
      PosApi.protocolId,
      () =>
          (device) => PosApi(device, PosApiCom.open),
    );
  }

  /// Currently registered adapter keys in registration order.
  Iterable<String> get protocols => _factories.keys;

  /// Adds a factory. Empty, whitespace-padded and duplicate IDs are rejected.
  void register(String id, ProtocolFactory factory) {
    if (id.trim().isEmpty || id.trim() != id || _factories.containsKey(id)) {
      throw ArgumentError('Invalid or duplicate protocol ID');
    }
    _factories[id] = factory;
  }

  /// Builds the selected adapter or throws [UnsupportedError] for unknown keys.
  AcquiringTerminal create(TerminalDevice device) {
    final factory = _factories[device.protocol];
    if (factory == null) {
      throw UnsupportedError('Unknown protocol: ${device.protocol}');
    }
    return factory(device);
  }
}
