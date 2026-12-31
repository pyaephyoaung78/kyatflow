import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';

typedef DocumentsDirectoryProvider = Future<Directory> Function();
typedef ShareInvoker = Future<ShareResult> Function(ShareParams params);

class CsvBackupService {
  factory CsvBackupService({
    required DatabaseHelper databaseHelper,
    DocumentsDirectoryProvider? documentsDirectoryProvider,
    ShareInvoker? shareInvoker,
    DateTime Function()? clock,
  }) {
    return CsvBackupService._(
      databaseHelper,
      documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
      shareInvoker ?? SharePlus.instance.share,
      clock ?? DateTime.now,
    );
  }

  CsvBackupService._(
    this._databaseHelper,
    this._documentsDirectoryProvider,
    this._shareInvoker,
    this._clock,
  );

  final DatabaseHelper _databaseHelper;
  final DocumentsDirectoryProvider _documentsDirectoryProvider;
  final ShareInvoker _shareInvoker;
  final DateTime Function() _clock;

  Future<File> createBackup() async {
    final snapshot = await _databaseHelper.getBackupSnapshot();
    final directory = await _documentsDirectoryProvider();
    final exportDirectory = Directory(
      p.join(directory.path, 'kyatflow_exports'),
    );
    await exportDirectory.create(recursive: true);
    final generatedAt = _clock();
    final file = File(p.join(exportDirectory.path, _fileName(generatedAt)));
    await file.writeAsString(
      '\uFEFF${CsvBackupEncoder().encode(snapshot)}',
      flush: true,
    );
    return file;
  }

