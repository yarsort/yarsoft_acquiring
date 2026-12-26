import '../protocols/posapi.dart';
import '../protocols/posapi_com.dart';
import '../protocols/bpos.dart';
import '../models/device.dart';
import '../protocols/privatbank_json.dart';
import '../yarsoft_acquiring_base.dart';

typedef ProtocolFactory = AcquiringTerminal Function(TerminalDevice device);

/// A new protocol needs a factory, not a change to the checkout code.
final class ProtocolRegistry {
  final _factories = <String, ProtocolFactory>{};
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

  Iterable<String> get protocols => _factories.keys;

  void register(String id, ProtocolFactory factory) {
    if (id.trim().isEmpty || id.trim() != id || _factories.containsKey(id)) {
      throw ArgumentError('Invalid or duplicate protocol ID');
    }
    _factories[id] = factory;
  }

  AcquiringTerminal create(TerminalDevice device) {
    final factory = _factories[device.protocol];
    if (factory == null) {
      throw UnsupportedError('Unknown protocol: ${device.protocol}');
    }
    return factory(device);
  }
}
