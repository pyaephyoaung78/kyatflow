import 'dart:math' as math;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/database_helper.dart';
import '../../core/utils/money.dart';
import '../../core/utils/recurrence_schedule.dart';
import '../recurring/data/services/recurring_transaction_service.dart';

typedef RowData = Map<String, Object?>;
DateTime dateOf(Object? value) =>
    DateTime.fromMillisecondsSinceEpoch(value as int);
DateTime dayOf(DateTime value) => DateTime(value.year, value.month, value.day);
DateTime monthOf(DateTime value, [int offset = 0]) =>
    DateTime(value.year, value.month + offset);
int _sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);

class Bill {
  Bill(RowData row)
    : localId = row['id'] as int,
      id = row['uuid'] as String,
      name = row['name'] as String,
      wallet = row['wallet_name'] as String,
      walletId = row['wallet_id'] as String,
      category = row['category_id'] as int,
      amount = row['amount_minor'] as int,
      overrideAmount = row['next_amount_minor'] as int?,
      frequency = row['frequency'] as String,
      due = dateOf(row['next_due']),
      anchor = dateOf(row['first_due']),
      manual = row['manual'] == 1,
      once = row['once_only'] == 1,
      reminder = row['reminder_days'] as int?;
  final String id, name, wallet, walletId, frequency;
  final int localId, category, amount;
  final int? reminder, overrideAmount;
  final DateTime due, anchor;
  final bool manual, once;
  int get nextAmount => overrideAmount ?? amount;
  DateTime next(DateTime current) =>
      RecurrenceSchedule.nextOccurrence(current, frequency, anchor: anchor);
  // End is an exclusive local day boundary. Count calendar dates rather
  // than elapsed hours so a long overdue rule stays cheap across DST.
  int countBefore(DateTime end) {
    if (!due.isBefore(end)) return 0;
    if (once) return 1;
    final last = DateTime(end.year, end.month, end.day - 1);
    if (frequency == 'daily' || frequency == 'weekly') {
      final days = DateTime.utc(
        last.year,
        last.month,
        last.day,
      ).difference(DateTime.utc(due.year, due.month, due.day)).inDays;
      return 1 + days ~/ (frequency == 'weekly' ? 7 : 1);
    }
    final yearly = frequency == 'yearly';
    final periods = yearly
        ? last.year - due.year
        : (last.year - due.year) * 12 + last.month - due.month;
    if (periods == 0) return 1;
    final month = yearly ? anchor.month : last.month;
    final day = math.min(anchor.day, DateTime(last.year, month + 1, 0).day);
    return periods + (DateTime(last.year, month, day).isBefore(end) ? 1 : 0);
  }

  int totalBefore(DateTime end) {
    final count = countBefore(end);
    return count == 0 ? 0 : nextAmount + (count - 1) * amount;
  }

  String occurrenceId(DateTime date) =>
      const Uuid().v5(id, date.millisecondsSinceEpoch.toString());
}

class Goal {
  Goal(RowData row)
    : id = row['uuid'] as String,
      name = row['name'] as String,
      icon = row['icon'] as String,
      walletId = row['wallet_id'] as String,
      wallet = row['wallet_name'] as String,
      target = row['target_minor'] as int,
      saved = row['saved'] as int,
      deadline = row['deadline'] == null ? null : dateOf(row['deadline']);
  final String id, name, icon, wallet, walletId;
  final int saved, target;
  final DateTime? deadline;
  int get remaining => math.max(0, target - saved);
  int? monthly(DateTime now) {
    final end = deadline;
    if (end == null) return null;
    final months = math.max(
      1,
      12 * (end.year - now.year) + end.month - now.month + 1,
    );
    return (remaining + months - 1) ~/ months;
  }
}

class BudgetLine {
  BudgetLine(
    this.category,
    this.name,
    this.limit,
    this.alert, {
    this.unused = 0,
    this.carried = 0,
  });
  final int category, limit, unused, carried;
  final String name;
  final double alert;
  BudgetLine withLimit(int amount, {int carried = 0}) =>
      BudgetLine(category, name, amount, alert, carried: carried);
}

class MonthReport {
  MonthReport(
    this.month,
    this.income,
    this.spent,
    this.expected,
    this.committed,
    this.days,
    this.categories,
    this.budgets,
  );
  final DateTime month;
  final int income, spent, expected, committed, days;
  final Map<String, int> categories;
  final Map<int, ({String name, int limit, int spent})> budgets;
  int get length => DateTime(month.year, month.month + 1, 0).day;
  int pace(int total) => (total * length + days ~/ 2) ~/ days;
  // Commitments are a floor. Adding them to the extrapolation would double
  // count bills already represented in the daily pace.
  int get forecast => math.max(spent + committed, pace(spent));
  int get planned => _sum(budgets.values.map((b) => b.limit));
  int get remaining =>
      _sum(budgets.values.map((b) => math.max(0, b.limit - b.spent)));
}

