enum TransactionType {
  income,
  expense;

  String get databaseValue => name;

  static TransactionType fromDatabase(String value) {
    return switch (value) {
      'income' => TransactionType.income,
      'expense' => TransactionType.expense,
      _ => throw FormatException('Unknown transaction type: $value'),
    };
  }
}

/// A transaction that has already been persisted.
class TransactionEntry {
  const TransactionEntry({
    required this.id,
    this.walletId = 'cash',
    this.walletName,
    required this.amount,
    required this.type,
    required this.categoryId,
    required this.timestamp,
    this.note,
    this.categoryName,
    this.categoryIcon,
    this.categoryColor,
  });

  final int id;
  final String walletId;
  final String? walletName;
  final double amount;
  final TransactionType type;
  final int categoryId;
  final DateTime timestamp;
  final String? note;
  final String? categoryName;
  final String? categoryIcon;
  final int? categoryColor;

  TransactionDraft toDraft() {
    return TransactionDraft(
      walletId: walletId,
      walletName: walletName,
      amount: amount,
      type: type,
      categoryId: categoryId,
      timestamp: timestamp,
      note: note,
    );
  }
}

/// Values needed to create or replace a transaction.
class TransactionDraft {
  const TransactionDraft({
    this.walletId = 'cash',
    this.walletName,
    required this.amount,
    required this.type,
    required this.categoryId,
    required this.timestamp,
    this.note,
  });

  final String walletId;
  final String? walletName;
  final double amount;
  final TransactionType type;
  final int categoryId;
  final DateTime timestamp;
  final String? note;
}
