part of 'planning_screen.dart';

final _templates = FutureProvider.autoDispose((ref) {
  ref.watch(transactionRevisionProvider);
  return ref.watch(_planning).templates();
});

class BudgetTools extends ConsumerWidget {
  const BudgetTools({super.key, required this.month});
  final DateTime month;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(_templates);
    return _page(context, 'Budget templates', [
      Text(context.tr(formatMonth(month)), style: AppTheme.section),
      _gap,
      Text(
        context.tr(
          'Preview and edit before applying. Existing budgets and archived categories are skipped.',
        ),
        style: AppTheme.caption,
      ),
      _gap,
      SurfaceGroup(
        children: [
          ListTile(
            leading: const Icon(Icons.copy_outlined),
            title: Text(context.tr('Copy previous month')),
            subtitle: Text(context.tr('Optional rollover per category')),
            onTap: () => _preview(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.bookmark_add_outlined),
            title: Text(context.tr('Save this month as template')),
            onTap: () async {
              final name = await _prompt(context, 'Template name');
              if (name == null || !context.mounted) return;
              if (name.isEmpty) {
                _message(context, 'Enter a name');
                return;
              }
              try {
                await ref.read(_planning).saveTemplate(month, name);
              } catch (_) {
                if (context.mounted) {
                  _message(context, 'Add budgets before saving a template.');
                }
              }
            },
          ),
        ],
      ),
      _gap,
      const SectionHeading('Saved templates'),
      if (state.hasError)
        _retry(context, () => ref.invalidate(_templates))
      else if (!state.hasValue)
        const FinanceLoading()
      else if (state.requireValue.isEmpty)
        Text(context.tr('No templates yet'), style: AppTheme.caption)
      else
        SurfaceGroup(
          children: [
            for (final row in state.requireValue)
              ListTile(
                title: Text(row['name'] as String),
                onTap: () =>
                    _preview(context, ref, row['template_id'] as String),
                trailing: IconButton(
                  tooltip: context.tr('Delete'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await _confirm(
                          context,
                          'Delete template?',
                          row['name'] as String,
                          'Delete',
                        ) &&
                        context.mounted) {
                      await ref
                          .read(_planning)
                          .deleteTemplate(row['template_id'] as String);
                    }
                  },
                ),
              ),
          ],
        ),
    ]);
  }

  Future<void> _preview(
    BuildContext c,
    WidgetRef ref, [
    String? template,
  ]) async {
    try {
      final lines = await ref
          .read(_planning)
          .preview(month, template: template);
      if (!c.mounted) return;
      if (lines.isEmpty) {
        _message(c, 'No new category limits to copy.');
        return;
      }
      _push(
        c,
        _Preview(month: month, lines: lines, previous: template == null),
      );
    } catch (_) {
      if (c.mounted) _message(c, 'Could not load budgets');
    }
  }
}

class _Preview extends ConsumerStatefulWidget {
  const _Preview({
    required this.month,
    required this.lines,
    required this.previous,
  });
  final DateTime month;
  final List<BudgetLine> lines;
  final bool previous;
  @override
  ConsumerState<_Preview> createState() => _PreviewState();
}

class _PreviewState extends ConsumerState<_Preview> {
  late final fields = {
    for (final l in widget.lines)
      l: TextEditingController(text: _amountText(l.limit)),
  };
  late final selected = widget.lines.toSet();
  final rollover = <BudgetLine>{};
  bool busy = false;
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  int? limit(BudgetLine l) {
    final n = _parse(fields[l]!.text);
    return n == null ? null : n + (rollover.contains(l) ? l.unused : 0);
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        selected.isNotEmpty &&
        selected.every(
          (l) => (limit(l) ?? Money.maxMinor + 1) <= Money.maxMinor,
        );
    return _page(context, 'Review limits', [
      Text(context.tr(formatMonth(widget.month)), style: AppTheme.section),
      _gap,
      if (widget.previous)
        Text(
          context.tr(
            'Only unused funds from a closed month can roll over. This is a one-time addition.',
          ),
          style: AppTheme.caption,
        ),
      for (final l in widget.lines) ...[
        CheckboxListTile(
          value: selected.contains(l),
          title: Text(context.categoryLabel(l.name)),
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: (v) => setState(() {
            if (v == true) {
              selected.add(l);
            } else {
              selected.remove(l);
            }
          }),
        ),
        if (selected.contains(l)) ...[
          TextField(
            controller: fields[l],
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.tr('Monthly limit'),
              errorText: limit(l) == null || limit(l)! > Money.maxMinor
                  ? context.tr('Enter a valid amount')
                  : null,
            ),
          ),
          if (l.unused > 0)
            SwitchListTile(
              title: Text(
                '${context.tr('Carry over')} +${_money(context, l.unused)}',
              ),
              value: rollover.contains(l),
              onChanged: (v) => setState(() {
                if (v) {
                  rollover.add(l);
                } else {
                  rollover.remove(l);
                }
              }),
            ),
        ],
      ],
      if (valid)
        _line(
          context,
          'Total planned additions',
          selected.fold<int>(0, (n, l) => n + limit(l)!),
          bold: true,
        ),
      _gap,
      FilledButton(
        onPressed: busy || !valid
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  await ref.read(_planning).apply(widget.month, [
                    for (final line in selected)
                      line.withLimit(
                        limit(line)!,
                        carried: rollover.contains(line) ? line.unused : 0,
                      ),
                  ]);
                  if (!context.mounted) return;
                  ref.invalidate(monthlyBudgetProgressProvider(widget.month));
                  _message(context, 'Budgets added');
                  Navigator.pop(context);
                } catch (_) {
                  if (context.mounted) {
                    setState(() => busy = false);
                    _message(context, 'Could not save changes');
                  }
                }
              },
        child: Text(context.tr('Apply')),
      ),
    ]);
  }
}
