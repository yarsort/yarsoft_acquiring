/// Windows acquiring adapters for PrivatBank ECR JSON, B-POS1 and POSAPI.
///
/// Select a [TerminalDevice] and create its adapter through [ProtocolRegistry] and pass a durable
/// [SqlitePaymentJournal] to [AcquiringTerminal.purchase] or
/// [AcquiringTerminal.refund]. Check [PaymentResult.status] before completing
/// checkout. Resolve uncertain attempts before submitting another payment.
///
/// Optional interfaces expose diagnostics, merchant lists, bank slips,
/// transaction activity and settlement on supported adapters.
library;

export 'src/protocols/json/privatbank_json.dart' show PrivatBankJson;
export 'src/yarsoft_acquiring_base.dart';
export 'src/models/payment.dart';
export 'src/models/sqlite_payment_journal.dart';
export 'src/models/device.dart';
export 'src/providers/registry.dart';
export 'src/providers/operation.dart';
export 'src/transports/channel.dart';
export 'src/models/control.dart'
    show AcquiringEvent, AcquiringStage, PaymentControl;
export 'src/models/receipt.dart';
export 'src/protocols/posapi/posapi.dart';
export 'src/protocols/bpos/bpos.dart';
export 'src/protocols/posapi/posapi_com.dart';
