import 'package:kyatflow/features/wallets/wallets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyatflow/features/budgets/presentation/providers/budget_providers.dart';
import 'package:kyatflow/features/transactions/domain/entities/transaction_category.dart';
import 'package:kyatflow/features/transactions/domain/entities/transaction_entry.dart';
import 'package:kyatflow/features/transactions/presentation/providers/transaction_providers.dart';
import 'package:kyatflow/main.dart';

import '../../support/finance_fixtures.dart';

void main() {
  for (final fromHistory in [false, true]) {
    testWidgets(
      'editing from ${fromHistory ? 'History' : 'Home'} retains the original archived category',
      (tester) async {
        final repository = _ArchivedFoodRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              walletsProvider.overrideWith((ref) async => const []),
              transactionRepositoryProvider.overrideWithValue(repository),
              budgetRepositoryProvider.overrideWithValue(
                TestBudgetRepository(),
              ),
            ],
            child: const KyatFlowApp(),
          ),
        );
        await tester.pumpAndSettle();
        if (fromHistory) {
          await tester.tap(find.byKey(const ValueKey('ledger_tab')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Food').first);
        await tester.pumpAndSettle();
        if (fromHistory) {
          await tester.tap(find.text('Edit transaction'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Old bills'), findsNothing);
        final save = find.byKey(const ValueKey('save_transaction'));
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(repository.saved?.categoryId, 2);
        expect(repository.saved?.timestamp, repository.originalTime);
      },
    );
  }
}

class _ArchivedFoodRepository extends TestTransactionRepository {
  TransactionEntry? saved;
  final originalTime = DateTime(2026, 6, 3, 9, 12, 45, 123);

  @override
  Future<List<TransactionCategory>> getCategories({
    bool includeArchived = false,
  }) async => [
    if (includeArchived)
      for (final id in [2, 3])
        TransactionCategory(
          id: id,
          name: id == 2 ? 'Food' : 'Old bills',
          icon: 'food',
          color: 0xFF000000,
          type: TransactionType.expense,
          isArchived: true,
        ),
  ];

  List<TransactionEntry> get entries => [
    TransactionEntry(
      id: 2,
      amount: 250,
      type: TransactionType.expense,
      categoryId: 2,
      timestamp: originalTime,
      categoryName: 'Food',
    ),
  ];

  @override
  Future<List<TransactionEntry>> getRecentTransactions({int limit = 5}) async =>
      entries;

  @override
  Future<List<TransactionEntry>> getLedgerTransactions({
    TransactionType? type,
    int? categoryId,
    required DateTime start,
    required DateTime end,
  }) async => entries;

  @override
  Future<void> edit(TransactionEntry transaction) async => saved = transaction;
}
