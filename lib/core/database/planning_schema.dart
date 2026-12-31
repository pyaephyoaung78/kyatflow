part of 'database_helper.dart';

const planningTables = ['goals', 'goal_entries', 'template_lines'];

void _createPlanningSchema(Batch batch) {
  batch.execute(
    '''ALTER TABLE budgets ADD COLUMN carried_minor INTEGER NOT NULL DEFAULT 0
    CHECK(carried_minor>=0 AND carried_minor<amount_limit_minor)''',
  );
  for (final column in [
    'manual INTEGER NOT NULL DEFAULT 0 CHECK(manual IN (0,1))',
    'once_only INTEGER NOT NULL DEFAULT 0 CHECK(once_only IN (0,1))',
    'reminder_days INTEGER CHECK(reminder_days IN (0,1,3,7))',
    'next_amount_minor INTEGER CHECK(next_amount_minor>0)',
  ]) {
    batch.execute('ALTER TABLE recurring_rules ADD COLUMN $column');
  }
  batch.execute('''CREATE TABLE goals(
    uuid TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0),
    icon TEXT NOT NULL, target_minor INTEGER NOT NULL CHECK(target_minor>0),
    wallet_id TEXT NOT NULL REFERENCES wallets(id), deadline INTEGER)''');
  batch.execute(
    '''CREATE TABLE goal_entries(
    uuid TEXT PRIMARY KEY NOT NULL, goal_id TEXT NOT NULL REFERENCES goals(uuid),
    amount_minor INTEGER NOT NULL CHECK(amount_minor!=0), timestamp INTEGER NOT NULL)''',
  );
  batch.execute('CREATE INDEX goal_history ON goal_entries(goal_id,timestamp)');
  batch.execute('''CREATE TABLE template_lines(
    template_id TEXT NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0),
    category_id INTEGER NOT NULL,
    category_type TEXT NOT NULL DEFAULT 'expense' CHECK(category_type='expense'),
    amount_limit_minor INTEGER NOT NULL CHECK(amount_limit_minor>0),
    alert_percentage REAL NOT NULL CHECK(alert_percentage>0 AND alert_percentage<=100),
    FOREIGN KEY(category_id,category_type) REFERENCES categories(id,type),
    PRIMARY KEY(template_id,category_id))''');
}

Future<int> _restorePlans(
  Transaction txn,
  DatabaseBackupSnapshot snapshot, {
  Map<int, int>? categoryIds,
}) async {
  var added = 0;
  for (final table in planningTables) {
    final key = table == 'template_lines' ? 'template_id' : 'uuid';
    final local = (await txn.query(
      table,
      columns: [key],
    )).map((r) => r[key]).toSet();
    for (final row in snapshot.plans[table] ?? const <Map<String, Object?>>[]) {
      if (local.contains(row[key])) continue;
      await txn.insert(table, {
        ...row,
        if (table == 'template_lines' && categoryIds != null)
          'category_id': categoryIds[row['category_id']]!,
      });
      added++;
    }
  }
  // Merging independent withdrawals must never leave a negative reservation.
  final invalid = await txn.rawQuery(
    'SELECT goal_id FROM goal_entries GROUP BY goal_id HAVING SUM(amount_minor)<0 OR SUM(amount_minor)>? LIMIT 1',
    [Money.maxMinor],
  );
  if (invalid.isNotEmpty) throw StateError('Conflicting savings withdrawals');
  return added;
}

/// A newer backup can bring in a payment for a schedule already present
/// locally. Honor local schedule edits and advance only proven payments.
Future<void> _advanceImportedPayments(
  Transaction txn,
  DatabaseBackupSnapshot snapshot,
) async {
  final imported = snapshot.transactions
      .map((row) => row['uuid'])
      .whereType<String>()
      .toSet();
  if (imported.isEmpty) return;
  for (final rule in await txn.query(
    'recurring_rules',
    where: "is_active=1 AND type='expense'",
  )) {
    final id = rule['uuid'] as String;
    final anchor = DateTime.fromMillisecondsSinceEpoch(
      rule['first_due'] as int,
    );
    var due = DateTime.fromMillisecondsSinceEpoch(rule['next_due'] as int);
    DateTime? paid;
    while (imported.contains(
      const Uuid().v5(id, due.millisecondsSinceEpoch.toString()),
    )) {
      paid = due;
      due = RecurrenceSchedule.nextOccurrence(
        due,
        rule['frequency'] as String,
        anchor: anchor,
      );
      if (rule['once_only'] == 1) break;
    }
    if (paid != null) {
      await txn.update(
        'recurring_rules',
        {
          'last_executed': paid.millisecondsSinceEpoch,
          'next_due': due.millisecondsSinceEpoch,
          'next_amount_minor': null,
          if (rule['once_only'] == 1) 'is_active': 0,
        },
        where: 'uuid=?',
        whereArgs: [id],
      );
    }
  }
}
