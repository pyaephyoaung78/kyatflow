import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/utils/recurrence_schedule.dart';

class RecurringExecutionResult {
  const RecurringExecutionResult({
    required this.rulesExecuted,
    required this.transactionsCreated,
  });

  final int rulesExecuted;
  final int transactionsCreated;
}

/// Materializes recurring rules into normal local transactions at app startup.
///
/// Each rule is processed in the same SQLite transaction as its
/// `last_executed` update. If the app or database operation fails, neither side
/// is committed, making the next startup safe to retry without duplicates.
class RecurringTransactionService {
  factory RecurringTransactionService({
    required DatabaseHelper databaseHelper,
    DateTime Function()? clock,
  }) {
    return RecurringTransactionService._(
      databaseHelper,
      clock ?? databaseHelper.clock,
    );
  }

  RecurringTransactionService._(this._databaseHelper, this._clock);

  static const _maximumCatchUpOccurrences = 1200;

  final DatabaseHelper _databaseHelper;
  final DateTime Function() _clock;

  Future<RecurringExecutionResult> executeDueTransactions() async {
    final database = await _databaseHelper.database;
    final result = await database.transaction(
      (txn) => runDueInTransaction(txn),
    );
    if (result.rulesExecuted > 0) _databaseHelper.notifyFinanceChanged();
    return result;
  }

  // A newly enabled automatic bill and its first postings must commit together.
  Future<RecurringExecutionResult> runDueInTransaction(
    Transaction txn, {
    int? ruleId,
  }) async {
    final now = _clock();
    final rules = await txn.query(
      'recurring_rules',
      where:
          'is_active = 1 AND manual=0 AND next_due <= ?${ruleId == null ? '' : ' AND id=?'}',
      whereArgs: [now.millisecondsSinceEpoch, ?ruleId],
      orderBy: 'next_due ASC, id ASC',
    );
    var rulesExecuted = 0;
    var transactionsCreated = 0;

    for (final rule in rules) {
      final frequency = rule['frequency'] as String;
      final firstDue = DateTime.fromMillisecondsSinceEpoch(
        rule['first_due'] as int,
        isUtc: now.isUtc,
      );
      var occurrence = DateTime.fromMillisecondsSinceEpoch(
        rule['next_due'] as int,
        isUtc: now.isUtc,
      );
      DateTime? latestExecution;
      var ruleTransactionCount = 0;

      while (!occurrence.isAfter(now)) {
        if (ruleTransactionCount >= _maximumCatchUpOccurrences) {
          throw StateError(
            'Recurring rule ${rule['id']} has more than '
            '$_maximumCatchUpOccurrences missed occurrences.',
          );
        }
        // Restoring a newer backup may already have supplied this occurrence.
        final uuid = const Uuid().v5(
          rule['uuid'] as String,
          occurrence.millisecondsSinceEpoch.toString(),
        );
        final existing = await txn.query(
          'transactions',
          columns: ['id'],
          where: 'uuid = ?',
          whereArgs: [uuid],
        );
        if (existing.isEmpty) {
          await txn.insert('transactions', {
            'uuid': uuid,
            'amount_minor': ruleTransactionCount == 0
                ? rule['next_amount_minor'] ?? rule['amount_minor']
                : rule['amount_minor'],
            'type': rule['type'],
            'wallet_id': rule['wallet_id'],
            'category_id': rule['category_id'],
            'timestamp': occurrence.millisecondsSinceEpoch,
            'note': _transactionNote(rule),
          });
          transactionsCreated++;
        }
        latestExecution = occurrence;
        ruleTransactionCount++;
        occurrence = RecurrenceSchedule.nextOccurrence(
          occurrence,
          frequency,
          anchor: firstDue,
        );
        if (rule['once_only'] == 1) break;
      }

      if (ruleTransactionCount > 0) {
        await txn.update(
          'recurring_rules',
          {
            'next_amount_minor': null,
            if (rule['once_only'] == 1) 'is_active': 0,
            'last_executed': latestExecution!.millisecondsSinceEpoch,
            'next_due': occurrence.millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [rule['id']],
        );
        rulesExecuted++;
      }
    }

    return RecurringExecutionResult(
      rulesExecuted: rulesExecuted,
      transactionsCreated: transactionsCreated,
    );
  }

  String _transactionNote(Map<String, Object?> rule) {
    final note = (rule['note'] as String?)?.trim();
    return note == null || note.isEmpty
        ? 'Recurring: ${rule['name']}'
        : 'Recurring: ${rule['name']} · $note';
  }
}