  Future<BackupShareResult> createAndShare({Rect? sharePositionOrigin}) async {
    final file = await createBackup();
    try {
      final shareResult = await _shareInvoker(
        ShareParams(
          title: 'Kyat Flow backup',
          subject: 'Kyat Flow local CSV backup',
          text: 'Kyat Flow local data backup',
          files: [XFile(file.path, mimeType: 'text/csv')],
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      return BackupShareResult(file: file, shareResult: shareResult);
    } catch (error) {
      throw BackupShareException(file: file, cause: error);
    }
  }

  String _fileName(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return 'kyatflow-backup-${value.year}${two(value.month)}${two(value.day)}-'
        '${two(value.hour)}${two(value.minute)}${two(value.second)}.csv';
  }
}

class BackupShareException implements Exception {
  const BackupShareException({required this.file, required this.cause});

  final File file;
  final Object cause;

  @override
  String toString() => 'BackupShareException: $cause';
}

class BackupShareResult {
  const BackupShareResult({required this.file, required this.shareResult});

  final File file;
  final ShareResult shareResult;
}

class CsvBackupEncoder {
  static const _columns = [
    'record_type',
    'id',
    'name',
    'icon',
    'color',
    'type',
    'is_archived',
    'amount',
    'category_id',
    'timestamp_epoch_ms',
    'timestamp_iso8601',
    'note',
    'amount_limit',
    'carried_amount',
    'month',
    'year',
    'alert_percentage',
    'frequency',
    'first_due_epoch_ms',
    'first_due_iso8601',
    'next_due_epoch_ms',
    'next_due_iso8601',
    'last_executed_epoch_ms',
    'last_executed_iso8601',
    'is_active',
    'wallet_id',
    'destination_id',
    'fee',
    'is_default',
    'manual',
    'once_only',
    'reminder_days',
    'next_amount',
    'goal_id',
    'deadline',
  ];

  String encode(DatabaseBackupSnapshot snapshot) {
    final rows = <List<Object?>>[_columns];
    for (final category in snapshot.categories) {
      rows.add(
        _row({
          'record_type': 'category',
          'id': category['id'],
          'name': category['name'],
          'icon': category['icon'],
          'color': category['color'],
          'type': category['type'],
          'is_archived': category['is_archived'],
        }),
      );
    }
    for (final transaction in snapshot.transactions) {
      final timestamp = transaction['timestamp'] as int;
      rows.add(
        _row({
          'record_type': 'transaction',
          'wallet_id': transaction['wallet_id'],
          'id': transaction['id'],
          'type': transaction['type'],
          'amount': transaction['amount'],
          'category_id': transaction['category_id'],
          'timestamp_epoch_ms': timestamp,
          'timestamp_iso8601': _iso8601(timestamp),
          'note': transaction['note'],
        }),
      );
    }
    for (final budget in snapshot.budgets) {
      rows.add(
        _row({
          'record_type': 'budget',
          'id': budget['id'],
          'category_id': budget['category_id'],
          'amount_limit': budget['amount_limit'],
          'carried_amount': (budget['carried_minor'] as int? ?? 0) / 100,
          'month': budget['month'],
          'year': budget['year'],
          'alert_percentage': budget['alert_percentage'],
        }),
      );
    }
    for (final rule in snapshot.recurringRules) {
      final firstDue = rule['first_due'] as int;
      final nextDue = rule['next_due'] as int;
      final lastExecuted = rule['last_executed'] as int?;
      rows.add(
        _row({
          'record_type': 'recurring_rule',
          'manual': rule['manual'],
          'once_only': rule['once_only'],
          'reminder_days': rule['reminder_days'],
          'next_amount': rule['next_amount_minor'] == null
              ? null
              : (rule['next_amount_minor'] as int) / 100,
          'wallet_id': rule['wallet_id'],
          'id': rule['id'],
          'name': rule['name'],
          'type': rule['type'],
          'amount': rule['amount'],
          'category_id': rule['category_id'],
          'frequency': rule['frequency'],
          'note': rule['note'],
          'first_due_epoch_ms': firstDue,
          'first_due_iso8601': _iso8601(firstDue),
          'next_due_epoch_ms': nextDue,
          'next_due_iso8601': _iso8601(nextDue),
          'last_executed_epoch_ms': lastExecuted,
          'last_executed_iso8601': lastExecuted == null
              ? null
              : _iso8601(lastExecuted),
          'is_active': rule['is_active'],
        }),
      );
    }
    for (final w in snapshot.wallets) {
      rows.add(
        _row({
          'record_type': 'wallet',
          'wallet_id': w['id'],
          'name': w['name'],
          'amount': (w['opening_minor'] as int) / 100,
          'is_default': w['is_default'],
        }),
      );
    }
    for (final e in snapshot.walletEvents) {
      rows.add(
        _row({
          'record_type': e['destination_id'] == null
              ? 'adjustment'
              : 'transfer',
          'id': e['id'],
          'wallet_id': e['source_id'],
          'destination_id': e['destination_id'],
          'category_id': e['fee_category_id'],
          'amount': (e['amount_minor'] as int) / 100,
          'fee': (e['fee_minor'] as int) / 100,
          'note': e['note'],
          'timestamp_epoch_ms': e['timestamp'],
          'timestamp_iso8601': _iso8601(e['timestamp'] as int),
        }),
      );
    }
    for (final table in planningTables) {
      for (final plan
          in snapshot.plans[table] ?? const <Map<String, Object?>>[]) {
        final amount = plan['amount_minor'] ?? plan['target_minor'];
        rows.add(
          _row({
            ...plan,
            'record_type': table,
            'id': plan['uuid'] ?? plan['template_id'],
            if (amount != null) 'amount': (amount as int) / 100,
            if (plan['amount_limit_minor'] != null)
              'amount_limit': (plan['amount_limit_minor'] as int) / 100,
            if (plan['deadline'] != null)
              'deadline': _iso8601(plan['deadline'] as int),
            if (plan['timestamp'] != null)
              'timestamp_iso8601': _iso8601(plan['timestamp'] as int),
          }),
        );
      }
    }
    return rows.map(_encodeRow).join('\r\n');
  }

  List<Object?> _row(Map<String, Object?> values) {
    return _columns.map((column) => values[column]).toList(growable: false);
  }

  String _iso8601(int milliseconds) {
    return DateTime.fromMillisecondsSinceEpoch(milliseconds).toIso8601String();
  }

  String _encodeRow(List<Object?> row) => row.map(_encodeCell).join(',');

  String _encodeCell(Object? value) {
    if (value == null) return '""';
    var text = value.toString();
    // Quoting alone does not stop spreadsheet apps from executing formulas.
    if (value is String && RegExp(r'^\s*[=+\-@]').hasMatch(text)) {
      text = "'$text";
    }
    return '"${text.replaceAll('"', '""')}"';
  }
}
