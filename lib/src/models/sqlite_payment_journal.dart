import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'payment.dart';
import 'receipt.dart';

/// Use one durable database across terminals and processes. The caller owns it.
final class SqlitePaymentJournal implements TransactionJournal {
  final Database _db;

  /// Tables and uniqueness guards for attempts, endpoints and transaction IDs.
  static const schema = '''
      CREATE TABLE IF NOT EXISTS acquiring_attempts(
        id TEXT PRIMARY KEY NOT NULL, receipt TEXT NOT NULL, organization TEXT NOT NULL,
        part TEXT NOT NULL, terminal TEXT NOT NULL, endpoint TEXT NOT NULL,
        merchant TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount>0),
        original TEXT, status TEXT NOT NULL, response TEXT, rrn TEXT, approval TEXT,
        invoice TEXT, created TEXT DEFAULT CURRENT_TIMESTAMP, updated TEXT DEFAULT CURRENT_TIMESTAMP,
        evidence TEXT, card_data TEXT
      );
      CREATE TABLE IF NOT EXISTS acquiring_transaction_ids(
        attempt TEXT PRIMARY KEY NOT NULL REFERENCES acquiring_attempts(id),
        transaction_id TEXT NOT NULL
      );
      CREATE UNIQUE INDEX IF NOT EXISTS acquiring_part
        ON acquiring_attempts(receipt,organization,part,original IS NULL)
        WHERE status IN ('pending','unknown','approved');
      CREATE UNIQUE INDEX IF NOT EXISTS acquiring_terminal
        ON acquiring_attempts(terminal) WHERE status IN ('pending','unknown');
      CREATE UNIQUE INDEX IF NOT EXISTS acquiring_endpoint
        ON acquiring_attempts(endpoint) WHERE status IN ('pending','unknown');
    ''';

  /// Creates missing tables and indexes and upgrades legacy card metadata.
  /// Keep the supplied database open until all operations have completed.
  SqlitePaymentJournal(this._db) {
    _db.execute(schema);
    final columns = _db.select('PRAGMA table_info(acquiring_attempts)');
    if (!columns.any((row) => row['name'] == 'card_data')) {
      _db.execute('ALTER TABLE acquiring_attempts ADD COLUMN card_data TEXT');
    }
  }

