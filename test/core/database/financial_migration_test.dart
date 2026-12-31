import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyatflow/core/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late String path;
  late DatabaseHelper helper;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('kyatflow_migration_');
    path = '${directory.path}/legacy.db';
    helper = DatabaseHelper.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
  });

  tearDown(() async {
    await helper.close();
    await directory.delete(recursive: true);
  });

  Future<void> createLegacy({double amount = 1.005}) async {
    final legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE categories (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, type TEXT, icon TEXT,
          color INTEGER, is_archived INTEGER, UNIQUE(id, type))''');
          await db.execute('''CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT, amount REAL, type TEXT,
          category_id INTEGER, timestamp INTEGER, note TEXT)''');
          await db.execute(
            'CREATE INDEX idx_transactions_timestamp ON transactions(timestamp DESC,id DESC)',
          );
          await db.execute('''CREATE TABLE budgets (
          id INTEGER PRIMARY KEY AUTOINCREMENT, amount_limit REAL, category_id INTEGER,
          month INTEGER, year INTEGER, alert_percentage REAL)''');
          await db.execute('''CREATE TABLE recurring_rules (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, amount REAL, category_id INTEGER,
          type TEXT, frequency TEXT, first_due INTEGER, next_due INTEGER,
          last_executed INTEGER, is_active INTEGER, note TEXT)''');
          await db.execute(
            "INSERT INTO categories VALUES(7,'Food','expense','food',1,1)",
          );
          await db.execute(
            "INSERT INTO transactions VALUES(10,?,'expense',7,111,'snack')",
            [amount],
          );
          await db.execute(
            "INSERT INTO transactions VALUES(12,?,'expense',7,111,'snack')",
            [amount],
          );
          await db.execute(
            "INSERT INTO transactions VALUES(99,100,'expense',7,222,NULL)",
          );
          await db.execute('DELETE FROM transactions WHERE id = 99');
          await db.execute('INSERT INTO budgets VALUES(9,25.75,7,12,2026,80)');
          await db.execute(
            "INSERT INTO recurring_rules VALUES(6,'Lunch',2.50,7,'expense','daily',111,222,111,0,NULL)",
          );
        },
      ),
    );
    await legacy.close();
  }

  test(
    'v5 migration preserves identities, duplicates, relationships and schedules',
    () async {
      await createLegacy();
      final db = await helper.database;
      expect(await db.getVersion(), DatabaseHelper.databaseVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      final snapshot = await helper.getBackupSnapshot();
      expect(snapshot.categories.single['is_archived'], 1);
      expect(snapshot.transactions.map((t) => t['id']), [10, 12]);
      expect(snapshot.transactions.map((t) => t['amount']), [1.01, 1.01]);
      expect(snapshot.transactions.map((t) => t['uuid']).toSet(), hasLength(2));
      expect(snapshot.budgets.single['amount_limit'], 25.75);
      expect(snapshot.recurringRules.single, containsPair('next_due', 222));
      expect(snapshot.recurringRules.single['is_active'], 0);
      expect(snapshot.recurringRules.single['amount'], 2.50);
      expect((await db.query('transactions')).first['amount_minor'], 101);
      expect((await db.query('budgets')).single['amount_limit_minor'], 2575);
      expect((await db.query('recurring_rules')).single['amount_minor'], 250);
      await helper.close();
      expect(
        (await helper.getBackupSnapshot()).transactions,
        snapshot.transactions,
      );
      final id = await helper.insertTransaction(
        amount: 1,
        type: 'expense',
        categoryId: 7,
        timestamp: DateTime(2026),
      );
      expect(id, 100);
    },
  );

  test('v6 upgrades to Cash without rounding or replacing permanent IDs', () async {
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, _) async {
          await db.execute(
            "CREATE TABLE categories (id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,type TEXT,icon TEXT,color INTEGER,is_archived INTEGER, UNIQUE(id,type))",
          );
          await db.execute(
            "CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT,uuid TEXT,amount_minor INTEGER,type TEXT,category_id INTEGER,timestamp INTEGER,note TEXT)",
          );
          await db.execute(
            "CREATE TABLE budgets (id INTEGER PRIMARY KEY AUTOINCREMENT,amount_limit_minor INTEGER,category_id INTEGER,month INTEGER,year INTEGER,alert_percentage REAL)",
          );
          await db.execute(
            "CREATE TABLE recurring_rules (id INTEGER PRIMARY KEY AUTOINCREMENT,uuid TEXT,name TEXT,amount_minor INTEGER,category_id INTEGER,type TEXT,frequency TEXT,first_due INTEGER,next_due INTEGER,last_executed INTEGER,is_active INTEGER,note TEXT)",
          );
          await db.execute(
            "INSERT INTO categories VALUES(7,'Food','expense','food',1,0)",
          );
          await db.execute(
            "INSERT INTO transactions VALUES(10,'a0767c90-cb2d-4062-8c6d-6eb9493b6e51',105,'expense',7,111,'snack')",
          );
          await db.execute("INSERT INTO budgets VALUES(9,2575,7,12,2026,80)");
          await db.execute(
            "INSERT INTO recurring_rules VALUES(6,'63a57491-85ee-450f-8a1e-dc90bad0c4a0','Lunch',250,7,'expense','daily',111,222,111,0,NULL)",
          );
        },
      ),
    );
    await old.close();
    final snapshot = await helper.getBackupSnapshot();
    expect(snapshot.transactions.single['wallet_id'], 'cash');
    expect(
      snapshot.transactions.single['uuid'],
      'a0767c90-cb2d-4062-8c6d-6eb9493b6e51',
    );
    expect(
      snapshot.recurringRules.single['uuid'],
      '63a57491-85ee-450f-8a1e-dc90bad0c4a0',
    );
    expect(snapshot.recurringRules.single['wallet_id'], 'cash');
    expect(snapshot.budgets.single['amount_limit'], 25.75);
    expect((await helper.getWallets()).single.balanceMinor, -105);
    expect(
      await (await helper.database).rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
  });

  test('unrepresentable legacy amount rolls back the entire upgrade', () async {
    await createLegacy(amount: 0.001);
    await expectLater(helper.initialize(), throwsArgumentError);
    final old = await databaseFactoryFfi.openDatabase(path);
    try {
      expect(await old.getVersion(), 5);
      expect((await old.query('transactions')).first['amount'], 0.001);
      expect((await old.query('budgets')).single['amount_limit'], 25.75);
    } finally {
      await old.close();
    }
  });
}
