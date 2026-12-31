import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../utils/money.dart';
import '../utils/recurrence_schedule.dart';

part 'wallets.dart';
part 'planning_schema.dart';

/// Owns KyatFlow's local SQLite connection and persistence operations.
///
/// Types are `income` or `expense`. Icons are stable string keys, colors are
/// integer ARGB values, and timestamps are milliseconds since the Unix epoch.
/// Returned rows belong in the data layer; map them to domain entities there.
class DatabaseHelper {
  DatabaseHelper._() : clock = DateTime.now;

  static final DatabaseHelper instance = DatabaseHelper._();
  static const databaseName = 'kyatflow.db';
  static const databaseVersion = 8;
  final DateTime Function() clock;

  // Recurrence and time changes bypass normal repository write methods.
  final _financeChanges = StreamController<void>.broadcast(sync: true);
  Stream<void> get financeChanges => _financeChanges.stream;
  void notifyFinanceChanged() => _financeChanges.add(null);

  DatabaseFactory? _factory;
  String? _path;
  Future<Database>? _opening;

  /// Allows tests to exercise the real schema in an isolated SQLite database.
  @visibleForTesting
  DatabaseHelper.forTesting({
    required DatabaseFactory databaseFactory,
    required String databasePath,
    this.clock = DateTime.now,
  }) : _factory = databaseFactory,
       _path = databasePath;

  /// Concurrent callers share the same pending open operation.
  Future<Database> get database async {
    final opening = _opening ??= _open();
    try {
      return await opening;
    } catch (_) {
      if (identical(_opening, opening)) _opening = null;
      rethrow;
    }
  }

