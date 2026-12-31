part of 'planning_screen.dart';

final _reports = FutureProvider.autoDispose
    .family<(MonthReport, MonthReport), DateTime>((ref, month) async {
      ref.watch(transactionRevisionProvider);
      ref.watch(recurringRevisionProvider);
      ref.watch(monthlyBudgetProgressProvider(month));
      final repo = ref.watch(_planning);
      return (await repo.report(month), await repo.report(monthOf(month, -1)));
    });

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});
  @override
  ConsumerState<ReportScreen> createState() => _ReportState();
}

class _ReportState extends ConsumerState<ReportScreen> {
  DateTime? selected;
  @override
  Widget build(BuildContext context) {
    final current = monthOf(ref.watch(databaseHelperProvider).clock());
    final month = selected ?? current;
    final data = ref.watch(_reports(month));
    final wallets = ref.watch(walletsProvider).value;
    final report = data.value?.$1, previous = data.value?.$2;
    return _page(context, 'Monthly comparison', [
      Row(
        children: [
          IconButton(
            tooltip: context.tr('Previous month'),
            onPressed: () => setState(() => selected = monthOf(month, -1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              context.tr(formatMonth(month)),
              textAlign: TextAlign.center,
              style: AppTheme.section,
            ),
          ),
          IconButton(
            tooltip: context.tr('Next month'),
            onPressed: month == current
                ? null
                : () => setState(() => selected = monthOf(month, 1)),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      _gap,
      if (data.hasError)
        _retry(context, () => ref.invalidate(_reports(month)))
      else if (report == null || previous == null)
        const FinanceLoading()
      else ...[
        if (month == current) ...[
          Container(
            decoration: BoxDecoration(
              color: AppTheme.accentSoft,
              borderRadius: BorderRadius.circular(AppTheme.radius),
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('Projected month-end spending'),
                  style: AppTheme.caption,
                ),
                Text(
                  _money(context, report.forecast),
                  style: Theme.of(
                    context,
                  ).textTheme.headlineSmall?.copyWith(color: AppTheme.accent),
                ),
                _gap,
                LinearProgressIndicator(value: report.days / report.length),
                const SizedBox(height: 8),
                Text(
                  '${report.days} / ${report.length} ${context.tr('days')} · ${context.tr('Estimate based on daily spending, at least the amount spent plus outstanding commitments.')}',
                  style: AppTheme.caption,
                ),
              ],
            ),
          ),
          _gap,
          SurfaceGroup(
            children: [
              _line(context, 'Income received', report.income),
              _line(context, 'Income still expected', report.expected),
              _line(context, 'Actual spending', report.spent),
              _line(context, 'Bills and scheduled expenses', report.committed),
              _line(context, 'Total planned budget', report.planned),
              _line(context, 'Remaining category limits', report.remaining),
              if (wallets != null)
                _line(
                  context,
                  'Current balance',
                  wallets.fold<int>(0, (a, w) => a + w.balanceMinor),
                  bold: true,
                ),
            ],
          ),
          _gap,
          for (final item in report.budgets.values)
            if (report.pace(item.spent) > item.limit)
              ListTile(
                leading: const Icon(Icons.trending_up, color: AppTheme.warning),
                title: Text(context.categoryLabel(item.name)),
                subtitle: Text(
                  '${context.tr('Projected over budget')} · ${_money(context, report.pace(item.spent) - item.limit)}',
                ),
              ),
        ],
        Text(
          '${context.tr(formatMonth(report.month))} / ${context.tr(formatMonth(previous.month))}',
          style: AppTheme.section,
        ),
        if (month == current)
          Text(
            context.tr('Month to date compared with the full previous month.'),
            style: AppTheme.caption,
          ),
        _gap,
        SurfaceGroup(
          children: [
            _comparison(context, 'Income', report.income, previous.income),
            _comparison(context, 'Expense', report.spent, previous.spent),
            _comparison(
              context,
              'Net cash flow',
              report.income - report.spent,
              previous.income - previous.spent,
            ),
            _comparison(
              context,
              'Daily average',
              (report.spent / report.days).round(),
              (previous.spent / previous.days).round(),
            ),
          ],
        ),
        _gap,
        const SectionHeading('Spending by category'),
        if (report.categories.isEmpty && previous.categories.isEmpty)
          Text(
            context.tr('No expenses in this period'),
            style: AppTheme.caption,
          )
        else
          SurfaceGroup(
            children: [
              for (final name in {
                ...report.categories.keys,
                ...previous.categories.keys,
              })
                _comparison(
                  context,
                  context.categoryLabel(name),
                  report.categories[name] ?? 0,
                  previous.categories[name] ?? 0,
                  category: true,
                ),
            ],
          ),
      ],
    ]);
  }

  Widget _comparison(
    BuildContext c,
    String label,
    int current,
    int previous, {
    bool category = false,
  }) {
    final diff = current - previous;
    return ListTile(
      title: Text(category ? label : c.tr(label)),
      subtitle: Text(
        '${_money(c, current)} / ${_money(c, previous)}\n${context.tr('Change')} · ${diff > 0 ? '+' : ''}${_money(c, diff)}${previous <= 0 ? '' : ' (${(diff * 100 / previous).toStringAsFixed(1)}%)'}',
      ),
    );
  }
}
