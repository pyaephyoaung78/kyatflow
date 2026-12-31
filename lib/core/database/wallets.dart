part of 'database_helper.dart';

const cashWallet = <String, Object?>{
  'id': 'cash',
  'name': 'Cash',
  'opening_minor': 0,
  'is_default': 1,
};

class Wallet {
  const Wallet({
    required this.id,
    required this.name,
    required this.openingMinor,
    required this.balanceMinor,
    required this.isDefault,
  });
  final String id, name;
  final int openingMinor, balanceMinor;
  final bool isDefault;
}

// One row represents both sides of a transfer. An adjustment has no destination.
// Only fees flow through spending reports. Negative report IDs identify fees.
void _createWalletSchema(Batch batch) {
  batch.execute(
    'CREATE TABLE preferences (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  );
  batch.execute('''CREATE TABLE wallets (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL CHECK(length(trim(name))>0),
    opening_minor INTEGER NOT NULL,
    is_default INTEGER NOT NULL DEFAULT 0 CHECK(is_default IN (0,1))
  )''');
  batch.execute(
    'CREATE UNIQUE INDEX one_default ON wallets(is_default) WHERE is_default=1',
  );
  batch.insert('wallets', cashWallet);
  batch.execute('''CREATE TABLE wallet_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    uuid TEXT NOT NULL UNIQUE,
    source_id TEXT NOT NULL REFERENCES wallets(id),
    destination_id TEXT REFERENCES wallets(id),
    amount_minor INTEGER NOT NULL CHECK(amount_minor != 0),
    fee_minor INTEGER NOT NULL DEFAULT 0 CHECK(fee_minor>=0),
    fee_category_id INTEGER REFERENCES categories(id),
    timestamp INTEGER NOT NULL, note TEXT,
    CHECK((destination_id IS NULL AND fee_minor=0) OR
          (destination_id IS NOT NULL AND destination_id != source_id AND amount_minor>0)),
    CHECK((fee_minor=0) = (fee_category_id IS NULL))
  )''');
  batch.execute(
    'CREATE INDEX wallet_source ON wallet_events(source_id,timestamp)',
  );
  batch.execute(
    'CREATE INDEX wallet_destination ON wallet_events(destination_id,timestamp)',
  );
  batch.execute(
    'CREATE INDEX wallet_transactions ON transactions(wallet_id,timestamp)',
  );
  batch.execute('''CREATE VIEW financial_entries AS
    SELECT id,amount_minor,type,category_id,timestamp,note,wallet_id FROM transactions
    UNION ALL
    SELECT -id,fee_minor,'expense',fee_category_id,timestamp,note,source_id
    FROM wallet_events WHERE fee_minor>0''');
  batch.execute(
    '''CREATE VIEW wallet_postings AS
    SELECT wallet_id,timestamp,CASE WHEN type='income' THEN amount_minor ELSE -amount_minor END AS delta
      FROM transactions
    UNION ALL
    SELECT source_id,timestamp,CASE WHEN destination_id IS NULL THEN amount_minor ELSE -amount_minor-fee_minor END
      FROM wallet_events
    UNION ALL
    SELECT destination_id,timestamp,amount_minor FROM wallet_events WHERE destination_id IS NOT NULL''',
  );
}

extension WalletOperations on DatabaseHelper {
  Future<List<Wallet>> getWallets() async => _balances(await database, clock());

  Future<List<Wallet>> _balances(DatabaseExecutor db, DateTime now) async {
    final rows = await db.rawQuery(
      '''
      SELECT w.*,w.opening_minor + COALESCE(p.change,0) AS balance
      FROM wallets w LEFT JOIN (
        SELECT wallet_id, SUM(delta) AS change FROM wallet_postings
        WHERE timestamp<=? GROUP BY wallet_id
      ) p ON w.id=p.wallet_id ORDER BY w.is_default DESC,w.name COLLATE NOCASE,w.id
    ''',
      [now.millisecondsSinceEpoch],
    );
    return [
      for (final row in rows)
        Wallet(
          id: row['id'] as String,
          name: row['name'] as String,
          openingMinor: row['opening_minor'] as int,
          balanceMinor: row['balance'] as int,
          isDefault: row['is_default'] == 1,
        ),
    ];
  }

  Future<String> saveWallet({
    String? id,
    required String name,
    required num opening,
    bool makeDefault = false,
  }) async {
    final key = id ?? const Uuid().v4();
    if (name.trim().isEmpty) throw ArgumentError('Enter a wallet name');
    final values = {
      'name': name.trim(),
      'opening_minor': Money.minor(opening),
      if (makeDefault) 'is_default': 1,
    };
    await (await database).transaction((txn) async {
      if ((await txn.query(
        'wallets',
        where: 'name=? COLLATE NOCASE AND id<>?',
        whereArgs: [name.trim(), key],
      )).isNotEmpty) {
        throw ArgumentError('Wallet name already exists');
      }
      if (makeDefault) {
        await txn.update('wallets', {'is_default': 0}, where: 'is_default=1');
      }
      if (id == null) {
        await txn.insert('wallets', {'id': key, ...values});
      } else if (await txn.update(
            'wallets',
            values,
            where: 'id=?',
            whereArgs: [id],
          ) !=
          1) {
        throw StateError('Wallet no longer exists');
      }
    });
    notifyFinanceChanged();
    return key;
  }

  Future<void> transfer({
    required String from,
    required String to,
    required num amount,
    num fee = 0,
    String? note,
  }) async {
    final principal = Money.positiveMinor(amount);
    final charge = fee == 0 ? 0 : Money.positiveMinor(fee);
    if (from == to) throw ArgumentError('Choose different wallets');
    await (await database).transaction((txn) async {
      final now = clock();
      final wallets = await _balances(txn, now);
      final source = wallets.singleWhere((w) => w.id == from);
      if (source.balanceMinor < principal + charge) {
        throw StateError('Insufficient funds including fee');
      }
      int? category;
      if (charge > 0) {
        final rows = await txn.query(
          'categories',
          where: "type='expense' AND name='Transfer fees' COLLATE NOCASE",
          limit: 1,
        );
        category = rows.isEmpty
            ? await txn.insert('categories', {
                'name': 'Transfer fees',
                'type': 'expense',
                'icon': 'receipt_long',
                'color': 0xFF536DFE,
              })
            : rows.first['id'] as int;
      }
      await txn.insert('wallet_events', {
        'uuid': const Uuid().v4(),
        'source_id': from,
        'destination_id': to,
        'amount_minor': principal,
        'fee_minor': charge,
        'fee_category_id': category,
        'timestamp': now.millisecondsSinceEpoch,
        'note': note,
      });
    });
    notifyFinanceChanged();
  }

  Future<int> reconcile({
    required String walletId,
    required num actual,
    required int expectedMinor,
    String? note,
  }) async {
    final target = Money.minor(actual);
    final delta = await (await database).transaction((txn) async {
      final now = clock();
      final current = (await _balances(
        txn,
        now,
      )).singleWhere((w) => w.id == walletId).balanceMinor;
      if (current != expectedMinor) {
        throw StateError('Balance changed. Reopen and check again.');
      }
      final difference = target - current;
      if (difference != 0) {
        await txn.insert('wallet_events', {
          'uuid': const Uuid().v4(),
          'source_id': walletId,
          'amount_minor': difference,
          'timestamp': now.millisecondsSinceEpoch,
          'note': note,
        });
      }
      return difference;
    });
    if (delta != 0) notifyFinanceChanged();
    return delta;
  }

  Future<List<Map<String, Object?>>> walletEvents() async => (await database)
      .query('wallet_events', orderBy: 'timestamp DESC,id DESC');

  Future<void> undoWalletEvent(String uuid) async {
    await (await database).delete(
      'wallet_events',
      where: 'uuid=?',
      whereArgs: [uuid],
    );
    notifyFinanceChanged();
  }
}
