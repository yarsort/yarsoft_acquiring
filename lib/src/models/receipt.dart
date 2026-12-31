/// Receipt data for the fiscal adapter. Device ID and bank terminal ID differ.
final class CardPaymentData {
  /// Bank-assigned terminal identifier printed on the receipt.
  final String? bankTerminalId;

  /// Merchant value from the device, which may differ from its selection key.
  final String? merchant;

  /// Name of the card issuer when supplied.
  final String? issuerName;

  /// Name of the acquiring institution when supplied.
  final String? acquirerName;

  /// Card scheme reported by the terminal.
  final String? paymentSystem;

  /// Twelve asterisks and the last four digits, or null if unusable.
  final String? maskedPan;

  /// Transaction date in the source protocol format.
  final String? date;

  /// Transaction time in the source protocol format.
  final String? time;

  /// Card entry mode in the source protocol format.
  final String? entryMode;

  /// Whether a signature was requested, or null if unspecified.
  final bool? signatureRequired;

  /// Masks the supplied PAN before retaining the receipt fields.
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

  /// Serializes present fields only, including the masked suffix if available.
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

  /// Restores recorded metadata and reapplies masking.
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
  /// Printable slip, empty for an acknowledgement without a copy.
  final String text;

  /// Whether the terminal acknowledged printing without providing text.
  final bool printAcknowledged;
  const BankSlip._(this.text) : printAcknowledged = false;

  /// Creates a print acknowledgement without receipt content.
  const BankSlip.printed() : text = '', printAcknowledged = true;

  /// Normalizes line endings, removes control characters and masks common
  /// card number patterns. Returns null for absent or blank content.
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
