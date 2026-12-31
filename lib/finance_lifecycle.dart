import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/planning/reminders.dart';
import 'core/language.dart';
import 'core/database/database_helper.dart';
import 'features/recurring/data/services/recurring_transaction_service.dart';
import 'features/recurring/presentation/providers/recurring_rule_providers.dart';
import 'features/transactions/presentation/providers/transaction_providers.dart';

/// One foreground timer for the next financial event or local midnight.
/// Recompute on resume because suspended apps can miss timers or change zones.
class FinanceLifecycle extends ConsumerStatefulWidget {
  const FinanceLifecycle({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<FinanceLifecycle> createState() => _FinanceLifecycleState();
}

class _FinanceLifecycleState extends ConsumerState<FinanceLifecycle>
    with WidgetsBindingObserver {
  late final DatabaseHelper _database;
  Timer? _timer;
  final _reminders = BillReminders();
  bool _foreground = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _database = ref.read(databaseHelperProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_schedule());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _timer?.cancel();
    _generation++;
    if (_foreground) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      final result = await RecurringTransactionService(
        databaseHelper: _database,
      ).executeDueTransactions();
      // A scheduled entry, date or time zone can change without a DB write.
      if (result.rulesExecuted == 0) _database.notifyFinanceChanged();
    } catch (error) {
      debugPrint('Could not refresh recurring entries: $error');
      _database.notifyFinanceChanged();
    }
    if (mounted) await _schedule();
  }

  Future<void> _schedule() async {
    if (!mounted) return;
    unawaited(
      _reminders.refresh(_database, ref.read(languageProvider) == 'my'),
    );
    if (!_foreground) return;
    final generation = ++_generation;
    _timer?.cancel();
    final now = _database.clock();
    var next = DateTime(now.year, now.month, now.day + 1);
    try {
      final event = await _database.nextFinancialEvent(now);
      if (event != null && event.isBefore(next)) next = event;
    } catch (error) {
      debugPrint('Could not load upcoming entries: $error');
      next = now.add(const Duration(minutes: 1));
    }
    if (!mounted || generation != _generation) return;
    _timer = Timer(next.difference(_database.clock()), _refresh);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(languageProvider, (_, _) => unawaited(_schedule()));
    ref.listen(transactionRevisionProvider, (_, _) => unawaited(_schedule()));
    ref.listen(recurringRevisionProvider, (_, _) => unawaited(_schedule()));
    return widget.child;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }
}
