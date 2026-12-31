import 'dart:convert';
import 'dart:io';
import 'package:kyatflow/core/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyatflow/core/backup/kyatflow_backup_service.dart';
import 'package:kyatflow/core/database/database_helper.dart';
import 'package:kyatflow/features/planning/planning.dart';
import 'package:kyatflow/features/planning/reminders.dart';
import 'package:kyatflow/features/recurring/data/services/recurring_transaction_service.dart';
import 'package:kyatflow/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:kyatflow/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late DatabaseHelper db;
  late Planning plans;
  late DateTime now;
  final jan = DateTime(2027, 1), feb = DateTime(2027, 2);
  DatabaseHelper open() => DatabaseHelper.forTesting(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    clock: () => now,
  );
  setUp(() async {
    now = DateTime(2027, 1, 10, 12);
    db = open();
    plans = Planning(db);
  });
  tearDown(() async => db.close());
  Future<void> add({
    bool manual = true,
    String frequency = 'monthly',
    DateTime? due,
    int? reminder,
  }) => plans.addBill(
    name: 'Power',
    category: 4,
    wallet: 'cash',
    amount: 100.25,
    due: due ?? jan,
    frequency: frequency,
    manual: manual,
    reminder: reminder,
  );
  Future<void> run() =>
      RecurringTransactionService(databaseHelper: db).executeDueTransactions();
  Future<void> expense(DateTime date, double amount, {int category = 1}) async {
    await db.insertTransaction(
      amount: amount,
      type: 'expense',
      categoryId: category,
      timestamp: date,
    );
  }

  test(
    'a manual bill stays overdue and posts a changed amount exactly once',
    () async {
      await add();
      await run();
      expect(await db.getTransactions(), isEmpty);
      final bill = (await plans.bills()).single;
      expect(bill.due, jan);
      await plans.resolve(bill, payment: 17550);
      await expectLater(plans.resolve(bill, payment: 17550), throwsStateError);
      final row = (await db.getTransactions()).single;
      expect(row['amount'], 175.5);
      expect(row['timestamp'], now.millisecondsSinceEpoch);
      expect((await plans.bills()).single.due, feb);
      expect((await plans.bills()).single.amount, 10025);
    },
  );
  test(
    'similar manual expense prompts before recording and skip leaves original intact',
    () async {
      await add(frequency: 'once');
      await expense(now, 100.25, category: 4);
      final b = (await plans.bills()).single;
      await expectLater(
        plans.resolve(b, payment: b.amount),
        throwsA(isA<SimilarPayment>()),
      );
      expect((await plans.bills()).single.due, jan);
      await plans.resolve(b);
      expect(await plans.bills(), isEmpty);
      expect(await db.getTransactions(), hasLength(1));
    },
  );
  test('automatic one-time bills do not repeat on later launches', () async {
    await add(frequency: 'once', manual: false);
    now = DateTime(2027, 10);
    await run();
    await run();
    expect(await db.getTransactions(), hasLength(1));
    expect(await plans.bills(), isEmpty);
  });
  test(
    'skip, override next amount and end preserve the month-end anchor',
    () async {
      await add(manual: false, due: DateTime(2027, 1, 31));
      await plans.resolve((await plans.bills()).single);
      final b = (await plans.bills()).single;
      expect(b.due, DateTime(2027, 2, 28));
      await plans.configure(b, manual: false, nextAmount: 22550);
      now = DateTime(2027, 4, 1);
      await run();
      final rows = await db.getTransactions();
      expect(rows.map((r) => r['amount']), [100.25, 225.5]);
      expect(
        rows.first['timestamp'],
        DateTime(2027, 3, 31).millisecondsSinceEpoch,
      );
      await plans.configure(
        (await plans.bills()).single,
        manual: false,
        end: true,
      );
      now = DateTime(2028);
      await run();
      expect(await db.getTransactions(), hasLength(2));
    },
  );
  test(
    'reminders use local dates and remove skipped, past and ended alerts',
    () async {
      await add(due: DateTime(2027, 1, 31), reminder: 3);
      Future<List<int>> times() async =>
          BillReminders.times(await plans.bills(), now);
      expect(
        (await times()).first,
        DateTime(2027, 1, 28, 9).millisecondsSinceEpoch,
      );
      await plans.resolve((await plans.bills()).single);
      expect(
        (await times()).first,
        DateTime(2027, 2, 25, 9).millisecondsSinceEpoch,
      );
      await plans.configure(
        (await plans.bills()).single,
        manual: true,
        end: true,
      );
      expect(await times(), isEmpty);
    },
  );
  test(
    'goals share available wallet funds without inflating expenses or net worth',
    () async {
      await db.saveWallet(id: 'cash', name: 'Cash', opening: 100);
      for (final name in ['Laptop', 'Emergency']) {
        await plans.saveGoal(
          name: name,
          wallet: 'cash',
          icon: 'Savings',
          target: 200,
          deadline: DateTime(2027, 3, 15),
        );
      }
      final goals = await plans.goals();
      await plans.allocate(goals.first, 7500);
      await expectLater(plans.allocate(goals.last, 2501), throwsStateError);
      await expectLater(plans.allocate(goals.first, -7501), throwsStateError);
      await plans.allocate(goals.first, -2500);
      expect((await plans.goals()).first.monthly(now), 5000);
      expect(await plans.history(goals.first.id), hasLength(2));
      expect((await db.getWallets()).single.balanceMinor, 10000);
      expect((await plans.report(jan)).spent, 0);
    },
  );
  test(
    'templates and rollover respect existing budgets and ignore overspending',
    () async {
      for (final category in [1, 2, 3]) {
        await db.insertBudget(
          categoryId: category,
          amountLimit: 200,
          month: 12,
          year: 2026,
          alertPercentage: 70,
        );
      }
      await db.insertBudget(
        categoryId: 3,
        amountLimit: 50,
        month: 1,
        year: 2027,
      );
      await expense(DateTime(2026, 12, 12), 170.50);
      await expense(DateTime(2026, 12, 12), 210, category: 2);
      final preview = await plans.preview(jan);
      expect(preview, hasLength(2));
      final food = preview.singleWhere((r) => r.category == 1);
      expect(food.unused, 2950);
      expect(preview.singleWhere((r) => r.category == 2).unused, 0);
      await plans.apply(jan, [
        food.withLimit(food.limit + food.unused, carried: food.unused),
      ]);
      expect(
        (await db.getBudgetProgress(
          month: 1,
          year: 2027,
        )).singleWhere((r) => r['category_id'] == 1)['amount_limit'],
        229.5,
      );
      await plans.saveTemplate(jan, 'Basic');
      final id = (await plans.templates()).single['template_id'] as String;
      final lines = await plans.preview(feb, template: id);
      expect(lines, hasLength(2));
      expect(lines.singleWhere((l) => l.category == 1).limit, 20000);
      now = DateTime(2027, 2, 1);
      final following = (await plans.preview(
        feb,
      )).singleWhere((l) => l.category == 1);
      expect(following.limit, 20000);
      expect(following.unused, 22950);
      expect(lines.every((l) => l.unused == 0), isTrue);
      await plans.apply(feb, lines);
      expect(await plans.preview(feb, template: id), isEmpty);
      expect(await plans.preview(feb), isEmpty);
      await plans.deleteTemplate(id);
      expect(await plans.templates(), isEmpty);
    },
  );
  test(
    'month comparisons and spending projections separate future cash flow',
    () async {
      await expense(DateTime(2026, 12, 29), 250);
      await expense(jan, 100);
      await expense(DateTime(2027, 1, 31), 50);
      await add(due: DateTime(2027, 1, 20));
      await db.insertRecurringRule(
        name: 'Work',
        amount: 1000,
        categoryId: 7,
        type: 'income',
        frequency: 'monthly',
        firstDue: DateTime(2027, 1, 25),
      );
      final current = await plans.report(jan);
      expect(current.committed, 15025);
      expect(current.expected, 100000);
      expect(current.income, 0);
      expect(current.spent, 10000);
      expect(current.forecast, 31000);
      expect((await plans.report(DateTime(2026, 12))).spent, 25000);
      await expense(DateTime(2027, 1, 22), 500);
      expect((await plans.report(jan)).forecast, 75025);
    },
  );
  test(
    'planning backup merges idempotently and rejects dangling goal references',
    () async {
      await db.saveWallet(id: 'cash', name: 'Cash', opening: 500);
      await plans.saveGoal(
        name: 'Emergency',
        wallet: 'cash',
        icon: 'Savings',
        target: 200,
      );
      await plans.allocate((await plans.goals()).first, 10000);
      await db.insertBudget(
        categoryId: 1,
        amountLimit: 200,
        month: 1,
        year: 2027,
      );
      await plans.saveTemplate(jan, 'Basic');
      await add(reminder: 1);
      final json = jsonDecode(
        jsonEncode(
          KyatFlowBackupDocument(
            generatedAt: now,
            snapshot: await db.getBackupSnapshot(),
          ).toJson(),
        ),
      );
      final snapshot = KyatFlowBackupDocument.fromJson(json).snapshot;
      for (final mode in [
        DatabaseRestoreMode.replace,
        DatabaseRestoreMode.merge,
      ]) {
        await db.restoreBackupSnapshot(snapshot, mode: mode);
        expect((await plans.goals()).single.saved, 10000);
        expect((await plans.templates()).single['name'], 'Basic');
        expect((await plans.bills()).single.reminder, 1);
        expect((await plans.bills()).single.manual, isTrue);
      }
      json['data']['goal_entries'][0]['goal_id'] = 'missing';
      expect(
        () => KyatFlowBackupDocument.fromJson(json),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );
  testWidgets(
    'Home opens planning and records a manual bill without changing navigation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await db.initialize();
      await add();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseHelperProvider.overrideWithValue(db)],
          child: const KyatFlowApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_planning')));
      await tester.pumpAndSettle();
      expect(find.text('Financial planning'), findsOneWidget);
      await tester.ensureVisible(find.text('Power'));
      await tester.tap(find.text('Power'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record payment now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect((await db.getTransactions()).single['amount'], 100.25);
      await tester.tap(find.text('Monthly comparison'));
      await tester.pumpAndSettle();
      expect(find.text('Projected month-end spending'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
  test(
    'upgrading version 7 keeps balances, limits and automatic schedules',
    () async {
      final dir = await Directory.systemTemp.createTemp('kyat-migration-');
      final legacy = DatabaseHelper.forTesting(
        databaseFactory: databaseFactoryFfiNoIsolate,
        databasePath: '${dir.path}/old.db',
        clock: () => now,
      );
      try {
        await legacy.saveWallet(id: 'cash', name: 'Cash', opening: 500);
        await legacy.insertBudget(
          categoryId: 1,
          amountLimit: 200,
          month: 1,
          year: 2027,
        );
        await legacy.insertRecurringRule(
          name: 'Rent',
          amount: 100,
          categoryId: 4,
          type: 'expense',
          frequency: 'monthly',
          firstDue: jan,
        );
        final conn = await legacy.database;
        for (final table in ['goal_entries', 'goals', 'template_lines']) {
          await conn.execute('DROP TABLE $table');
        }
        for (final col in [
          'manual',
          'reminder_days',
          'next_amount_minor',
          'once_only',
        ]) {
          await conn.execute('ALTER TABLE recurring_rules DROP COLUMN $col');
        }
        await conn.execute('ALTER TABLE budgets DROP COLUMN carried_minor');
        await conn.setVersion(7);
        await legacy.close();
        final migrated = Planning(legacy);
        expect((await migrated.bills()).single.manual, isFalse);
        expect((await migrated.goals()), isEmpty);
        await RecurringTransactionService(
          databaseHelper: legacy,
        ).executeDueTransactions();
        expect((await legacy.getWallets()).single.balanceMinor, 40000);
        expect(
          (await legacy.getBudgetProgress(
            month: 1,
            year: 2027,
          )).single['carried_minor'],
          0,
        );
        expect((await migrated.bills()).single.due, feb);
      } finally {
        await legacy.close();
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'version 4 backup defaults to automatic rules and no reservations',
    () async {
      await add(due: feb);
      await db.insertBudget(
        categoryId: 1,
        amountLimit: 100,
        month: 1,
        year: 2027,
      );
      final json = jsonDecode(
        jsonEncode(
          KyatFlowBackupDocument(
            generatedAt: now,
            snapshot: await db.getBackupSnapshot(),
          ).toJson(),
        ),
      );
      json['format_version'] = 4;
      json['database_schema_version'] = 7;
      final data = json['data'];
      for (final key in planningTables) {
        data.remove(key);
      }
      for (final key in [
        'manual',
        'once_only',
        'next_amount_minor',
        'reminder_days',
      ]) {
        data['recurring_rules'][0].remove(key);
      }
      data['budgets'][0].remove('carried_minor');
      await db.restoreBackupSnapshot(
        KyatFlowBackupDocument.fromJson(json).snapshot,
        mode: DatabaseRestoreMode.replace,
      );
      expect((await plans.bills()).single.manual, isFalse);
      expect((await plans.bills()).single.reminder, isNull);
      expect(await plans.goals(), isEmpty);
      expect((await plans.preview(feb)).single.limit, 10000);
    },
  );
  test(
    'failed automatic posting rolls back both new and reconfigured bills',
    () async {
      await (await db.database).execute(
        "CREATE TRIGGER fail_post BEFORE INSERT ON transactions BEGIN SELECT RAISE(ABORT,'fail'); END",
      );
      await expectLater(add(manual: false), throwsA(isA<DatabaseException>()));
      expect(await plans.bills(), isEmpty);
      await add();
      final b = (await plans.bills()).single;
      await expectLater(
        plans.configure(b, manual: false),
        throwsA(isA<DatabaseException>()),
      );
      expect((await plans.bills()).single.manual, isTrue);
      expect(await db.getTransactions(), isEmpty);
    },
  );
  test(
    'overdue dates count month ends and do not exhaust reminder slots',
    () async {
      await add(due: DateTime(2024, 1, 31), reminder: 0);
      final b = (await plans.bills()).single;
      expect(b.countBefore(DateTime(2024, 2, 29)), 1);
      expect(b.countBefore(DateTime(2024, 3, 1)), 2);
      expect(b.countBefore(DateTime(2024, 3, 31)), 2);
      await add(frequency: 'daily', due: DateTime(2023), reminder: 0);
      final alerts = BillReminders.times(await plans.bills(), now);
      expect(alerts, hasLength(60));
      expect(alerts.first, DateTime(2027, 1, 11, 9).millisecondsSinceEpoch);
    },
  );
  testWidgets(
    'Burmese planning allows previewing and applying a rollover on a small screen',
    (tester) async {
      tester.view.physicalSize = const Size(340, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await db.initialize();
      await db.insertBudget(
        categoryId: 1,
        amountLimit: 125,
        month: 12,
        year: 2026,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(db),
            languageProvider.overrideWith((ref) => 'my'),
          ],
          child: const KyatFlowApp(),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('open_planning')));
      expect(find.text(myanmar['Financial planning']!), findsOneWidget);
      await tap(find.text(myanmar['Budget templates']!));
      await tap(find.text(myanmar['Copy previous month']!));
      await tap(find.byType(SwitchListTile));
      await tap(find.text(myanmar['Apply']!));
      expect(
        (await db.getBudgetProgress(
          year: 2027,
          month: 1,
        )).single['amount_limit'],
        250,
      );
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
  test(
    'merging a paid bill clears the local reminder without charging again',
    () async {
      await add(frequency: 'once', due: feb, reminder: 1);
      final unpaid = await db.getBackupSnapshot();
      final original = (await plans.bills()).single;
      await plans.resolve(original, payment: original.amount);
      final paid = await db.getBackupSnapshot();
      await db.restoreBackupSnapshot(unpaid, mode: DatabaseRestoreMode.replace);
      expect(await plans.bills(), hasLength(1));
      await db.restoreBackupSnapshot(paid, mode: DatabaseRestoreMode.merge);
      expect(await plans.bills(), isEmpty);
      expect((await plans.report(jan)).spent, original.amount);
      await run();
      expect(await db.getTransactions(), hasLength(1));
    },
  );

  test(
    'a transfer counts only its fee toward spending and budget pace',
    () async {
      await db.saveWallet(id: 'cash', name: 'Cash', opening: 1000);
      final wallet = await db.saveWallet(name: 'Bank', opening: 0);
      await db.transfer(from: 'cash', to: wallet, amount: 400, fee: 2.25);
      final fee = (await db.getCategories()).singleWhere(
        (c) => c['name'] == 'Transfer fees',
      );
      await db.insertBudget(
        categoryId: fee['id'] as int,
        amountLimit: 5,
        month: 1,
        year: 2027,
      );
      final report = await plans.report(jan);
      expect(report.spent, 225);
      expect(report.categories['Transfer fees'], 225);
      expect(report.remaining, 275);
      expect(report.pace(report.budgets.values.single.spent), 698);
      expect(report.expected, 0);
    },
  );
}