class Planning {
  Planning(this.db);
  final DatabaseHelper db;

  Future<List<Bill>> bills() async => [
    for (final r in await (await db.database).rawQuery("""
    SELECT r.*,w.name wallet_name FROM recurring_rules r JOIN wallets w ON w.id=r.wallet_id
    WHERE r.type='expense' AND r.is_active=1 ORDER BY r.next_due,r.id"""))
      Bill(r),
  ];

  Future<void> addBill({
    required String name,
    required int category,
    required String wallet,
    required double amount,
    required DateTime due,
    required String frequency,
    required bool manual,
    int? reminder,
  }) async {
    await (await db.database).transaction((txn) async {
      final id = await db.insertRecurringRule(
        executor: txn,
        name: name,
        amount: amount,
        categoryId: category,
        type: 'expense',
        walletId: wallet,
        firstDue: dayOf(due),
        frequency: frequency == 'once' ? 'monthly' : frequency,
        onceOnly: frequency == 'once',
        manual: manual,
        reminderDays: reminder,
      );
      if (!manual) {
        await RecurringTransactionService(
          databaseHelper: db,
        ).runDueInTransaction(txn, ruleId: id);
      }
    });
    db.notifyFinanceChanged();
  }

  Future<void> _update(Transaction txn, Bill bill, RowData changes) async {
    final changed = await txn.update(
      'recurring_rules',
      changes,
      where:
          "uuid=? AND next_due=? AND is_active=1 AND type='expense' AND wallet_id=? AND category_id=? AND amount_minor=? AND COALESCE(next_amount_minor,0)=? AND manual=? AND first_due=? AND frequency=? AND id=?",
      whereArgs: [
        bill.id,
        bill.due.millisecondsSinceEpoch,
        bill.walletId,
        bill.category,
        bill.amount,
        bill.overrideAmount ?? 0,
        bill.manual ? 1 : 0,
        bill.anchor.millisecondsSinceEpoch,
        bill.frequency,
        bill.localId,
      ],
    );
    if (changed != 1) throw StateError('Bill changed');
  }

  Future<void> configure(
    Bill bill, {
    required bool manual,
    int? reminder,
    int? nextAmount,
    bool end = false,
  }) async {
    if (nextAmount != null &&
        (nextAmount <= 0 || nextAmount > Money.maxMinor)) {
      throw ArgumentError('Amount');
    }
    await (await db.database).transaction((txn) async {
      await _update(txn, bill, {
        'manual': manual ? 1 : 0,
        'reminder_days': reminder,
        'next_amount_minor': nextAmount,
        if (end) 'is_active': 0,
      });
      if (!manual && !end) {
        await RecurringTransactionService(
          databaseHelper: db,
        ).runDueInTransaction(txn, ruleId: bill.localId);
      }
    });
    db.notifyFinanceChanged();
  }

  /// Check for a similar recent expense and advance the cursor together with
  /// the payment. A second tap cannot advance a different occurrence.
  Future<void> resolve(
    Bill bill, {
    int? payment,
    bool allowSimilar = false,
  }) async {
    if (payment != null && (payment <= 0 || payment > Money.maxMinor)) {
      throw ArgumentError('Amount');
    }
    await (await db.database).transaction((txn) async {
      final now = db.clock();
      await _update(txn, bill, {
        'next_due': bill.next(bill.due).millisecondsSinceEpoch,
        'next_amount_minor': null,
        if (payment != null) 'last_executed': bill.due.millisecondsSinceEpoch,
        if (bill.once) 'is_active': 0,
      });
      if (payment == null) return;
      final uuid = bill.occurrenceId(bill.due);
      if ((await txn.query(
        'transactions',
        where: 'uuid=?',
        whereArgs: [uuid],
      )).isNotEmpty) {
        return;
      }
      if (!allowSimilar) {
        final matches = await txn.query(
          'transactions',
          where:
              "type='expense' AND category_id=? AND wallet_id=? AND amount_minor=? AND timestamp BETWEEN ? AND ?",
          whereArgs: [
            bill.category,
            bill.walletId,
            payment,
            now.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
            now.millisecondsSinceEpoch,
          ],
          orderBy: 'timestamp DESC',
          limit: 1,
        );
        if (matches.isNotEmpty) {
          throw SimilarPayment(dateOf(matches.first['timestamp']));
        }
      }
      await txn.insert('transactions', {
        'uuid': uuid,
        'type': 'expense',
        'wallet_id': bill.walletId,
        'category_id': bill.category,
        'amount_minor': payment,
        'timestamp': now.millisecondsSinceEpoch,
        'note': bill.name,
      });
    });
    db.notifyFinanceChanged();
  }