  Future<void> initialize() async {
    await database;
  }

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final path =
        _path ?? p.join(await factory.getDatabasesPath(), databaseName);
    return await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: databaseVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
  }

  // sqflite already wraps onCreate in a transaction.
  Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        icon TEXT NOT NULL CHECK (length(trim(icon)) > 0),
        color INTEGER NOT NULL CHECK (color BETWEEN 0 AND 4294967295),
        type TEXT NOT NULL CHECK (type IN ('income', 'expense')),
        is_archived INTEGER NOT NULL DEFAULT 0
          CHECK (is_archived IN (0, 1)),
        UNIQUE (id, type)
      )
    ''');
    // The composite foreign key also prevents assigning an expense to an
    // income category, or changing the type of a category already in use.
    batch.execute('''
      CREATE INDEX idx_categories_type_name ON categories (type, name, id)
    ''');
    batch.execute('''
      CREATE INDEX idx_categories_archived_type_name
      ON categories (is_archived, type, name, id)
    ''');
    _createMoneyTables(batch);
    _createPlanningSchema(batch);
    await batch.commit(noResult: true);
    await _seedDefaultCategories(db);
  }

  Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) await _seedDefaultCategories(db);
    if (oldVersion < 4) {
      await db.execute('''
        ALTER TABLE categories
        ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0
          CHECK (is_archived IN (0, 1))
      ''');
      await db.execute('''
        CREATE INDEX idx_categories_archived_type_name
        ON categories (is_archived, type, name, id)
      ''');
    }
    if (oldVersion >= 3 && oldVersion < 5) {
      final columns = (await db.rawQuery(
        'PRAGMA table_info(recurring_rules)',
      )).map((row) => row['name'] as String).toSet();
      if (!columns.contains('first_due')) {
        await db.execute(
          'ALTER TABLE recurring_rules '
          'ADD COLUMN first_due INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!columns.contains('next_due')) {
        await db.execute(
          'ALTER TABLE recurring_rules '
          'ADD COLUMN next_due INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!columns.contains('is_active')) {
        await db.execute(
          'ALTER TABLE recurring_rules '
          'ADD COLUMN is_active INTEGER NOT NULL DEFAULT 1 '
          'CHECK (is_active IN (0, 1))',
        );
      }
      if (!columns.contains('note')) {
        await db.execute('ALTER TABLE recurring_rules ADD COLUMN note TEXT');
      }
      final now = DateTime.now();
      final rules = await db.query(
        'recurring_rules',
        where: 'first_due = 0 OR next_due = 0',
      );
      for (final rule in rules) {
        final lastMilliseconds = rule['last_executed'] as int?;
        final firstDue = lastMilliseconds == null
            ? now
            : DateTime.fromMillisecondsSinceEpoch(
                lastMilliseconds,
                isUtc: now.isUtc,
              );
        final nextDue = lastMilliseconds == null
            ? firstDue
            : RecurrenceSchedule.nextOccurrence(
                firstDue,
                rule['frequency'] as String,
                anchor: firstDue,
              );
        await db.update(
          'recurring_rules',
          {
            'first_due': firstDue.millisecondsSinceEpoch,
            'next_due': nextDue.millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [rule['id']],
        );
      }
    }
    if (oldVersion < 7) await _migrateMoneyTables(db, oldVersion);
    if (oldVersion < 8) {
      final batch = db.batch();
      _createPlanningSchema(batch);
      await batch.commit(noResult: true);
    }
  }

  // sqflite wraps the complete migration in a transaction. Build the replacement
  // tables with the same constraints and indexes as a fresh installation.
  Future<void> _migrateMoneyTables(Database db, int oldVersion) async {
    final tables = [
      'transactions',
      if (oldVersion >= 3) ...['budgets', 'recurring_rules'],
    ];
    final previousSequences = await db.query('sqlite_sequence');
    final schema = db.batch();
    for (final table in tables) {
      schema.execute('ALTER TABLE $table RENAME TO legacy_$table');
    }
    for (final index in [
      'idx_transactions_timestamp',
      'idx_transactions_type_timestamp',
      'idx_transactions_category_timestamp',
      'idx_budgets_year_month_category',
      'idx_recurring_rules_last_executed',
      'idx_recurring_rules_category',
      'idx_recurring_rules_active_next_due',
    ]) {
      schema.execute('DROP INDEX IF EXISTS $index');
    }
    _createMoneyTables(schema);
    await schema.commit(noResult: true);
    for (final table in tables) {
      int lastId = 0;
      while (true) {
        final rows = await db.query(
          'legacy_$table',
          where: 'id > ?',
          whereArgs: [lastId],
          orderBy: 'id',
          limit: 500,
        );
        if (rows.isEmpty) break;
        final batch = db.batch();
        for (final row in rows) {
          batch.insert(table, oldVersion < 6 ? _toStorage(row) : row);
        }
        await batch.commit(noResult: true);
        lastId = rows.last['id'] as int;
      }
      await db.execute('DROP TABLE legacy_$table');
      // Never reuse a deleted local ID, even if the table was emptied.
      for (final sequence in previousSequences.where(
        (s) => s['name'] == table,
      )) {
        await db.delete(
          'sqlite_sequence',
          where: 'name = ?',
          whereArgs: [table],
        );
        await db.insert('sqlite_sequence', sequence);
      }
    }
  }

  static Map<String, Object?> _toStorage(
    Map<String, Object?> row, {
    bool creating = true,
  }) {
    final values = Map<String, Object?>.of(row);
    final isBudget = row.containsKey('amount_limit');
    final key = isBudget ? 'amount_limit' : 'amount';
    values['${key}_minor'] = Money.positiveMinor(values.remove(key) as num);
    if (creating && !isBudget) values['uuid'] ??= const Uuid().v4();
    return values;
  }

  static Map<String, Object?> _fromStorage(Map<String, Object?> row) {
    final values = Map<String, Object?>.of(row);
    final key = row.containsKey('amount_limit_minor')
        ? 'amount_limit'
        : 'amount';
    values[key] = (values.remove('${key}_minor') as int) / 100;
    return values;
  }

  void _createMoneyTables(Batch batch) {
    batch.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE,
        wallet_id TEXT NOT NULL DEFAULT 'cash' REFERENCES wallets(id),
        amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor) = 'integer' AND amount_minor > 0),
        type TEXT NOT NULL CHECK (type IN ('income', 'expense')),
        category_id INTEGER NOT NULL,
        timestamp INTEGER NOT NULL,
        note TEXT,
        FOREIGN KEY (category_id, type) REFERENCES categories (id, type)
          ON UPDATE RESTRICT ON DELETE RESTRICT
      )
    ''');
    batch.execute('''
      CREATE INDEX idx_transactions_timestamp
      ON transactions (timestamp DESC, id DESC)
    ''');
    batch.execute('''
      CREATE INDEX idx_transactions_type_timestamp
      ON transactions (type, timestamp DESC, id DESC)
    ''');
    batch.execute('''
      CREATE INDEX idx_transactions_category_timestamp
      ON transactions (category_id, timestamp DESC, id DESC)
    ''');
    batch.execute('''
      CREATE TABLE budgets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id INTEGER NOT NULL,
        amount_limit_minor INTEGER NOT NULL CHECK (typeof(amount_limit_minor) = 'integer' AND amount_limit_minor > 0),
        month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
        year INTEGER NOT NULL CHECK (year BETWEEN 1 AND 9999),
        alert_percentage REAL NOT NULL DEFAULT 80
          CHECK (alert_percentage > 0 AND alert_percentage <= 100),
        FOREIGN KEY (category_id) REFERENCES categories (id)
          ON UPDATE RESTRICT ON DELETE RESTRICT,
        UNIQUE (category_id, month, year)
      )
    ''');
    batch.execute('''
      CREATE INDEX idx_budgets_year_month_category
      ON budgets (year, month, category_id)
    ''');
    batch.execute('''
      CREATE TABLE recurring_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        uuid TEXT NOT NULL UNIQUE,
        wallet_id TEXT NOT NULL DEFAULT 'cash' REFERENCES wallets(id),
        amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor) = 'integer' AND amount_minor > 0),
        category_id INTEGER NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('income', 'expense')),
        frequency TEXT NOT NULL
          CHECK (frequency IN ('daily', 'weekly', 'monthly', 'yearly')),
        first_due INTEGER NOT NULL,
        next_due INTEGER NOT NULL,
        last_executed INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1
          CHECK (is_active IN (0, 1)),
        note TEXT,
        FOREIGN KEY (category_id, type) REFERENCES categories (id, type)
          ON UPDATE RESTRICT ON DELETE RESTRICT
      )
    ''');
    batch.execute('''
      CREATE INDEX idx_recurring_rules_last_executed
      ON recurring_rules (last_executed, id)
    ''');
    batch.execute('''
      CREATE INDEX idx_recurring_rules_category
      ON recurring_rules (category_id, id)
    ''');
    batch.execute('''
      CREATE INDEX idx_recurring_rules_active_next_due
      ON recurring_rules (is_active, next_due, id)
    ''');
    _createWalletSchema(batch);
  }

  Future<void> _seedDefaultCategories(DatabaseExecutor db) async {
    final count = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM categories'),
    );
    if ((count ?? 0) > 0) return;

    final batch = db.batch();
    for (final category in _defaultCategories) {
      batch.insert('categories', category);
    }
    await batch.commit(noResult: true);
  }

  Future<int> insertCategory({
    required String name,
    required String icon,
    required int color,
    required String type,
  }) async {
    final values = _categoryValues(name, icon, color, type);
    return (await database).insert('categories', values);
  }

  Future<Map<String, Object?>?> getCategory(int id) async {
    final rows = await (await database).query(
      'categories',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> getCategories({
    String? type,
    bool includeArchived = false,
  }) async {
    if (type != null) _validateType(type);
    final clauses = <String>[];
    final arguments = <Object?>[];
    if (!includeArchived) clauses.add('is_archived = 0');
    if (type != null) {
      clauses.add('type = ?');
      arguments.add(type);
    }
    return (await database).query(
      'categories',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: arguments.isEmpty ? null : arguments,
      orderBy: 'is_archived ASC, name ASC, id ASC',
    );
  }

  /// Replaces editable fields and returns the number of affected rows (0 or 1).
  Future<int> updateCategory({
    required int id,
    required String name,
    required String icon,
    required int color,
    required String type,
  }) async {
    final values = _categoryValues(name, icon, color, type);
    return (await database).update(
      'categories',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Throws [DatabaseException] when transactions still reference the category.
  Future<int> deleteCategory(int id) async {
    return (await database).delete(
      'categories',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> setCategoryArchived(int id, {required bool archived}) async {
    return (await database).update(
      'categories',
      {'is_archived': archived ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> insertTransaction({
    required double amount,
    required String type,
    required int categoryId,
    required DateTime timestamp,
    String? note,
    String? walletId,
  }) async {
    final values = _transactionValues(
      amount,
      type,
      categoryId,
      timestamp,
      note,
    );
    if (walletId != null) values['wallet_id'] = walletId;
    return (await database).insert('transactions', _toStorage(values));
  }

  Future<Map<String, Object?>?> getTransaction(int id) async {
    final rows = await (await database).query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromStorage(rows.first);
  }

  /// Returns newest rows first, with stable ordering for equal timestamps.
  ///
  /// Date bounds are inclusive start, exclusive end. Pass the first day of this
  /// month and next month to query a whole calendar month.
  /// Omitting [limit] returns all matches; [offset] supports paginated screens.
  Future<List<Map<String, Object?>>> getTransactions({
    String? type,
    int? categoryId,
    DateTime? start,
    DateTime? end,
    int? limit,
    int offset = 0,
  }) async {
    if (type != null) _validateType(type);
    if (limit != null && limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive');
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    if (start != null && end != null && !start.isBefore(end)) {
      throw ArgumentError('start must be earlier than end');
    }
    final clauses = <String>[];
    final args = <Object?>[];
    if (type != null) {
      clauses.add('type = ?');
      args.add(type);
    }
    if (categoryId != null) {
      clauses.add('category_id = ?');
      args.add(categoryId);
    }
    if (start != null) {
      clauses.add('timestamp >= ?');
      args.add(start.millisecondsSinceEpoch);
    }
    if (end != null) {
      clauses.add('timestamp < ?');
      args.add(end.millisecondsSinceEpoch);
    }
    final rows = await (await database).query(
      'transactions',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'timestamp DESC, id DESC',
      // SQLite requires LIMIT when using OFFSET; -1 means no upper limit.
      limit: limit ?? (offset > 0 ? -1 : null),
      offset: offset > 0 ? offset : null,
    );
    return rows.map(_fromStorage).toList();
  }

  /// Computes cash-flow totals in SQLite for the half-open [start, end) range.
  ///
  /// A single aggregate query is used so all three values come from the same
  /// database snapshot. `COALESCE` converts an empty period into zero totals.
  Future<Map<String, Object?>> getCashFlowSummary({
    required DateTime start,
    required DateTime end,
  }) async {
    if (!start.isBefore(end)) {
      throw ArgumentError('start must be earlier than end');
    }
    final rows = await (await database).rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount_minor ELSE 0 END), 0) / 100.0
          AS total_income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount_minor ELSE 0 END), 0) / 100.0
          AS total_expense,
        COALESCE(SUM(CASE
          WHEN type = 'income' THEN amount_minor
          WHEN type = 'expense' THEN -amount_minor
          ELSE 0
        END), 0) / 100.0 AS current_balance
      FROM financial_entries
      WHERE timestamp >= ? AND timestamp < ? AND timestamp <= ?
      ''',
      [
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        clock().millisecondsSinceEpoch,
      ],
    );
    return rows.single;
  }

  Future<DateTime?> nextFinancialEvent(DateTime now) async {
    final rows = await (await database).rawQuery('''
      SELECT MIN(due) AS due FROM (
        SELECT MIN(timestamp) AS due FROM transactions WHERE timestamp > ?
        UNION ALL SELECT MIN(timestamp) FROM wallet_events WHERE timestamp > ?
        UNION ALL
        SELECT MIN(next_due) AS due FROM recurring_rules WHERE is_active = 1 AND next_due > ?
      )
    ''', List.filled(3, now.millisecondsSinceEpoch));
    final due = rows.single['due'] as int?;
    return due == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(due, isUtc: now.isUtc);
  }

  /// Returns all-time balance with income and expense totals for [start, end).
  Future<Map<String, Object?>> getDashboardSummary({
    required DateTime start,
    required DateTime end,
  }) async {
    if (!start.isBefore(end)) {
      throw ArgumentError('start must be earlier than end');
    }
    final now = clock().millisecondsSinceEpoch;
    final rows = await (await database).rawQuery(
      '''
      SELECT
        ((SELECT SUM(opening_minor) FROM wallets)
        + (SELECT COALESCE(SUM(amount_minor),0) FROM wallet_events WHERE destination_id IS NULL AND timestamp<=?)
        + COALESCE(SUM(CASE
          WHEN type = 'income' THEN amount_minor
          WHEN type = 'expense' THEN -amount_minor
          ELSE 0
        END), 0)) / 100.0 AS current_balance,
        COALESCE(SUM(CASE
          WHEN type = 'income' AND timestamp >= ? AND timestamp < ?
            THEN amount_minor ELSE 0
        END), 0) / 100.0 AS total_income,
        COALESCE(SUM(CASE
          WHEN type = 'expense' AND timestamp >= ? AND timestamp < ?
            THEN amount_minor ELSE 0
        END), 0) / 100.0 AS total_expense
      FROM financial_entries WHERE timestamp <= ?
      ''',
      [
        now,
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        now,
      ],
    );
    return rows.single;
  }

  /// Returns transaction rows enriched with category presentation metadata.
  Future<List<Map<String, Object?>>> getTransactionDetails({
    String? type,
    int? categoryId,
    DateTime? start,
    DateTime? end,
    int? limit,
    String? search,
    List<String> categoryMatches = const [],
    bool matchCash = false,
  }) async {
    if (type != null) _validateType(type);
    if (limit != null && limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive');
    }
    if (start != null && end != null && !start.isBefore(end)) {
      throw ArgumentError('start must be earlier than end');
    }
    final clauses = <String>[];
    final arguments = <Object?>[];
    if (type != null) {
      clauses.add('t.type = ?');
      arguments.add(type);
    }
    if (categoryId != null) {
      clauses.add('t.category_id = ?');
      arguments.add(categoryId);
    }
    if (start != null) {
      clauses.add('t.timestamp >= ?');
      arguments.add(start.millisecondsSinceEpoch);
    }
    if (end != null) {
      clauses.add('t.timestamp < ?');
      arguments.add(end.millisecondsSinceEpoch);
    }
    if (search != null && search.trim().isNotEmpty) {
      final term = search.trim().toLowerCase();
      final matches = List.filled(categoryMatches.length, '?').join(',');
      clauses.add(
        '''(instr(lower(t.note),?) OR instr(lower(c.name),?) OR instr(lower(w.name),?)
        OR instr(printf('%d.%02d',t.amount_minor/100,t.amount_minor%100),?)
        ${matchCash ? "OR (w.id='cash' AND w.name='Cash')" : ''}
        ${matches.isEmpty ? '' : 'OR c.name IN ($matches)'})''',
      );
      arguments.addAll([
        term,
        term,
        term,
        RegExp(r'^[0-9,]+(?:\.[0-9]+)?$').hasMatch(term) &&
                term.contains(RegExp('[0-9]'))
            ? term.replaceAll(',', '')
            : term,
        ...categoryMatches,
      ]);
    }
    if (limit != null) arguments.add(limit);
    return (await database).rawQuery('''
      SELECT
        t.id,t.wallet_id,w.name AS wallet_name,
        t.amount_minor / 100.0 AS amount,
        t.type,
        t.category_id,
        t.timestamp,
        t.note,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM financial_entries AS t INNER JOIN wallets AS w ON w.id=t.wallet_id
      INNER JOIN categories AS c ON c.id = t.category_id
      ${clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}'}
      ORDER BY t.timestamp DESC, t.id DESC
      ${limit == null ? '' : 'LIMIT ?'}
      ''', arguments);
  }

  /// Groups expense totals by category for the half-open [start, end) range.
  Future<List<Map<String, Object?>>> getExpenseBreakdown({
    required DateTime start,
    required DateTime end,
  }) async {
    if (!start.isBefore(end)) {
      throw ArgumentError('start must be earlier than end');
    }
    return (await database).rawQuery(
      '''
      SELECT
        c.id AS category_id,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color,
        SUM(t.amount_minor) / 100.0 AS total_amount,
        COUNT(t.id) AS transaction_count
      FROM financial_entries AS t
      INNER JOIN categories AS c ON c.id = t.category_id
      WHERE t.type = 'expense' AND t.timestamp >= ? AND t.timestamp < ? AND t.timestamp <= ?
      GROUP BY c.id, c.name, c.icon, c.color
      ORDER BY total_amount DESC, c.name ASC
      ''',
      [
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        clock().millisecondsSinceEpoch,
      ],
    );
  }

  Future<int> insertBudget({
    required int categoryId,
    required double amountLimit,
    required int month,
    required int year,
    double alertPercentage = 80,
  }) async {
    final values = _budgetValues(
      categoryId,
      amountLimit,
      month,
      year,
      alertPercentage,
    );
    return (await database).transaction((txn) async {
      await _requireExpenseCategory(txn, categoryId);
      return txn.insert('budgets', _toStorage(values));
    });
  }

  Future<int> updateBudget({
    required int id,
    required int categoryId,
    required double amountLimit,
    required int month,
    required int year,
    required double alertPercentage,
  }) async {
    final values = _budgetValues(
      categoryId,
      amountLimit,
      month,
      year,
      alertPercentage,
    );
    return (await database).transaction((txn) async {
      await _requireExpenseCategory(txn, categoryId);
      final stored = _toStorage(values);
      final rows = await txn.query('budgets', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) return 0;
      final previous = rows.single;
      if (previous['category_id'] != categoryId ||
          previous['month'] != month ||
          previous['year'] != year ||
          (stored['amount_limit_minor'] as int) <=
              (previous['carried_minor'] as int)) {
        stored['carried_minor'] = 0;
      }
      return txn.update('budgets', stored, where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<int> deleteBudget(int id) async {
    return (await database).delete('budgets', where: 'id = ?', whereArgs: [id]);
  }

  /// Compares budget limits with expense transactions for one calendar month.
  Future<List<Map<String, Object?>>> getBudgetProgress({
    required int month,
    required int year,
  }) async {
    _validateMonthAndYear(month, year);
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    return (await database).rawQuery(
      '''
      WITH spending AS (
        SELECT
          b.id,
          b.category_id,
          b.amount_limit_minor,
          b.carried_minor,
          b.month,
          b.year,
          b.alert_percentage,
          c.name AS category_name,
          c.icon AS category_icon,
          c.color AS category_color,
          COALESCE(SUM(t.amount_minor), 0) AS spent_minor
        FROM budgets AS b
        INNER JOIN categories AS c
          ON c.id = b.category_id AND c.type = 'expense'
        LEFT JOIN financial_entries AS t
          ON t.category_id = b.category_id
          AND t.type = 'expense'
          AND t.timestamp >= ?
          AND t.timestamp < ? AND t.timestamp <= ?
        WHERE b.year = ? AND b.month = ?
        GROUP BY
          b.id,
          b.category_id,
          b.amount_limit_minor,
          b.carried_minor,
          b.month,
          b.year,
          b.alert_percentage,
          c.name,
          c.icon,
          c.color
      )
      SELECT
        *,
        amount_limit_minor / 100.0 AS amount_limit,
        spent_minor / 100.0 AS actual_spent,
        spent_minor * 100.0 / amount_limit_minor AS progress_percentage,
        CASE
          WHEN spent_minor > amount_limit_minor THEN 'exceeded'
          WHEN spent_minor * 100.0 >= amount_limit_minor * alert_percentage
            THEN 'warning'
          ELSE 'safe'
        END AS warning_state
      FROM spending
      ORDER BY progress_percentage DESC, category_name ASC
      ''',
      [
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        clock().millisecondsSinceEpoch,
        year,
        month,
      ],
    );
  }

  Future<int> insertRecurringRule({
    required String name,
    required double amount,
    required int categoryId,
    required String type,
    required String frequency,
    DateTime? firstDue,
    DateTime? nextDue,
    DateTime? lastExecuted,
    bool isActive = true,
    bool manual = false,
    bool onceOnly = false,
    int? reminderDays,
    Transaction? executor,
    String? note,
    String? walletId,
  }) async {
    if (type != 'expense' && (manual || onceOnly || reminderDays != null)) {
      throw ArgumentError('Bills must be expenses');
    }
    final effectiveFirstDue = firstDue ?? lastExecuted ?? clock();
    final effectiveNextDue =
        nextDue ??
        (lastExecuted == null
            ? effectiveFirstDue
            : RecurrenceSchedule.nextOccurrence(
                lastExecuted,
                frequency,
                anchor: effectiveFirstDue,
              ));
    final values = _recurringRuleValues(
      name,
      amount,
      categoryId,
      type,
      frequency,
      effectiveFirstDue,
      effectiveNextDue,
      lastExecuted,
      isActive,
      note,
    );
    if (walletId != null) values['wallet_id'] = walletId;
    values.addAll({
      'manual': manual ? 1 : 0,
      'once_only': onceOnly ? 1 : 0,
      'reminder_days': reminderDays,
    });
    return (executor ?? await database).insert(
      'recurring_rules',
      _toStorage(values),
    );
  }

  Future<int> updateRecurringRule({
    required int id,
    required String name,
    required double amount,
    required int categoryId,
    required String type,
    required String frequency,
    DateTime? firstDue,
    DateTime? nextDue,
    DateTime? lastExecuted,
    bool isActive = true,
    bool catchUp = false,
    String? note,
    String? walletId,
  }) async {
    final effectiveFirstDue = firstDue ?? lastExecuted ?? clock();
    final effectiveNextDue =
        nextDue ??
        (lastExecuted == null
            ? effectiveFirstDue
            : RecurrenceSchedule.nextOccurrence(
                lastExecuted,
                frequency,
                anchor: effectiveFirstDue,
              ));
    final values = _recurringRuleValues(
      name,
      amount,
      categoryId,
      type,
      frequency,
      effectiveFirstDue,
      effectiveNextDue,
      lastExecuted,
      isActive,
      note,
    );
    if (walletId != null) values['wallet_id'] = walletId;
    return _changeRule(id, _toStorage(values, creating: false), catchUp);
  }

  Future<List<Map<String, Object?>>> getRecurringRules() async {
    final rows = await (await database).query(
      'recurring_rules',
      orderBy: 'id ASC',
    );
    return rows.map(_fromStorage).toList();
  }

  Future<List<Map<String, Object?>>> getRecurringRuleDetails() async {
    final rows = await (await database).rawQuery('''
      SELECT
        r.*, w.name AS wallet_name,
        c.name AS category_name,
        c.icon AS category_icon,
        c.color AS category_color
      FROM recurring_rules AS r JOIN wallets w ON w.id=r.wallet_id
      INNER JOIN categories AS c ON c.id = r.category_id
      WHERE r.once_only=0
      ORDER BY r.is_active DESC, r.next_due ASC, r.id ASC
    ''');
    return rows.map(_fromStorage).toList();
  }

  Future<int> setRecurringRuleActive(
    int id, {
    required bool active,
    bool catchUp = false,
  }) => _changeRule(id, {'is_active': active ? 1 : 0}, catchUp);

  Future<int> _changeRule(
    int id,
    Map<String, Object?> changes,
    bool catchUp,
  ) async {
    return (await database).transaction((txn) async {
      final rows = await txn.query(
        'recurring_rules',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return 0;
      final previous = rows.single;
      if (changes['type'] == 'income') {
        changes.addAll({
          'manual': 0,
          'reminder_days': null,
          'next_amount_minor': null,
        });
      }
      if (changes.containsKey('first_due') &&
          (previous['first_due'] != changes['first_due'] ||
              previous['frequency'] != changes['frequency'])) {
        changes['next_amount_minor'] = null;
      }
      final rule = {...previous, ...changes};
      if (previous['is_active'] == 0 && rule['is_active'] == 1 && !catchUp) {
        final now = clock();
        final today = now.isUtc
            ? DateTime.utc(now.year, now.month, now.day)
            : DateTime(now.year, now.month, now.day);
        if ((rule['next_due'] as int) < today.millisecondsSinceEpoch) {
          final anchor = DateTime.fromMillisecondsSinceEpoch(
            rule['first_due'] as int,
            isUtc: now.isUtc,
          );
          changes['next_due'] = RecurrenceSchedule.firstOccurrenceAfter(
            anchor,
            rule['frequency'] as String,
            today.subtract(const Duration(milliseconds: 1)),
          ).millisecondsSinceEpoch;
        }
      }
      return txn.update(
        'recurring_rules',
        changes,
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<int> deleteRecurringRule(int id) async {
    return (await database).delete(
      'recurring_rules',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Reads all local tables inside one transaction for a consistent snapshot.
  Future<DatabaseBackupSnapshot> getBackupSnapshot() async {
    return (await database).transaction((txn) async {
      final categories = await txn.query('categories', orderBy: 'id ASC');
      final transactions = await txn.query('transactions', orderBy: 'id ASC');
      final budgets = await txn.query('budgets', orderBy: 'id ASC');
      final recurringRules = await txn.query(
        'recurring_rules',
        orderBy: 'id ASC',
      );
      return DatabaseBackupSnapshot(
        plans: {
          for (final table in planningTables) table: await txn.query(table),
        },
        wallets: await txn.query('wallets'),
        walletEvents: await txn.query('wallet_events'),
        categories: categories,
        transactions: transactions.map(_fromStorage).toList(),
        budgets: budgets.map(_fromStorage).toList(),
        recurringRules: recurringRules.map(_fromStorage).toList(),
      );
    });
  }

  /// Restores a validated snapshot in one transaction.
  ///
  /// Replace preserves the backup IDs. Merge keeps local records, maps backup
  /// categories by type and case-insensitive name, and skips duplicate data.
  Future<DatabaseRestoreResult> restoreBackupSnapshot(
    DatabaseBackupSnapshot snapshot, {
    required DatabaseRestoreMode mode,
  }) async {
    final result = await (await database).transaction((txn) async {
      if (mode == DatabaseRestoreMode.replace) {
        return _replaceBackupSnapshot(txn, snapshot);
      }
      return _mergeBackupSnapshot(txn, snapshot);
    });
    notifyFinanceChanged();
    return result;
  }

  Future<DatabaseRestoreResult> _replaceBackupSnapshot(
    Transaction txn,
    DatabaseBackupSnapshot snapshot,
  ) async {
    for (final table in planningTables.reversed) {
      await txn.delete(table);
    }
    await txn.delete('transactions');
    await txn.delete('budgets');
    await txn.delete('recurring_rules');
    await txn.delete('wallet_events');
    await txn.delete('wallets');
    await txn.delete('categories');
    for (final row in snapshot.wallets) {
      await txn.insert('wallets', row);
    }
    await txn.rawDelete(
      "DELETE FROM sqlite_sequence WHERE name IN "
      "('categories', 'transactions', 'budgets', 'recurring_rules')",
    );

    for (final row in snapshot.categories) {
      await txn.insert('categories', row);
    }
    for (final row in snapshot.walletEvents) {
      await txn.insert('wallet_events', row);
    }
    for (final row in snapshot.transactions) {
      await txn.insert('transactions', _toStorage(row));
    }
    for (final row in snapshot.budgets) {
      await txn.insert('budgets', _toStorage(row));
    }
    for (final row in snapshot.recurringRules) {
      await txn.insert('recurring_rules', _toStorage(row));
    }

    return DatabaseRestoreResult(
      mode: DatabaseRestoreMode.replace,
      plansAdded: await _restorePlans(txn, snapshot),
      walletsAdded: snapshot.wallets.length,
      eventsAdded: snapshot.walletEvents.length,
      categoriesAdded: snapshot.categories.length,
      transactionsAdded: snapshot.transactions.length,
      budgetsAdded: snapshot.budgets.length,
      recurringRulesAdded: snapshot.recurringRules.length,
      skippedRecords: 0,
    );
  }

  Future<DatabaseRestoreResult> _mergeBackupSnapshot(
    Transaction txn,
    DatabaseBackupSnapshot snapshot,
  ) async {
    final localCategories = await txn.query('categories');
    final categoryIds = <int, int>{};
    var categoriesAdded = 0;
    var transactionsAdded = 0;
    var budgetsAdded = 0;
    var recurringRulesAdded = 0;
    var skipped = 0;

    final categoriesByIdentity = <(String, String), int>{
      for (final row in localCategories)
        ((row['type'] as String), (row['name'] as String).trim().toLowerCase()):
            row['id'] as int,
    };
    for (final row in snapshot.categories) {
      final sourceId = row['id'] as int;
      final identity = (
        row['type'] as String,
        (row['name'] as String).trim().toLowerCase(),
      );
      final existingId = categoriesByIdentity[identity];
      if (existingId != null) {
        categoryIds[sourceId] = existingId;
        skipped++;
        continue;
      }
      final values = Map<String, Object?>.from(row)..remove('id');
      final insertedId = await txn.insert('categories', values);
      categoriesByIdentity[identity] = insertedId;
      categoryIds[sourceId] = insertedId;
      categoriesAdded++;
    }

    var walletsAdded = 0, eventsAdded = 0;
    final local = await txn.query('wallets');
    final pristine =
        (snapshot.wallets.length != 1 ||
            !mapEquals(snapshot.wallets.single, cashWallet)) &&
        local.length == 1 &&
        mapEquals(local.single, cashWallet) &&
        Sqflite.firstIntValue(
              await txn.rawQuery(
                'SELECT (SELECT COUNT(*) FROM transactions)+(SELECT COUNT(*) FROM recurring_rules)+(SELECT COUNT(*) FROM wallet_events)+(SELECT COUNT(*) FROM goals)',
              ),
            ) ==
            0;
    final walletIds = local.map((w) => w['id']).toSet();
    if (pristine) await txn.delete('wallets');
    for (final row in snapshot.wallets) {
      if (!pristine && walletIds.contains(row['id'])) {
        skipped++;
        continue;
      }
      await txn.insert('wallets', {...row, if (!pristine) 'is_default': 0});
      walletsAdded++;
    }
    final eventIds = (await txn.query(
      'wallet_events',
      columns: ['uuid'],
    )).map((r) => r['uuid']).toSet();
    for (final row in snapshot.walletEvents) {
      if (!eventIds.add(row['uuid'])) {
        skipped++;
        continue;
      }
      final values = Map.of(row)
        ..remove('id')
        ..['fee_category_id'] = categoryIds[row['fee_category_id']];
      await txn.insert('wallet_events', values);
      eventsAdded++;
    }
    transactionsAdded = await _mergeIdentifiedRows(
      txn,
      'transactions',
      snapshot.transactions,
      categoryIds,
      (row) => (
        row['wallet_id'],
        row['amount_minor'],
        row['type'],
        row['category_id'],
        row['timestamp'],
        row['note'],
      ),
    );
    skipped += snapshot.transactions.length - transactionsAdded;

    final localBudgets = await txn.query('budgets');
    final budgetIdentities = <(int, int, int)>{
      for (final row in localBudgets)
        (row['category_id'] as int, row['month'] as int, row['year'] as int),
    };
    for (final row in snapshot.budgets) {
      final destinationCategoryId = categoryIds[row['category_id'] as int]!;
      final identity = (
        destinationCategoryId,
        row['month'] as int,
        row['year'] as int,
      );
      if (!budgetIdentities.add(identity)) {
        skipped++;
        continue;
      }
      final values = Map<String, Object?>.from(row)
        ..remove('id')
        ..['category_id'] = destinationCategoryId;
      await txn.insert('budgets', _toStorage(values));
      budgetsAdded++;
    }

    recurringRulesAdded = await _mergeIdentifiedRows(
      txn,
      'recurring_rules',
      snapshot.recurringRules,
      categoryIds,
      (row) => (
        row['wallet_id'],
        (row['name'] as String).trim().toLowerCase(),
        row['amount_minor'],
        row['category_id'],
        row['type'],
        row['frequency'],
        row['first_due'],
        row['note'],
      ),
    );
    skipped += snapshot.recurringRules.length - recurringRulesAdded;
    await _advanceImportedPayments(txn, snapshot);

    final plansAdded = await _restorePlans(
      txn,
      snapshot,
      categoryIds: categoryIds,
    );
    skipped += snapshot.planCount - plansAdded;
    return DatabaseRestoreResult(
      mode: DatabaseRestoreMode.merge,
      plansAdded: plansAdded,
      walletsAdded: walletsAdded,
      eventsAdded: eventsAdded,
      categoriesAdded: categoriesAdded,
      transactionsAdded: transactionsAdded,
      budgetsAdded: budgetsAdded,
      recurringRulesAdded: recurringRulesAdded,
      skippedRecords: skipped,
    );
  }

  // New backups have permanent IDs. For older files, consume each matching
  // local row once. Two equal purchases in one file are still two purchases.
  Future<int> _mergeIdentifiedRows(
    Transaction txn,
    String table,
    List<Map<String, Object?>> rows,
    Map<int, int> categoryIds,
    Record Function(Map<String, Object?>) legacyKey,
  ) async {
    if (rows.isEmpty) return 0;
    final legacy = rows.first['uuid'] == null;
    final local = await txn.query(table, columns: legacy ? null : ['uuid']);
    final ids = {for (final row in local) row['uuid']};
    final counts = <Record, int>{};
    if (legacy) {
      for (final row in local) {
        counts.update(legacyKey(row), (count) => count + 1, ifAbsent: () => 1);
      }
    }
    var added = 0;
    for (final row in rows) {
      final values = _toStorage(row)
        ..remove('id')
        ..['category_id'] = categoryIds[row['category_id'] as int]!;
      if (legacy) {
        final key = legacyKey(values);
        final count = counts[key] ?? 0;
        if (count > 0) {
          counts[key] = count - 1;
          continue;
        }
      } else if (!ids.add(values['uuid'])) {
        continue;
      }
      await txn.insert(table, values);
      added++;
    }
    return added;
  }

  /// Replaces editable fields; a null [note] clears an existing note.
  Future<int> updateTransaction({
    required int id,
    required double amount,
    required String type,
    required int categoryId,
    required DateTime timestamp,
    String? note,
    String? walletId,
  }) async {
    final values = _transactionValues(
      amount,
      type,
      categoryId,
      timestamp,
      note,
    );
    if (walletId != null) values['wallet_id'] = walletId;
    return (await database).update(
      'transactions',
      _toStorage(values, creating: false),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteTransaction(int id) async {
    return (await database).delete(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Close only once database users are idle (for example, during test teardown).
  /// The next access opens the database again without deleting its contents.
  Future<void> close() async {
    final opening = _opening;
    if (opening == null) return;
    try {
      await (await opening).close();
    } finally {
      _opening = null;
    }
  }

  Map<String, Object?> _categoryValues(
    String name,
    String icon,
    int color,
    String type,
  ) {
    _validateType(type);
    if (name.trim().isEmpty || icon.trim().isEmpty) {
      throw ArgumentError('Category name and icon must not be empty');
    }
    if (color < 0 || color > 0xFFFFFFFF) {
      throw ArgumentError.value(color, 'color', 'Must be a 32-bit ARGB value');
    }
    return {
      'name': name.trim(),
      'icon': icon.trim(),
      'color': color,
      'type': type,
    };
  }

  Map<String, Object?> _transactionValues(
    double amount,
    String type,
    int categoryId,
    DateTime timestamp,
    String? note,
  ) {
    _validateType(type);
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Must be finite and positive',
      );
    }
    return {
      'amount': amount,
      'type': type,
      'category_id': categoryId,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'note': note,
    };
  }

  Map<String, Object?> _budgetValues(
    int categoryId,
    double amountLimit,
    int month,
    int year,
    double alertPercentage,
  ) {
    if (!amountLimit.isFinite || amountLimit <= 0) {
      throw ArgumentError.value(
        amountLimit,
        'amountLimit',
        'Must be finite and positive',
      );
    }
    if (!alertPercentage.isFinite ||
        alertPercentage <= 0 ||
        alertPercentage > 100) {
      throw ArgumentError.value(
        alertPercentage,
        'alertPercentage',
        'Must be greater than 0 and at most 100',
      );
    }
    _validateMonthAndYear(month, year);
    return {
      'category_id': categoryId,
      'amount_limit': amountLimit,
      'month': month,
      'year': year,
      'alert_percentage': alertPercentage,
    };
  }

  Future<void> _requireExpenseCategory(
    DatabaseExecutor db,
    int categoryId,
  ) async {
    final rows = await db.query(
      'categories',
      columns: ['type'],
      where: 'id = ?',
      whereArgs: [categoryId],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['type'] != 'expense') {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'Budgets require an existing expense category',
      );
    }
  }

  Map<String, Object?> _recurringRuleValues(
    String name,
    double amount,
    int categoryId,
    String type,
    String frequency,
    DateTime firstDue,
    DateTime nextDue,
    DateTime? lastExecuted,
    bool isActive,
    String? note,
  ) {
    _validateType(type);
    _validateFrequency(frequency);
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be empty');
    }
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Must be finite and positive',
      );
    }
    if (nextDue.isBefore(firstDue)) {
      throw ArgumentError('nextDue must not be before firstDue');
    }
    return {
      'name': name.trim(),
      'amount': amount,
      'category_id': categoryId,
      'type': type,
      'frequency': frequency,
      'first_due': firstDue.millisecondsSinceEpoch,
      'next_due': nextDue.millisecondsSinceEpoch,
      'last_executed': lastExecuted?.millisecondsSinceEpoch,
      'is_active': isActive ? 1 : 0,
      'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
    };
  }

  void _validateMonthAndYear(int month, int year) {
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month', 'Must be between 1 and 12');
    }
    if (year < 1 || year > 9999) {
      throw ArgumentError.value(year, 'year', 'Must be between 1 and 9999');
    }
  }

  void _validateFrequency(String frequency) {
    const frequencies = {'daily', 'weekly', 'monthly', 'yearly'};
    if (!frequencies.contains(frequency)) {
      throw ArgumentError.value(
        frequency,
        'frequency',
        'Must be daily, weekly, monthly, or yearly',
      );
    }
  }

  void _validateType(String type) {
    if (type != 'income' && type != 'expense') {
      throw ArgumentError.value(type, 'type', 'Must be income or expense');
    }
  }
}

class DatabaseBackupSnapshot {
  DatabaseBackupSnapshot({
    this.plans = const {},
    this.wallets = const [cashWallet],
    this.walletEvents = const [],
    required List<Map<String, Object?>> categories,
    required List<Map<String, Object?>> transactions,
    required List<Map<String, Object?>> budgets,
    required List<Map<String, Object?>> recurringRules,
  }) : categories = List.unmodifiable(categories),
       transactions = List.unmodifiable(transactions),
       budgets = List.unmodifiable(budgets),
       recurringRules = List.unmodifiable(recurringRules);

  final Map<String, List<Map<String, Object?>>> plans;
  int get planCount => plans.values.fold(0, (n, rows) => n + rows.length);
  final List<Map<String, Object?>> wallets, walletEvents;
  final List<Map<String, Object?>> categories;
  final List<Map<String, Object?>> transactions;
  final List<Map<String, Object?>> budgets;
  final List<Map<String, Object?>> recurringRules;
}

enum DatabaseRestoreMode { replace, merge }

class DatabaseRestoreResult {
  const DatabaseRestoreResult({
    required this.mode,
    this.plansAdded = 0,
    this.walletsAdded = 0,
    this.eventsAdded = 0,
    required this.categoriesAdded,
    required this.transactionsAdded,
    required this.budgetsAdded,
    required this.recurringRulesAdded,
    required this.skippedRecords,
  });

  final DatabaseRestoreMode mode;
  final int plansAdded, walletsAdded, eventsAdded;
  final int categoriesAdded;
  final int transactionsAdded;
  final int budgetsAdded;
  final int recurringRulesAdded;
  final int skippedRecords;

  int get recordsAdded =>
      plansAdded +
      walletsAdded +
      eventsAdded +
      categoriesAdded +
      transactionsAdded +
      budgetsAdded +
      recurringRulesAdded;
}

const _defaultCategories = <Map<String, Object?>>[
  {
    'name': 'Food',
    'icon': 'restaurant',
    'color': 0xFFFF9800,
    'type': 'expense',
  },
  {
    'name': 'Transport',
    'icon': 'directions_bus',
    'color': 0xFF2196F3,
    'type': 'expense',
  },
  {
    'name': 'Shopping',
    'icon': 'shopping_bag',
    'color': 0xFF8E5DB7,
    'type': 'expense',
  },
  {
    'name': 'Bills',
    'icon': 'receipt_long',
    'color': 0xFF536DFE,
    'type': 'expense',
  },
  {
    'name': 'Health',
    'icon': 'medical_services',
    'color': 0xFFEF5350,
    'type': 'expense',
  },
  {'name': 'Other', 'icon': 'category', 'color': 0xFF78909C, 'type': 'expense'},
  {
    'name': 'Salary',
    'icon': 'account_balance_wallet',
    'color': 0xFF43A047,
    'type': 'income',
  },
  {'name': 'Freelance', 'icon': 'work', 'color': 0xFF00897B, 'type': 'income'},
  {
    'name': 'Gift',
    'icon': 'card_giftcard',
    'color': 0xFFEC407A,
    'type': 'income',
  },
  {'name': 'Other', 'icon': 'savings', 'color': 0xFF7CB342, 'type': 'income'},
];
