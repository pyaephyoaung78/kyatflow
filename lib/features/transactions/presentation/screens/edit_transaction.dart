import '../../../wallets/wallets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/finance_entry_route.dart';
import '../../domain/entities/transaction_entry.dart';
import '../models/transaction_category_option.dart';
import '../providers/transaction_providers.dart';
import '../utils/category_icon_mapper.dart';
import 'transaction_entry_screen.dart';

/// Keep the original category selectable even when it has since been archived.
Future<void> editTransaction(
  BuildContext context,
  WidgetRef ref,
  TransactionEntry transaction, {
  bool duplicate = false,
}) async {
  if (transaction.id < 0) {
    await openWallets(context, eventId: -transaction.id);
    return;
  }
  final categories = await ref
      .read(transactionRepositoryProvider)
      .getCategories(includeArchived: true);
  if (!context.mounted) return;

  final options = categories
      .where(
        (category) =>
            !category.isArchived ||
            (!duplicate && category.id == transaction.categoryId),
      )
      .map(
        (category) => TransactionCategoryOption(
          id: category.id,
          name: category.name,
          icon: categoryIconFromKey(category.icon),
          color: Color(category.color),
          type: category.type,
        ),
      )
      .toList(growable: false);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  await Navigator.of(context).push<bool>(
    FinanceEntryRoute(
      reduceMotion: reduceMotion,
      builder: (_) => RiverpodTransactionEntryScreen(
        categories: options,
        initialTransaction: transaction,
        duplicate: duplicate,
      ),
    ),
  );
}
