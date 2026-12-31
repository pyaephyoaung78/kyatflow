import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/language.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/finance_widgets.dart';
import '../transactions/presentation/providers/transaction_providers.dart';
import '../transactions/presentation/utils/finance_formatters.dart';
import '../recurring/presentation/providers/recurring_rule_providers.dart';
import '../budgets/presentation/providers/budget_providers.dart';
import '../wallets/wallets_screen.dart';
import 'planning.dart';
import 'reminders.dart';

part 'bill_editor.dart';
part 'goals_screen.dart';
part 'budget_tools.dart';
part 'report_screen.dart';

final _planning = Provider(
  (ref) => Planning(ref.watch(databaseHelperProvider)),
);
final _bills = FutureProvider.autoDispose((ref) {
  ref.watch(recurringRevisionProvider);
  ref.watch(transactionRevisionProvider);
  return ref.watch(_planning).bills();
});
final _gap = const SizedBox(height: 16);
String _money(BuildContext c, int n) =>
    formatMoney(n / 100, currencyCode: c.tr('Mmk'));
String _date(BuildContext c, DateTime d) => c.tr(formatFullDate(d));
String _amountText(int minor) =>
    (minor / 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');
int? _parse(String raw) {
  final s = asciiDigits(raw.trim());
  if (!RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d{1,2})?$').hasMatch(s)) {
    return null;
  }
  final n = double.tryParse(s.replaceAll(',', ''));
  if (n == null || !n.isFinite || n <= 0 || n > Money.maxMinor / 100) {
    return null;
  }
  return Money.positiveMinor(n);
}

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => screen));
void _message(BuildContext c, String key) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(c.tr(key))));
Widget _page(
  BuildContext c,
  String title,
  List<Widget> children, {
  List<Widget>? actions,
}) => Scaffold(
  appBar: AppBar(title: Text(c.tr(title)), actions: actions),
  body: SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
          children: children,
        ),
      ),
    ),
  ),
);
Widget _line(BuildContext c, String label, int n, {bool bold = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(c.tr(label))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              _money(c, n),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontFeatures: AppTheme.numbers,
                color: n < 0
                    ? AppTheme.expense
                    : bold
                    ? AppTheme.accent
                    : AppTheme.ink,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
Widget _number(
  BuildContext c,
  TextEditingController controller,
  String label,
) => TextField(
  controller: controller,
  keyboardType: const TextInputType.numberWithOptions(decimal: true),
  decoration: InputDecoration(labelText: c.tr(label), suffixText: c.tr('Mmk')),
);
Widget _retry(BuildContext c, VoidCallback retry) =>
    TextButton(onPressed: retry, child: Text(c.tr('Try again')));
Future<bool> _confirm(
  BuildContext c,
  String title,
  String description,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(c.tr(title)),
        content: Text(c.tr(description)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(c.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(c.tr(action)),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> _prompt(
  BuildContext c,
  String title, {
  bool money = false,
  String? hint,
}) async {
  var input = '';
  return showDialog<String>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(c.tr(title)),
      content: TextField(
        autofocus: true,
        onChanged: (s) => input = s.trim(),
        keyboardType: money
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          hintText: hint,
          suffixText: money ? c.tr('Mmk') : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(c.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, input),
          child: Text(c.tr('Save')),
        ),
      ],
    ),
  );
}

class PlanningLink extends ConsumerWidget {
  const PlanningLink({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bills = ref.watch(_bills).value ?? [];
    final now = ref.watch(databaseHelperProvider).clock();
    final end = DateTime(now.year, now.month, now.day + 7);
    final count = bills.fold<int>(0, (n, bill) => n + bill.countBefore(end));
    return TextButton.icon(
      key: const ValueKey('open_planning'),
      onPressed: () => _push(context, const PlanningScreen()),
      icon: const Icon(Icons.event_note_outlined, size: 20),
      label: Text(
        count == 0
            ? context.tr('Bills & savings')
            : '${context.tr('Bills due')} · $count   ›',
      ),
    );
  }
}

class PlanningScreen extends ConsumerStatefulWidget {
  const PlanningScreen({super.key});
  @override
  ConsumerState<PlanningScreen> createState() => _PlanningScreenState();
}

class _PlanningScreenState extends ConsumerState<PlanningScreen> {
  int days = 30;
  @override
  Widget build(BuildContext context) {
    final now = ref.watch(databaseHelperProvider).clock();
    final today = dayOf(now),
        end = DateTime(now.year, now.month, now.day + days);
    final wallets = ref.watch(walletsProvider);
    final state = ref.watch(_bills);
    final bills = state.value ?? [];
    final shown = bills.where((b) => days == 0 || b.due.isBefore(end));
    final total = shown.fold<int>(
      0,
      (sum, b) => sum + (days == 0 ? b.nextAmount : b.totalBefore(end)),
    );
    final balance = wallets.value?.fold<int>(
      0,
      (sum, w) => sum + w.balanceMinor,
    );
    return _page(context, 'Financial planning', [
      SurfaceGroup(
        children: [
          ListTile(
            leading: const Icon(Icons.savings_outlined, color: AppTheme.accent),
            title: Text(context.tr('Savings goals')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _push(context, const GoalsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.insights, color: AppTheme.accent),
            title: Text(context.tr('Monthly comparison')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _push(context, const ReportScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.copy_outlined, color: AppTheme.accent),
            title: Text(context.tr('Budget templates')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _push(context, BudgetTools(month: monthOf(now))),
          ),
        ],
      ),
      _gap,
      Row(
        children: [
          Expanded(
            child: Text(context.tr('Upcoming bills'), style: AppTheme.section),
          ),
          TextButton.icon(
            onPressed: () => _push(context, const BillEditor()),
            icon: const Icon(Icons.add),
            label: Text(context.tr('Add bill')),
          ),
        ],
      ),
      _gap,
      FinanceSegments<int>(
        value: days,
        labels: const {7: '7 days', 30: '30 days', 0: 'All'},
        onChanged: (n) => setState(() => days = n),
        keyPrefix: 'bill_range',
      ),
      _gap,
      if (state.hasError)
        _retry(context, () => ref.invalidate(_bills))
      else if (!state.hasValue)
        const FinanceLoading()
      else if (shown.isEmpty)
        Text(
          context.tr('No bills due in this period.'),
          style: AppTheme.caption,
        )
      else ...[
        SurfaceGroup(
          children: [
            _line(
              context,
              days == 0 ? 'Next payments' : 'Bills due',
              total,
              bold: true,
            ),
            if (balance != null)
              _line(context, 'Balance after bills', balance - total),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          context.tr(
            days == 0
                ? 'One upcoming payment per schedule.'
                : 'Includes overdue bills and repeats. Other income and spending excluded.',
          ),
          style: AppTheme.caption,
        ),
        _gap,
        SurfaceGroup(
          children: [
            for (final bill in shown)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 6,
                  horizontal: 16,
                ),
                title: Text(
                  bill.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  [
                    _money(context, bill.nextAmount),
                    [
                      if (bill.due.isBefore(today))
                        context.tr('Overdue')
                      else if (dayOf(bill.due) == today)
                        context.tr('Today'),
                      _date(context, bill.due),
                    ].join(' · '),
                    [
                      bill.walletId == 'cash' && bill.wallet == 'Cash'
                          ? context.tr('Cash')
                          : bill.wallet,
                      context.tr(bill.manual ? 'Manual' : 'Automatic'),
                      if (days != 0 && bill.countBefore(end) > 1)
                        '× ${bill.countBefore(end)}',
                    ].join(' · '),
                  ].join('\n'),
                  style: TextStyle(
                    color: bill.due.isBefore(today)
                        ? AppTheme.expense
                        : AppTheme.secondary,
                  ),
                ),
                trailing: Icon(
                  bill.reminder == null
                      ? Icons.chevron_right
                      : Icons.notifications_active_outlined,
                  color: AppTheme.accent,
                ),
                onTap: () => _push(context, BillEditor(bill: bill)),
              ),
          ],
        ),
      ],
    ]);
  }
}