  @override
  String? reserve(PaymentRequest request, String endpoint) {
    request.validate();
    _db.execute('BEGIN IMMEDIATE');
    try {
      String? rrn;
      if (request.externalPurchaseMinor != null) {
        final used =
            _db
                    .select(
                      """
          SELECT COALESCE(SUM(amount),0) AS total FROM acquiring_attempts
          WHERE original=? AND status IN ('pending','unknown','approved')
        """,
                      [request.originalAttemptId],
                    )
                    .single['total']
                as int;
        final conflicts = _db.select(
          """
          SELECT 1 FROM acquiring_attempts WHERE id=? OR
            (original IS NULL AND organization=? AND merchant=? AND rrn=?
             AND status='approved') OR
            (original=? AND status IN ('pending','unknown','approved')
             AND (organization<>? OR merchant<>? OR terminal<>? OR endpoint<>?))
          LIMIT 1
        """,
          [
            request.originalAttemptId,
            request.organizationId,
            request.merchantId,
            request.originalRrn,
            request.originalAttemptId,
            request.organizationId,
            request.merchantId,
            request.terminalId,
            endpoint,
          ],
        );
        if (conflicts.isNotEmpty ||
            used + request.amountMinor > request.externalPurchaseMinor!) {
          throw StateError('Conflicting or insufficient external purchase');
        }
        rrn = request.originalRrn;
      } else if (request.isRefund) {
        final rows = _db.select(
          '''
          SELECT rrn, amount - COALESCE((
            SELECT SUM(amount) FROM acquiring_attempts
            WHERE original=? AND status IN ('pending','unknown','approved')
          ),0) AS remaining FROM acquiring_attempts
          WHERE id=? AND organization=? AND merchant=? AND terminal=?
            AND original IS NULL AND status='approved'
        ''',
          [
            request.originalAttemptId,
            request.originalAttemptId,
            request.organizationId,
            request.merchantId,
            request.terminalId,
          ],
        );
        if (rows.isEmpty ||
            (rows.single['remaining'] as int) < request.amountMinor) {
          throw StateError(
            'Original purchase not found or insufficient refundable amount',
          );
        }
        rrn = rows.single['rrn'] as String?;
        if (rrn == null || rrn.trim().isEmpty) {
          rrn = request.originalRrn;
        }
        if (rrn == null ||
            rrn.isEmpty ||
            (request.originalRrn != null && request.originalRrn != rrn)) {
          throw StateError('Missing or inconsistent original RRN');
        }
      }
      _db.execute(
        '''
        INSERT INTO acquiring_attempts
        (id,receipt,organization,part,terminal,endpoint,merchant,amount,original,status)
        VALUES (?,?,?,?,?,?,?,?,?,'pending')
      ''',
        [
          request.attemptId,
          request.receiptId,
          request.organizationId,
          request.partId,
          request.terminalId,
          endpoint,
          request.merchantId,
          request.amountMinor,
          request.originalAttemptId,
        ],
      );
      _db.execute('COMMIT');
      return rrn;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  PaymentResult? lookup(String attemptId) {
    final rows = _db.select('SELECT * FROM acquiring_attempts WHERE id=?', [
      attemptId,
    ]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    return _result(row);
  }

  /// Most recently inserted local attempt matching the supplied filters.
  /// Includes unsent requests. Returns null if no record matches.
  PaymentAttempt? lastAttempt({
    required String terminalId,
    String? organizationId,
    String? merchantId,
  }) {
    final rows = _db.select(
      """
      SELECT * FROM acquiring_attempts WHERE terminal=?
        AND (? IS NULL OR organization=?) AND (? IS NULL OR merchant=?)
      ORDER BY rowid DESC LIMIT 1
    """,
      [terminalId, organizationId, organizationId, merchantId, merchantId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (request: _request(row), result: _result(row));
  }

  @override
  PaymentRequest? requestFor(String attemptId) {
    final rows = _db.select('SELECT * FROM acquiring_attempts WHERE id=?', [
      attemptId,
    ]);
    return rows.isEmpty ? null : _request(rows.single);
  }

  PaymentRequest _request(Row row) {
    return PaymentRequest(
      attemptId: row['id'],
      receiptId: row['receipt'],
      organizationId: row['organization'],
      merchantId: row['merchant'],
      terminalId: row['terminal'],
      partId: row['part'],
      amountMinor: row['amount'],
      originalAttemptId: row['original'],
    );
  }

  PaymentResult _result(Row row) {
    return PaymentResult(
      PaymentStatus.values.byName(row['status']),
      responseCode: row['response'],
      rrn: row['rrn'],
      approvalCode: row['approval'],
      invoiceNumber: row['invoice'],
      card: row['card_data'] == null
          ? null
          : CardPaymentData.fromJson(jsonDecode(row['card_data'] as String)),
    );
  }

  @override
  void recordTransactionId(String attemptId, String transactionId) {
    if (transactionId.trim().isEmpty || transactionId.contains('\x00')) {
      throw ArgumentError('Invalid transaction identifier');
    }
    _db.execute(
      """
      INSERT INTO acquiring_transaction_ids(attempt,transaction_id)
      SELECT id,? FROM acquiring_attempts WHERE id=? AND status='pending'
      ON CONFLICT(attempt) DO UPDATE SET transaction_id=excluded.transaction_id
      WHERE transaction_id=excluded.transaction_id
    """,
      [transactionId, attemptId],
    );
    if (_db.updatedRows != 1) {
      throw StateError('Transaction identifier conflict');
    }
  }

  @override
  String? transactionIdFor(String attemptId) {
    final rows = _db.select(
      'SELECT transaction_id FROM acquiring_transaction_ids WHERE attempt=?',
      [attemptId],
    );
    return rows.isEmpty ? null : rows.single['transaction_id'] as String;
  }

  /// Pending and unknown attempt keys in insertion order.
  List<String> get unresolved => _db
      .select(
        "SELECT id FROM acquiring_attempts WHERE status IN ('pending','unknown') ORDER BY rowid",
      )
      .map((row) => row['id'] as String)
      .toList();

  @override
  void finish(String attemptId, PaymentResult result) =>
      _update(attemptId, result, null);

  /// Only after independent reconciliation and after the original session has stopped.
  void reconcile(
    String attemptId,
    PaymentResult result, {
    required String evidenceId,
  }) {
    if (evidenceId.trim().isEmpty ||
        result.status == PaymentStatus.unknown ||
        result.status == PaymentStatus.notSent) {
      throw ArgumentError('Verified outcome required');
    }
    _update(attemptId, result, evidenceId);
  }

  void _update(String id, PaymentResult result, String? evidence) {
    if (result.status == PaymentStatus.pending) {
      throw ArgumentError('Invalid outcome');
    }
    _db.execute(
      '''
      UPDATE acquiring_attempts SET status=?, response=COALESCE(?,response), rrn=COALESCE(?,rrn), approval=COALESCE(?,approval), invoice=COALESCE(?,invoice),
        card_data=COALESCE(?,card_data), evidence=?, updated=CURRENT_TIMESTAMP
      WHERE id=? AND (status='pending' OR (status='unknown' AND ? IS NOT NULL))
    ''',
      [
        result.status.name,
        result.responseCode,
        result.rrn,
        result.approvalCode,
        result.invoiceNumber,
        result.card == null ? null : jsonEncode(result.card!.toJson()),
        evidence,
        id,
        evidence,
      ],
    );
    if (_db.updatedRows != 1) {
      throw StateError('Attempt already resolved or missing');
    }
  }
}