  Future<List<Goal>> goals() async => [
    for (final row in await (await db.database).rawQuery('''
    SELECT g.*, w.name wallet_name,COALESCE(SUM(e.amount_minor),0) saved
    FROM goals g JOIN wallets w ON w.id=g.wallet_id LEFT JOIN goal_entries e ON e.goal_id=g.uuid
    GROUP BY g.uuid ORDER BY g.rowid'''))
      Goal(row),
  ];

  Future<String> saveGoal({
    String? id,
    required String name,
    required String wallet,
    required String icon,
    required double target,
    DateTime? deadline,
  }) async {
    final key = id ?? const Uuid().v4();
    final values = {
      'name': name.trim(),
      'icon': icon,
      'target_minor': Money.positiveMinor(target),
      'deadline': deadline?.millisecondsSinceEpoch,
    };
    final conn = await db.database;
    if (id == null) {
      await conn.insert('goals', {'uuid': key, 'wallet_id': wallet, ...values});
    } else {
      await conn.update('goals', values, where: 'uuid=?', whereArgs: [id]);
    }
    db.notifyFinanceChanged();
    return key;
  }

  Future<List<RowData>> history(String goal) async => (await db.database).query(
    'goal_entries',
    where: 'goal_id=?',
    whereArgs: [goal],
    orderBy: 'timestamp DESC,rowid DESC',
  );

