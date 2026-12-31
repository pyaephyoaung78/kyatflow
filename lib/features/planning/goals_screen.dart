part of 'planning_screen.dart';

final _goals = FutureProvider.autoDispose((ref) {
  ref.watch(transactionRevisionProvider);
  return ref.watch(_planning).goals();
});
const _goalIcons = {
  'Savings': Icons.savings_outlined,
  'Emergency fund': Icons.health_and_safety_outlined,
  'Education': Icons.school_outlined,
  'Laptop': Icons.laptop_mac,
  'Travel': Icons.flight_takeoff,
  'Home': Icons.home_outlined,
};

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(_goals);
    final wallets = ref.watch(walletsProvider).value;
    final now = ref.watch(databaseHelperProvider).clock();
    return _page(context, 'Savings goals', [
      Text(
        context.tr(
          'Savings are set aside within your wallet. Contributions and withdrawals do not change spending.',
        ),
        style: AppTheme.caption,
      ),
      _gap,
      if (goals.hasError)
        _retry(context, () => ref.invalidate(_goals))
      else if (!goals.hasValue)
        const FinanceLoading()
      else ...[
        if (wallets != null)
          for (final w in wallets)
            if (goals.requireValue.any((g) => g.walletId == w.id))
              _line(
                context,
                '${walletLabel(context, w)} · ${context.tr('Unallocated')}',
                w.balanceMinor -
                    goals.requireValue
                        .where((g) => g.walletId == w.id)
                        .fold<int>(0, (a, g) => a + g.saved),
              ),
        for (final g in goals.requireValue) ...[
          SurfaceGroup(
            children: [
              ListTile(
                leading: Icon(
                  _goalIcons[g.icon] ?? Icons.savings,
                  color: AppTheme.accent,
                ),
                title: Text(g.name),
                subtitle: Text(
                  [
                    g.walletId == 'cash' && g.wallet == 'Cash'
                        ? context.tr('Cash')
                        : g.wallet,
                    if (g.deadline != null) _date(context, g.deadline!),
                  ].join(' · '),
                ),
                trailing: IconButton(
                  tooltip: context.tr('Edit goal'),
                  onPressed: () => _push(context, _GoalEditor(goal: g)),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_money(context, g.saved)} / ${_money(context, g.target)}',
                      style: AppTheme.section,
                    ),
                    _gap,
                    LinearProgressIndicator(
                      value: (g.saved / g.target).clamp(0, 1),
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      g.remaining == 0
                          ? context.tr('Goal reached!')
                          : '${(100 * g.saved / g.target).floor()}% · ${context.tr('Remaining')} ${_money(context, g.remaining)}',
                    ),
                    if (g.deadline != null && g.remaining > 0)
                      Text(
                        g.deadline!.isBefore(dayOf(now))
                            ? context.tr('Deadline passed')
                            : '${context.tr('Suggested per month')} · ${_money(context, g.monthly(now)!)}',
                        style: AppTheme.caption,
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _move(context, ref, g, false),
                          child: Text(context.tr('Contribute')),
                        ),
                        TextButton(
                          onPressed: g.saved == 0
                              ? null
                              : () => _move(context, ref, g, true),
                          child: Text(context.tr('Withdraw')),
                        ),
                        IconButton(
                          tooltip: context.tr('Contribution history'),
                          onPressed: () => _history(context, ref, g),
                          icon: const Icon(Icons.history),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          _gap,
        ],
      ],
      FilledButton.icon(
        onPressed: () => _push(context, const _GoalEditor()),
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add goal')),
      ),
    ]);
  }

  Future<void> _move(
    BuildContext c,
    WidgetRef ref,
    Goal g,
    bool withdraw,
  ) async {
    final input = await _prompt(
      c,
      withdraw ? 'Withdraw' : 'Contribute',
      money: true,
    );
    if (input == null || !c.mounted) return;
    final amount = _parse(input);
    if (amount == null) {
      _message(c, 'Enter a valid amount');
      return;
    }
    try {
      final result = await ref
          .read(_planning)
          .allocate(g, withdraw ? -amount : amount);
      if (!c.mounted || withdraw) return;
      if (g.saved < g.target && result >= g.target) {
        _message(c, 'Goal reached!');
      } else if (result * 4 ~/ g.target > g.saved * 4 ~/ g.target &&
          result < g.target) {
        _message(c, 'Savings milestone reached!');
      }
    } on StateError {
      if (c.mounted) {
        _message(
          c,
          withdraw
              ? 'Cannot withdraw more than saved.'
              : 'Not enough unallocated money in this wallet.',
        );
      }
    } catch (_) {
      if (c.mounted) _message(c, 'Could not save changes');
    }
  }

  Future<void> _history(BuildContext c, WidgetRef ref, Goal goal) async {
    final rows = await ref.read(_planning).history(goal.id);
    if (!c.mounted) return;
    showModalBottomSheet<void>(
      context: c,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                context.tr('Contribution history'),
                style: AppTheme.section,
              ),
              subtitle: Text(goal.name),
            ),
            if (rows.isEmpty)
              ListTile(title: Text(context.tr('No contributions yet'))),
            for (final r in rows)
              _line(
                context,
                _date(context, dateOf(r['timestamp'])),
                r['amount_minor'] as int,
              ),
          ],
        ),
      ),
    );
  }
}

