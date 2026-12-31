import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyatflow/core/backup/kyatflow_backup_service.dart';
import 'package:kyatflow/core/database/database_helper.dart';
import 'package:kyatflow/core/language.dart';
import 'package:kyatflow/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:kyatflow/features/recurring/data/services/recurring_transaction_service.dart';
import 'package:kyatflow/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 12, 10, 12);
  final start = DateTime(2026, 12), end = DateTime(2027);
  late DatabaseHelper db, dest;
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('kyatflow_wallet_');
    DatabaseHelper open(String name) => DatabaseHelper.forTesting(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: '${temp.path}/$name.db',
      clock: () => now,
    );
    db = open('main');
    dest = open('restore');
    await db.initialize();
  });
  tearDown(() async {
    await db.close();
    await dest.close();
    await temp.delete(recursive: true);
  });
  Future<Map<String, int>> balances(DatabaseHelper helper) async => {
    for (final w in await helper.getWallets()) w.name: w.balanceMinor,
  };
  Future<String> bank() =>
      db.saveWallet(name: 'Bank', opening: 1000.25, makeDefault: true);
  Future<Map<String, dynamic>> backup() async =>
      jsonDecode(
            jsonEncode(
              KyatFlowBackupDocument(
                generatedAt: now,
                snapshot: await db.getBackupSnapshot(),
              ).toJson(),
            ),
          )
          as Map<String, dynamic>;

  test(
    'fees are counted once across reports and budgets, transfers cancel and undo together',
    () async {
      final id = await bank();
      await db.saveWallet(id: 'cash', name: 'Cash', opening: 20);
      await db.transfer(from: id, to: 'cash', amount: 100.25, fee: 1.25);
      expect(await balances(db), {'Bank': 89875, 'Cash': 12025});
      expect(await db.getDashboardSummary(start: start, end: end), {
        'current_balance': 1019.0,
        'total_income': 0,
        'total_expense': 1.25,
      });
      expect(
        (await db.getCashFlowSummary(
          start: start,
          end: end,
        ))['current_balance'],
        -1.25,
      );
      final fees = (await db.getExpenseBreakdown(
        start: start,
        end: end,
      )).single;
      expect(fees['total_amount'], 1.25);
      await db.insertBudget(
        categoryId: fees['category_id'] as int,
        amountLimit: 10,
        month: 12,
        year: 2026,
      );
      expect(
        (await db.getBudgetProgress(
          month: 12,
          year: 2026,
        )).single['actual_spent'],
        1.25,
      );
      expect((await db.getTransactionDetails()).single['wallet_name'], 'Bank');
      await db.undoWalletEvent(
        (await db.walletEvents()).single['uuid'] as String,
      );
      expect(await balances(db), {'Bank': 100025, 'Cash': 2000});
      expect(await db.getTransactionDetails(), isEmpty);
    },
  );
  test(
    'invalid and competing transfers cannot leave a partial debit',
    () async {
      final id = await bank();
      await expectLater(
        db.transfer(from: id, to: id, amount: 10),
        throwsArgumentError,
      );
      await expectLater(
        db.transfer(from: id, to: 'cash', amount: 0),
        throwsArgumentError,
      );
      await expectLater(
        db.transfer(from: id, to: 'cash', amount: 10, fee: -1),
        throwsArgumentError,
      );
      await expectLater(
        db.transfer(from: id, to: 'cash', amount: 1000, fee: 1),
        throwsStateError,
      );
      await expectLater(
        db.transfer(from: id, to: 'missing', amount: 10, fee: 5),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.walletEvents(), isEmpty);
      expect(await db.getCategories(), hasLength(10));
      await expectLater(
        Future.wait([
          for (int i = 0; i < 2; i++)
            db.transfer(from: id, to: 'cash', amount: 600),
        ]),
        throwsStateError,
      );
      expect(await balances(db), {'Bank': 40025, 'Cash': 60000});
    },
  );
  test(
    'reconciliation checks the displayed balance and leaves income and spending unchanged',
    () async {
      final id = await bank();
      expect(
        await db.reconcile(walletId: id, actual: 900, expectedMinor: 100025),
        -10025,
      );
      expect(
        await db.reconcile(walletId: id, actual: 900, expectedMinor: 90000),
        0,
      );
      await expectLater(
        db.reconcile(walletId: id, actual: 700, expectedMinor: 100025),
        throwsStateError,
      );
      expect(await db.walletEvents(), hasLength(1));
      expect(await db.getDashboardSummary(start: start, end: end), {
        'total_income': 0,
        'total_expense': 0,
        'current_balance': 900,
      });
      expect(await db.getTransactionDetails(), isEmpty);
    },
  );
  test(
    'recurring entries, edits and scheduled amounts stay in the selected wallet',
    () async {
      final id = await bank();
      await db.insertRecurringRule(
        name: 'Gym',
        amount: 10.25,
        categoryId: 1,
        type: 'expense',
        frequency: 'daily',
        firstDue: now,
        walletId: id,
      );
      await RecurringTransactionService(
        databaseHelper: db,
      ).executeDueTransactions();
      await db.insertTransaction(
        amount: 12,
        type: 'expense',
        categoryId: 1,
        timestamp: end,
        walletId: id,
      );
      expect(await balances(db), {'Bank': 99000, 'Cash': 0});
      final row = (await db.getTransactionDetails(search: 'gYm')).single;
      expect(row['wallet_id'], id);
      await db.updateTransaction(
        id: row['id'] as int,
        amount: 10.25,
        type: 'expense',
        categoryId: 1,
        timestamp: now,
        walletId: 'cash',
        note: '50% off',
      );
      expect(await balances(db), {'Bank': 100025, 'Cash': -1025});
      for (final term in ['%', 'food', 'bank', '10.25']) {
        expect(
          await db.getTransactionDetails(search: term),
          hasLength(term == 'food' ? 2 : 1),
        );
      }
    },
  );
  test(
    'backup replace and repeated merge preserve wallets, fees and adjustments',
    () async {
      final id = await bank();
      await db.transfer(from: id, to: 'cash', amount: 45, fee: 0.25);
      await db.reconcile(walletId: 'cash', actual: 50, expectedMinor: 4500);
      final data = await backup();
      final snapshot = KyatFlowBackupDocument.fromJson(data).snapshot;
      for (final mode in [
        DatabaseRestoreMode.merge,
        DatabaseRestoreMode.merge,
        DatabaseRestoreMode.replace,
      ]) {
        await dest.restoreBackupSnapshot(snapshot, mode: mode);
        expect(await balances(dest), await balances(db));
        expect((await dest.getWallets()).first.id, id);
        expect(await dest.walletEvents(), hasLength(2));
        expect(
          (await dest.getExpenseBreakdown(
            start: start,
            end: end,
          )).single['total_amount'],
          0.25,
        );
      }
      data['data']['wallet_events'][0]['destination_id'] = id;
      expect(
        () => KyatFlowBackupDocument.fromJson(data),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );
  test(
    'v3 backups attach old entries to Cash without changing the amount or identity',
    () async {
      await db.insertTransaction(
        amount: 123.45,
        type: 'expense',
        categoryId: 1,
        timestamp: now,
      );
      final data = await backup();
      data['format_version'] = 3;
      data['database_schema_version'] = 6;
      data['data']
        ..remove('wallets')
        ..remove('wallet_events');
      final row = data['data']['transactions'][0]..remove('wallet_id');
      await dest.restoreBackupSnapshot(
        KyatFlowBackupDocument.fromJson(data).snapshot,
        mode: DatabaseRestoreMode.replace,
      );
      expect(await balances(dest), {'Cash': -12345});
      expect((await dest.getTransactions()).single['uuid'], row['uuid']);
    },
  );

  testWidgets(
    'History searches all dates and duplicates into the original wallet with a new identity',
    (tester) async {
      final db = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
        clock: () => now,
      );
      await db.initialize();
      final id = await db.saveWallet(name: 'Bank', opening: 500);
      await db.insertTransaction(
        walletId: id,
        amount: 52.75,
        type: 'expense',
        categoryId: 1,
        timestamp: DateTime(2024),
        note: 'မုန့်',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseHelperProvider.overrideWithValue(db)],
          child: const KyatFlowApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ledger_tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '၅၂.၇၅');
      await tester.pumpAndSettle();
      await tester.tap(find.text('မုန့်'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplicate transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_transaction')));
      await tester.pumpAndSettle();
      final entries = await db.getTransactions();
      expect(entries, hasLength(2));
      expect(entries.first['timestamp'], now.millisecondsSinceEpoch);
      expect(entries.first['wallet_id'], id);
      expect(entries.first['uuid'], isNot(entries.last['uuid']));
      expect(entries.first['note'], 'မုန့်');
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
  testWidgets(
    'Burmese settings persist and the wallet flow accepts Myanmar digits',
    (tester) async {
      final db = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
        clock: () => now,
      );
      await db.initialize();
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseHelperProvider.overrideWithValue(db)],
          child: const KyatFlowApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_tab')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Language'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('မြန်မာ'));
      await tester.pumpAndSettle();
      expect(await loadLanguage(db), 'my');
      await tester.tap(find.byKey(const ValueKey('home_tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('ပိုက်ဆံအိတ်များ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('ပိုက်ဆံအိတ် ထည့်ရန်'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ဘဏ်');
      await tester.enterText(find.byType(TextField).last, '၁၀၀၀.၂၅');
      await tester.tap(find.text('သိမ်းရန်'));
      await tester.pumpAndSettle();
      expect(find.text('ဘဏ်'), findsOneWidget);
      expect(find.text('1,000.25 ကျပ်'), findsOneWidget);
      await tester.tap(find.text('ငွေလွှဲရန်'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('ပေးပို့မည့်အိတ်'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ဘဏ်').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '၅၀၀');
      await tester.enterText(find.byType(TextField).at(1), '၁၀');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(await balances(db), {'ဘဏ်': 49025, 'Cash': 50000});
      await tester.tap(find.text('စာရင်းညှိရန်').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '၄၈၀');
      await tester.pumpAndSettle();
      await tester.tap(find.text('သိမ်းရန်'));
      await tester.pumpAndSettle();
      expect(await balances(db), {'ဘဏ်': 49025, 'Cash': 48000});
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add_transaction')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('category_1')));
      await tester.ensureVisible(find.byKey(const ValueKey('keypad_1')));
      await tester.tap(find.byKey(const ValueKey('keypad_1')));
      await tester.tap(find.byKey(const ValueKey('quick_000')));
      await tester.pumpAndSettle();
      expect(find.text('1,000 ကျပ်'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save_transaction')));
      await tester.pumpAndSettle();
      expect((await db.getTransactions()).single['amount'], 1000);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
}