  Future<int> allocate(Goal goal, int delta) async {
    if (delta == 0 || delta.abs() > Money.maxMinor) {
      throw ArgumentError('Amount');
    }
    final result = await (await db.database).transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT w.opening_minor+COALESCE((SELECT SUM(delta) FROM wallet_postings WHERE wallet_id=w.id AND timestamp<=?),0)
          -COALESCE(SUM(e.amount_minor),0) free,
          COALESCE(SUM(CASE WHEN g.uuid=? THEN e.amount_minor ELSE 0 END),0) saved
        FROM wallets w JOIN goals g ON g.wallet_id=w.id LEFT JOIN goal_entries e ON e.goal_id=g.uuid
        WHERE w.id=? GROUP BY w.id''',
        [db.clock().millisecondsSinceEpoch, goal.id, goal.walletId],
      );
      final saved = rows.single['saved'] as int;
      if (delta > 0 && delta > (rows.single['free'] as int)) {
        throw StateError('Insufficient unallocated funds');
      }
      if (saved + delta < 0 || saved + delta > Money.maxMinor) {
        throw StateError('Invalid withdrawal');
      }
      await txn.insert('goal_entries', {
        'uuid': const Uuid().v4(),
        'goal_id': goal.id,
        'amount_minor': delta,
        'timestamp': db.clock().millisecondsSinceEpoch,
      });
      return saved + delta;
    });
    db.notifyFinanceChanged();
    return result;
  }

  Future<List<RowData>> templates() async => (await db.database).rawQuery(
    'SELECT template_id,name FROM template_lines GROUP BY template_id ORDER BY name',
  );
  Future<void> saveTemplate(DateTime month, String name) async {
    final count = await (await db.database).rawUpdate(
      '''INSERT INTO template_lines(template_id,name,category_id,amount_limit_minor,alert_percentage)
      SELECT ?,?,b.category_id,b.amount_limit_minor-b.carried_minor,b.alert_percentage FROM budgets b JOIN categories c ON c.id=b.category_id
      WHERE b.year=? AND b.month=? AND c.is_archived=0''',
      [const Uuid().v4(), name.trim(), month.year, month.month],
    );
    if (count == 0) throw StateError('Empty template');
    db.notifyFinanceChanged();
  }

  Future<void> deleteTemplate(String id) async {
    await (await db.database).delete(
      'template_lines',
      where: 'template_id=?',
      whereArgs: [id],
    );
    db.notifyFinanceChanged();
  }

  Future<List<BudgetLine>> preview(DateTime month, {String? template}) async {
    final previous = monthOf(month, -1);
    final conn = await db.database;
    final source = template == null
        ? await db.getBudgetProgress(year: previous.year, month: previous.month)
        : await conn.rawQuery(
            'SELECT t.*,c.name category_name FROM template_lines t JOIN categories c ON c.id=t.category_id WHERE template_id=?',
            [template],
          );
    final available = (await conn.rawQuery(
      """SELECT id FROM categories WHERE is_archived=0 AND type='expense' AND id NOT IN
      (SELECT category_id FROM budgets WHERE month=? AND year=?)""",
      [month.month, month.year],
    )).map((r) => r['id']).toSet();
    return [
      for (final row in source)
        if (available.contains(row['category_id']))
          BudgetLine(
            row['category_id'] as int,
            row['category_name'] as String,
            (row['amount_limit_minor'] as int) -
                (row['carried_minor'] as int? ?? 0),
            (row['alert_percentage'] as num).toDouble(),
            unused: template == null && !monthOf(month).isAfter(db.clock())
                ? math.max(
                    0,
                    (row['amount_limit_minor'] as int) -
                        (row['spent_minor'] as int),
                  )
                : 0,
          ),
    ];
  }

  Future<void> apply(DateTime month, List<BudgetLine> lines) async {
    await (await db.database).transaction((txn) async {
      for (final line in lines) {
        if (line.limit <= 0 || line.limit > Money.maxMinor) {
          throw ArgumentError('Amount');
        }
        final count = await txn.rawUpdate(
          """INSERT INTO budgets(category_id,month,year,amount_limit_minor,alert_percentage,carried_minor)
          SELECT id,?,?,?,?,? FROM categories WHERE id=? AND is_archived=0 AND type='expense'""",
          [
            month.month,
            month.year,
            line.limit,
            line.alert,
            line.carried,
            line.category,
          ],
        );
        if (count != 1) throw StateError('Category unavailable');
      }
    });
    db.notifyFinanceChanged();
  }

  Future<MonthReport> report(DateTime period) async {
    final now = db.clock(), start = monthOf(period), end = monthOf(period, 1);
    if (start.isAfter(now)) throw ArgumentError('Future period');
    final current = now.isBefore(end);
    final conn = await db.database;
    return conn.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''SELECT t.type,c.name,SUM(t.amount_minor) total,t.timestamp>? pending
        FROM financial_entries t JOIN categories c ON c.id=t.category_id WHERE t.timestamp>=? AND t.timestamp<?
        GROUP BY t.type,c.name,pending''',
        [
          now.millisecondsSinceEpoch,
          start.millisecondsSinceEpoch,
          end.millisecondsSinceEpoch,
        ],
      );
      int income = 0, spent = 0, expected = 0, committed = 0;
      final categories = <String, int>{};
      for (final row in rows) {
        final total = row['total'] as int;
        if (row['pending'] == 1) {
          if (row['type'] == 'income') {
            expected += total;
          } else {
            committed += total;
          }
        } else if (row['type'] == 'income') {
          income += total;
        } else {
          categories[row['name'] as String] = total;
          spent += total;
        }
      }
      if (current) {
        for (final r in await txn.rawQuery(
          "SELECT r.*,w.name wallet_name FROM recurring_rules r JOIN wallets w ON w.id=r.wallet_id WHERE is_active=1 AND next_due<?",
          [end.millisecondsSinceEpoch],
        )) {
          final rule = Bill(r);
          final amount = rule.totalBefore(end);
          if (r['type'] == 'income') {
            expected += amount;
          } else {
            committed += amount;
          }
        }
      }
      final budgets = await txn.rawQuery(
        """SELECT c.id,c.name,b.amount_limit_minor,COALESCE(SUM(t.amount_minor),0) spent FROM budgets b
        JOIN categories c ON c.id=b.category_id LEFT JOIN financial_entries t ON t.category_id=c.id AND t.type='expense' AND t.timestamp>=? AND t.timestamp<? AND t.timestamp<=?
        WHERE b.year=? AND b.month=? GROUP BY c.id""",
        [
          start.millisecondsSinceEpoch,
          end.millisecondsSinceEpoch,
          now.millisecondsSinceEpoch,
          start.year,
          start.month,
        ],
      );
      return MonthReport(
        start,
        income,
        spent,
        expected,
        committed,
        current ? now.day : DateTime(end.year, end.month, 0).day,
        categories,
        {
          for (final b in budgets)
            b['id'] as int: (
              name: b['name'] as String,
              limit: b['amount_limit_minor'] as int,
              spent: b['spent'] as int,
            ),
        },
      );
    });
  }
}

class SimilarPayment implements Exception {
  const SimilarPayment(this.date);
  final DateTime date;
}