class _GoalEditor extends ConsumerStatefulWidget {
  const _GoalEditor({this.goal});
  final Goal? goal;
  @override
  ConsumerState<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends ConsumerState<_GoalEditor> {
  late final name = TextEditingController(text: widget.goal?.name);
  late final amount = TextEditingController(
    text: widget.goal == null ? '' : _amountText(widget.goal!.target),
  );
  late String icon = widget.goal?.icon ?? 'Savings';
  late DateTime? deadline = widget.goal?.deadline;
  String? wallet;
  bool saving = false;
  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(walletsProvider);
    if (!state.hasValue) return WalletLoadScreen(state: state);
    final wallets = state.requireValue;
    return _page(context, widget.goal == null ? 'Add goal' : 'Edit goal', [
      TextField(
        controller: name,
        decoration: InputDecoration(labelText: context.tr('Goal name')),
      ),
      _gap,
      Wrap(
        spacing: 8,
        children: [
          for (final option in _goalIcons.entries)
            ChoiceChip(
              label: Text(context.tr(option.key)),
              avatar: Icon(option.value, size: 17),
              selected: icon == option.key,
              onSelected: (_) => setState(() {
                icon = option.key;
                if (name.text.isEmpty && icon == 'Emergency fund') {
                  name.text = context.tr(icon);
                }
              }),
            ),
        ],
      ),
      _gap,
      _number(context, amount, 'Target amount'),
      _gap,
      if (widget.goal == null)
        WalletSelector(
          wallets: wallets,
          selected: wallet,
          onChanged: (id) => setState(() => wallet = id),
        ),
      _gap,
      SurfaceGroup(
        children: [
          ListTile(
            title: Text(context.tr('Deadline (optional)')),
            subtitle: deadline == null ? null : Text(_date(context, deadline!)),
            trailing: deadline == null
                ? const Icon(Icons.event)
                : IconButton(
                    onPressed: () => setState(() => deadline = null),
                    icon: const Icon(Icons.clear),
                  ),
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
                initialDate:
                    deadline ?? ref.read(databaseHelperProvider).clock(),
              );
              if (date != null && mounted) setState(() => deadline = date);
            },
          ),
        ],
      ),
      _gap,
      FilledButton(
        onPressed: saving
            ? null
            : () async {
                final target = _parse(amount.text);
                if (target == null || name.text.trim().isEmpty) {
                  _message(context, 'Enter a name and a positive target.');
                  return;
                }
                setState(() => saving = true);
                try {
                  await ref
                      .read(_planning)
                      .saveGoal(
                        id: widget.goal?.id,
                        name: name.text,
                        wallet: wallet ?? wallets.first.id,
                        icon: icon,
                        target: target / 100,
                        deadline: deadline,
                      );
                  if (context.mounted) Navigator.pop(context);
                } catch (_) {
                  if (context.mounted) {
                    setState(() => saving = false);
                    _message(context, 'Could not save changes');
                  }
                }
              },
        child: Text(context.tr('Save')),
      ),
    ]);
  }
}
