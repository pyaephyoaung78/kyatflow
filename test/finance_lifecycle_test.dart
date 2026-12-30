import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyatflow/core/database/database_helper.dart';
import 'package:kyatflow/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:kyatflow/finance_lifecycle.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  testWidgets('foreground timer and resume post due entries only once', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 31, 23, 58);
    final db = DatabaseHelper.forTesting(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
      clock: () => now,
    );
    addTearDown(db.close);
    await tester.runAsync(() async {
      final category =
          (await db.getCategories(type: 'expense')).first['id'] as int;
      await db.insertRecurringRule(
        name: 'Daily',
        amount: 7,
        categoryId: category,
        type: 'expense',
        frequency: 'daily',
        firstDue: DateTime(2027, 1),
      );
      await db.insertTransaction(
        amount: 5,
        type: 'expense',
        categoryId: category,
        timestamp: DateTime(2026, 12, 31, 23, 59),
      );
    });
    final container = ProviderContainer(
      overrides: [databaseHelperProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FinanceLifecycle(child: SizedBox.shrink()),
      ),
    );
    container.listen(dashboardStateProvider, (_, _) {});
    container.listen(ledgerStateProvider, (_, _) {});
    // SQLite initialization and the Flutter test clock run in separate zones.
    Future<void> flushDatabase() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
    }

    double balance() =>
        container.read(dashboardStateProvider).summary.currentBalance;
    await flushDatabase();
    expect(balance(), 0);
    now = DateTime(2026, 12, 31, 23, 59);
    await tester.pump(const Duration(minutes: 1));
    await flushDatabase();
    expect(balance(), -5);
    now = DateTime(2027, 1);
    await tester.pump(const Duration(minutes: 1));
    await flushDatabase();
    expect(balance(), -12);
    expect(container.read(ledgerStateProvider).activeMonth, now);
    expect(container.read(dashboardStateProvider).summary.totalExpense, 7);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2027, 1, 2);
    await tester.pump(const Duration(days: 1));
    await flushDatabase();
    expect(balance(), -12);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await flushDatabase();
    expect(balance(), -19);
    expect(await tester.runAsync(db.getTransactions), hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
