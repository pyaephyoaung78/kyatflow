import '../../domain/entities/transaction_entry.dart';

class TransactionModel {
  const TransactionModel({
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

  factory TransactionModel.fromMap(Map<String, Object?> map) {
    return TransactionModel(
      id: map['id'] as int,
      walletId: map['wallet_id'] as String? ?? 'cash',
      walletName: map['wallet_name'] as String?,
      amount: (map['amount'] as num).toDouble(),
      type: map['type'] as String,
      categoryId: map['category_id'] as int,
      timestamp: map['timestamp'] as int,
      note: map['note'] as String?,
      categoryName: map['category_name'] as String?,
      categoryIcon: map['category_icon'] as String?,
      categoryColor: map['category_color'] as int?,
    );
  }

  final int id;
  final String walletId;
  final String? walletName;
  final double amount;
  final String type;
  final int categoryId;
  final int timestamp;
  final String? note;
  final String? categoryName;
  final String? categoryIcon;
  final int? categoryColor;

  TransactionEntry toEntity() {
    return TransactionEntry(
      id: id,
      walletId: walletId,
      walletName: walletName,
      amount: amount,
      type: TransactionType.fromDatabase(type),
      categoryId: categoryId,
      timestamp: DateTime.fromMillisecondsSinceEpoch(timestamp),
      note: note,
      categoryName: categoryName,
      categoryIcon: categoryIcon,
      categoryColor: categoryColor,
    );
  }
}
