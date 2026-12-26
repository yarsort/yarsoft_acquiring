/// Receipt data for the fiscal adapter. Device ID and bank terminal ID differ.
final class CardPaymentData {
  final String? bankTerminalId;
  final String? merchant;
  final String? issuerName;
  final String? acquirerName;
  final String? paymentSystem;
  final String? maskedPan;
  final String? date;
  final String? time;
  final String? entryMode;
  final bool? signatureRequired;

  CardPaymentData({
    this.bankTerminalId,
    this.merchant,
    this.issuerName,
    this.acquirerName,
    this.paymentSystem,
    String? pan,
    this.date,
    this.time,
    this.entryMode,
    this.signatureRequired,
  }) : maskedPan = _mask(pan);

  static String? _mask(String? input) {
    final value = input?.replaceAll(RegExp(r'[\s-]'), '');
    if (value == null || !RegExp(r'^[0-9Xx*•]{4,19}$').hasMatch(value)) {
      return null;
    }
    final suffix = value.substring(value.length - 4);
    if (!RegExp(r'^[0-9]{4}$').hasMatch(suffix)) return null;
    return '************$suffix';
  }

  Map<String, Object> toJson() => {
    'bankTerminalId': ?bankTerminalId,
    'merchant': ?merchant,
    'issuerName': ?issuerName,
    'acquirerName': ?acquirerName,
    'paymentSystem': ?paymentSystem,
    'maskedPan': ?maskedPan,
    'date': ?date,
    'time': ?time,
    'entryMode': ?entryMode,
    'signatureRequired': ?signatureRequired,
  };

  factory CardPaymentData.fromJson(Map<String, dynamic> data) =>
      CardPaymentData(
        bankTerminalId: data['bankTerminalId'],
        merchant: data['merchant'],
        issuerName: data['issuerName'],
        acquirerName: data['acquirerName'],
        paymentSystem: data['paymentSystem'],
        pan: data['maskedPan'],
        date: data['date'],
        time: data['time'],
        entryMode: data['entryMode'],
        signatureRequired: data['signatureRequired'],
      );
}

/// Print-only bank text. Never serialize the terminal response or log this text.
final class BankSlip {
  final String text;
  final bool printAcknowledged;
  const BankSlip._(this.text) : printAcknowledged = false;
  const BankSlip.printed() : text = '', printAcknowledged = true;

  static BankSlip? fromText(Object? input) {
    if (input is! String || input.trim().isEmpty) return null;
    final text = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[\x00-\x08\x0b-\x1f\x7f-\x9f]'), '')
        .replaceAllMapped(
          RegExp(r'\b(?:[0-9]{4}[ -]){3}[0-9]{4}\b|[0-9]{13,19}'),
          (match) {
            final digits = match[0]!.replaceAll(RegExp(r'[^0-9]'), '');
            return '************${digits.substring(digits.length - 4)}';
          },
        );
    return text.trim().isEmpty ? null : BankSlip._(text);
  }
}
