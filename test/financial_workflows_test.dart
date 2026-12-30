import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kyatflow/core/database/database_helper.dart';
import 'package:kyatflow/features/recurring/data/services/recurring_transaction_service.dart';
import 'package:kyatflow/features/budgets/presentation/providers/budget_providers.dart';
import 'package:kyatflow/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:kyatflow/features/transactions/data/repositories/sqlite_transaction_repository.dart';
import 'package:kyatflow/features/transactions/presentation/state/ledger_notifier.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory temp;
  late DatabaseHelper db, dest;
  late int expense, income;
  final dec = DateTime(2026, 12);
  final jan = DateTime(2027, 1);
  late DateTime now;
  setUp(() async {
    now = DateTime(2026, 12, 17, 12);
    temp = await Directory.systemTemp.createTemp('kyatflow_probe_');
    DatabaseHelper helper(String name) => DatabaseHelper.forTesting(
      databaseFactory: databaseFactoryFfi,
      clock: () => now,
      databasePath: '${temp.path}/$name.db',
    );
    db = helper('src');
    dest = helper('dest');
    expense = (await db.getCategories(type: 'expense')).first['id'] as int;
    income = (await db.getCategories(type: 'income')).first['id'] as int;
  });
  tearDown(() async {
    await db.close();
    await dest.close();
    await temp.delete(recursive: true);
  });
  Future<int> purchase(double amount) => db.insertTransaction(
    amount: amount,
    type: 'expense',
    categoryId: expense,
    timestamp: now,
  );
  Future<RecurringExecutionResult> runDue() => RecurringTransactionService(
    databaseHelper: db,
    clock: () => now,
  ).executeDueTransactions();
  test('future salary does not change available balance', () async {
    await db.insertTransaction(
      amount: 500000,
      type: 'income',
      categoryId: income,
      timestamp: jan,
    );
    final row = await db.getDashboardSummary(start: dec, end: jan);
    expect(row['total_income'], 0);
    expect(row['current_balance'], 0);
    expect(await db.getTransactionDetails(start: dec, end: jan), isEmpty);
  });
  test('merge and replace preserve distinct identical purchases', () async {
    await purchase(3500);
    await purchase(3500);
    final snapshot = await db.getBackupSnapshot();
    expect(snapshot.transactions.length, 2);
    await dest.restoreBackupSnapshot(snapshot, mode: DatabaseRestoreMode.merge);
    expect((await dest.getTransactions()).length, 2);
    final again = await dest.restoreBackupSnapshot(
      snapshot,
      mode: DatabaseRestoreMode.merge,
    );
    expect(again.transactionsAdded, 0);
    await dest.restoreBackupSnapshot(
      snapshot,
      mode: DatabaseRestoreMode.replace,
    );
    expect((await dest.getTransactions()).length, 2);
  });
  test('resuming skips paused dates by default', () async {
    final id = await db.insertRecurringRule(
      name: 'Music',
      amount: 12000,
      categoryId: expense,
      type: 'expense',
      frequency: 'monthly',
      firstDue: DateTime(2026, 10, 1),
      isActive: false,
    );
    expect((await runDue()).transactionsCreated, 0);
    await db.setRecurringRuleActive(id, active: true);
    expect((await runDue()).transactionsCreated, 0);
    expect((await runDue()).transactionsCreated, 0);
  });
  test('a watched budget follows a recurring write immediately', () async {
    await db.insertBudget(
      categoryId: expense,
      amountLimit: 50000,
      month: 12,
      year: 2026,
    );
    final scope = ProviderContainer(
      overrides: [databaseHelperProvider.overrideWithValue(db)],
    );
    addTearDown(scope.dispose);
    final budget = monthlyBudgetProgressProvider(dec);
    scope.listen(budget, (_, _) {});
    expect((await scope.read(budget.future)).single.actualSpent, 0);
    await db.insertRecurringRule(
      name: 'Mobile',
      amount: 12000,
      categoryId: expense,
      type: 'expense',
      frequency: 'monthly',
      firstDue: dec,
    );
    await runDue();
    await scope.pump();
    expect(
      (await db.getBudgetProgress(
        month: 12,
        year: 2026,
      )).single['actual_spent'],
      12000,
    );
    expect((await scope.read(budget.future)).single.actualSpent, 12000);
  });
  test('history can reach January after December rolls over', () async {
    var clock = now;
    final repo = SqliteTransactionRepository(db);
    final history = LedgerNotifier(repo, clock: () => clock);
    addTearDown(() {
      history.dispose();
      repo.dispose();
    });
    await history.refresh();
    clock = jan;
    await history.refresh();
    await history.showNextMonth();
    expect(history.state.activeMonth, jan);
    expect(history.state.canGoNext, false);
  });

  test(
    'future entries remain editable but do not count until exactly due',
    () async {
      final repo = SqliteTransactionRepository(db);
      addTearDown(repo.dispose);
      final due = now.add(const Duration(hours: 2));
      await purchase(0.1);
      await purchase(0.2);
      await db.insertBudget(
        categoryId: expense,
        amountLimit: 0.30,
        month: 12,
        year: 2026,
      );
      await db.insertTransaction(
        amount: 15,
        type: 'expense',
        categoryId: expense,
        timestamp: due,
      );
      await db.insertTransaction(
        amount: 25,
        type: 'income',
        categoryId: income,
        timestamp: due,
      );
      expect(await db.nextFinancialEvent(now), due);
      expect(await repo.getRecentTransactions(), hasLength(2));
      expect(
        await repo.getLedgerTransactions(start: dec, end: jan),
        hasLength(4),
      );
      final dashboard = await repo.getDashboardCashFlow(now);
      expect(dashboard.currentBalance, -0.30);
      expect(dashboard.totalIncome, 0);
      expect(dashboard.totalExpense, 0.30);
      expect((await repo.getMonthlyCashFlow(dec)).totalIncome, 0);
      expect(
        (await repo.getExpenseBreakdown(start: dec, end: jan)).single.amount,
        0.30,
      );
      final progress = (await db.getBudgetProgress(
        month: 12,
        year: 2026,
      )).single;
      expect(progress['actual_spent'], 0.30);
      expect(progress['warning_state'], 'warning');
      expect(progress['progress_percentage'], 100);
      now = due;
      expect(await db.nextFinancialEvent(now), isNull);
      expect((await repo.getDashboardCashFlow(now)).currentBalance, 9.70);
      expect((await repo.getMonthlyCashFlow(dec)).totalIncome, 25);
      expect(
        (await repo.getExpenseBreakdown(start: dec, end: jan)).single.amount,
        15.30,
      );
      expect(
        (await db.getBudgetProgress(
          month: 12,
          year: 2026,
        )).single['warning_state'],
        'exceeded',
      );
      expect(await repo.getRecentTransactions(), hasLength(4));
    },
  );

  test(
    'a merge cannot replay an edited purchase or a recurring occurrence',
    () async {
      final id = await purchase(200);
      await db.insertRecurringRule(
        name: 'Internet',
        amount: 50.12,
        categoryId: expense,
        type: 'expense',
        frequency: 'monthly',
        firstDue: dec,
      );
      final before = await db.getBackupSnapshot();
      await dest.restoreBackupSnapshot(
        before,
        mode: DatabaseRestoreMode.replace,
      );
      await db.updateTransaction(
        id: id,
        amount: 400,
        type: 'expense',
        categoryId: expense,
        timestamp: now,
      );
      await runDue();
      final after = await db.getBackupSnapshot();
      expect(
        after.transactions.first['uuid'],
        before.transactions.first['uuid'],
      );
      await dest.restoreBackupSnapshot(after, mode: DatabaseRestoreMode.merge);
      final result = await RecurringTransactionService(
        databaseHelper: dest,
      ).executeDueTransactions();
      expect(result.transactionsCreated, 0);
      expect((await dest.getTransactions()).map((row) => row['amount']), [
        200,
        50.12,
      ]);
    },
  );

  test(
    'explicit catch-up posts missed dates once, including month ends',
    () async {
      final id = await db.insertRecurringRule(
        name: 'Rent',
        amount: 100,
        categoryId: expense,
        type: 'expense',
        frequency: 'monthly',
        firstDue: DateTime(2026, 8, 31),
        isActive: false,
      );
      await db.setRecurringRuleActive(id, active: true, catchUp: true);
      expect((await runDue()).transactionsCreated, 4);
      expect((await runDue()).transactionsCreated, 0);
      expect(
        (await db.getRecurringRules()).single['next_due'],
        DateTime(2026, 12, 31).millisecondsSinceEpoch,
      );
    },
  );

  test('resuming in the editor keeps today and skips earlier dates', () async {
    final first = DateTime(2026, 10, 17);
    final id = await db.insertRecurringRule(
      name: 'Rent',
      amount: 100,
      categoryId: expense,
      type: 'expense',
      frequency: 'monthly',
      firstDue: first,
      isActive: false,
    );
    await db.updateRecurringRule(
      id: id,
      name: 'Rent',
      amount: 105,
      categoryId: expense,
      type: 'expense',
      frequency: 'monthly',
      firstDue: first,
      isActive: true,
    );
    expect((await runDue()).transactionsCreated, 1);
    expect(
      (await db.getTransactions()).single['timestamp'],
      DateTime(2026, 12, 17).millisecondsSinceEpoch,
    );
  });

  test(
    'recurring income refreshes watched budget income after commit',
    () async {
      final scope = ProviderContainer(
        overrides: [databaseHelperProvider.overrideWithValue(db)],
      );
      addTearDown(scope.dispose);
      final provider = monthlyBudgetIncomeProvider(dec);
      scope.listen(provider, (_, _) {});
      expect(await scope.read(provider.future), 0);
      await db.insertRecurringRule(
        name: 'Salary',
        amount: 100,
        categoryId: income,
        type: 'income',
        frequency: 'monthly',
        firstDue: dec,
      );
      await runDue();
      await scope.pump();
      expect(await scope.read(provider.future), 100);
    },
  );

  test(
    'month rollover preserves historical months and explicit date filters',
    () async {
      final repo = SqliteTransactionRepository(db);
      final history = LedgerNotifier(repo, clock: () => now);
      addTearDown(() {
        history.dispose();
        repo.dispose();
      });
      await history.showPreviousMonth();
      await history.setCategory(expense);
      now = jan;
      await history.refresh();
      expect(history.state.activeMonth, DateTime(2026, 11));
      expect(history.state.latestMonth, jan);
      expect(history.state.categoryId, expense);
      await history.setDateRange(dec, dec);
      now = DateTime(2027, 2);
      await history.refresh();
      expect(history.state.queryStart, dec);
      expect(history.state.queryEnd, DateTime(2026, 12, 2));
    },
  );

  test(
    'relative date filters follow midnight while custom dates stay fixed',
    () async {
      final repo = SqliteTransactionRepository(db);
      final history = LedgerNotifier(repo, clock: () => now);
      addTearDown(() {
        history.dispose();
        repo.dispose();
      });
      await history.showToday();
      now = jan;
      await history.refresh();
      expect(history.state.queryStart, jan);
      await history.showLastSevenDays();
      now = DateTime(2027, 1, 2);
      await history.refresh();
      expect(history.state.queryStart, DateTime(2026, 12, 27));
      expect(history.state.queryEnd, DateTime(2027, 1, 3));
      await history.setDateRange(dec, dec);
      now = DateTime(2027, 1, 3);
      await history.refresh();
      expect(history.state.queryStart, dec);
    },
  );

  test(
    'skipping a long pause preserves the original weekday and time',
    () async {
      final first = DateTime(2001, 1, 1, 9, 30);
      final id = await db.insertRecurringRule(
        name: 'Bus',
        amount: 100,
        categoryId: expense,
        type: 'expense',
        frequency: 'weekly',
        firstDue: first,
        isActive: false,
      );
      await db.setRecurringRuleActive(id, active: true);
      expect((await runDue()).transactionsCreated, 0);
      expect(
        (await db.getRecurringRules()).single['next_due'],
        DateTime(2026, 12, 21, 9, 30).millisecondsSinceEpoch,
      );
    },
  );
}
