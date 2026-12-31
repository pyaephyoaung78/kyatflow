part of 'planning_screen.dart';

class BillEditor extends ConsumerStatefulWidget {
  const BillEditor({super.key, this.bill});
  final Bill? bill;
  @override
  ConsumerState<BillEditor> createState() => _BillEditorState();
}

class _BillEditorState extends ConsumerState<BillEditor> {
  final name = TextEditingController();
  late final amount = TextEditingController(
    text: widget.bill == null ? '' : _amountText(widget.bill!.nextAmount),
  );
  late DateTime due = dayOf(ref.read(databaseHelperProvider).clock());
  late bool manual = widget.bill?.manual ?? true;
  late int reminder = widget.bill?.reminder ?? -1;
  String frequency = 'once';
  String? wallet;
  int? category;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bill = widget.bill;
    final wallets = ref.watch(walletsProvider);
    final categories = ref.watch(managedCategoriesProvider(false));
    final options =
        categories.value?.where((c) => c.type.name == 'expense').toList() ?? [];
    return _page(context, bill == null ? 'Add bill' : 'Bill details', [
      if (bill == null) ...[
        TextField(
          controller: name,
          decoration: InputDecoration(labelText: context.tr('Bill name')),
        ),
        _gap,
        if (wallets.hasValue)
          WalletSelector(
            wallets: wallets.requireValue,
            selected: wallet,
            onChanged: (v) => setState(() => wallet = v),
          )
        else if (wallets.hasError)
          _retry(context, () => ref.invalidate(walletsProvider)),
        _gap,
        if (categories.hasError)
          _retry(
            context,
            () => ref.invalidate(managedCategoriesProvider(false)),
          )
        else
          DropdownButtonFormField<int>(
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Category')),
            items: [
              for (final c in options)
                DropdownMenuItem(
                  value: c.id,
                  child: Text(context.categoryLabel(c.name)),
                ),
            ],
            onChanged: (v) => category = v,
          ),
        _gap,
        SurfaceGroup(
          children: [
            ListTile(
              title: Text(context.tr('Due date')),
              subtitle: Text(_date(context, due)),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: due,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );
                if (date != null && mounted) setState(() => due = date);
              },
            ),
          ],
        ),
        _gap,
        DropdownButtonFormField<String>(
          initialValue: frequency,
          decoration: InputDecoration(labelText: context.tr('Frequency')),
          items: [
            for (final item in const {
              'once': 'Once',
              'daily': 'Daily',
              'weekly': 'Weekly',
              'monthly': 'Monthly',
              'yearly': 'Yearly',
            }.entries)
              DropdownMenuItem(
                value: item.key,
                child: Text(context.tr(item.value)),
              ),
          ],
          onChanged: (v) => setState(() => frequency = v!),
        ),
        _gap,
      ] else ...[
        Text(bill.name, style: AppTheme.section),
        Text(
          '${bill.wallet} · ${_date(context, bill.due)}',
          style: AppTheme.caption,
        ),
        if (!bill.once)
          Text(
            '${context.tr('Regular amount')} · ${_money(context, bill.amount)}',
            style: AppTheme.caption,
          ),
        _gap,
      ],
      _number(context, amount, bill == null ? 'Amount' : 'This payment only'),
      _gap,
      SurfaceGroup(
        children: [
          SwitchListTile(
            value: manual,
            title: Text(context.tr('Confirm manually')),
            subtitle: Text(
              context.tr(
                manual
                    ? 'Wait for confirmation before recording an expense.'
                    : 'Record automatically when due, including missed dates.',
              ),
            ),
            onChanged: (v) => setState(() => manual = v),
          ),
        ],
      ),
      _gap,
      DropdownButtonFormField<int>(
        initialValue: reminder,
        isExpanded: true,
        decoration: InputDecoration(labelText: context.tr('Payment reminder')),
        items: [
          for (final entry in const {
            -1: 'Off',
            0: 'On the due date',
            1: '1 day before',
            3: '3 days before',
            7: '7 days before',
          }.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(context.tr(entry.value)),
            ),
        ],
        onChanged: (n) => setState(() => reminder = n!),
      ),
      if (reminder >= 0)
        Text(
          context.tr(
            'Local alerts at 9 AM. Delivery depends on device settings.',
          ),
          style: AppTheme.caption,
        ),
      _gap,
      if (error != null)
        Text(
          context.tr(error!),
          style: const TextStyle(color: AppTheme.expense),
        ),
      if (bill != null) ...[
        FilledButton(
          onPressed: busy ? null : () => _submit('pay'),
          child: Text(context.tr('Record payment now')),
        ),
        TextButton(
          onPressed: busy ? null : () => _submit('skip'),
          child: Text(context.tr('Skip this payment')),
        ),
      ],
      OutlinedButton(
        onPressed: busy ? null : () => _submit('save'),
        child: Text(context.tr(bill == null ? 'Save' : 'Save changes')),
      ),
      if (bill != null && !bill.once)
        TextButton(
          onPressed: busy ? null : () => _submit('end'),
          child: Text(
            context.tr('End schedule'),
            style: const TextStyle(color: AppTheme.expense),
          ),
        ),
    ]);
  }

  Future<void> _submit(String action) async {
    if (busy) return;
    final repo = ref.read(_planning), bill = widget.bill;
    final n = _parse(amount.text);
    final walletId = wallet ?? ref.read(walletsProvider).value?.firstOrNull?.id;
    if ((action == 'pay' || action == 'save') && n == null) {
      setState(() => error = 'Enter a valid amount');
      return;
    }
    if (bill == null &&
        (walletId == null || category == null || name.text.trim().isEmpty)) {
      setState(() => error = 'Enter a name and select a category and wallet.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (action == 'end' || action == 'skip') {
        if (!await _confirm(
          context,
          action == 'end' ? 'End schedule' : 'Skip this payment',
          'No expense will be added. Previous entries stay in History.',
          'Confirm',
        )) {
          return;
        }
        if (action == 'skip') {
          await repo.resolve(bill!);
        } else {
          await repo.configure(bill!, manual: bill.manual, end: true);
        }
      } else if (action == 'pay') {
        if (!await _confirm(
          context,
          'Record payment now',
          '${bill!.name} · ${_money(context, n!)}\n${context.tr('Only record money already paid.')}',
          'Confirm',
        )) {
          return;
        }
        try {
          await repo.resolve(bill, payment: n);
        } on SimilarPayment catch (e) {
          if (!mounted) return;
          if (!await _confirm(
            context,
            'Possible duplicate',
            '${_date(context, e.date)} · ${_money(context, n)}\n${context.tr('A similar payment exists. Skip this payment if already recorded.')}',
            'Record anyway',
          )) {
            return;
          }
          await repo.resolve(bill, payment: n, allowSimilar: true);
        }
      } else {
        if (!manual &&
            (bill?.due ?? due).isBefore(
              ref.read(databaseHelperProvider).clock(),
            ) &&
            (bill == null || bill.manual)) {
          if (!await _confirm(
            context,
            'Automatic',
            'Record automatically when due, including missed dates.',
            'Confirm',
          )) {
            return;
          }
        }
        if (reminder >= 0 && !await BillReminders.request()) {
          if (mounted) {
            setState(
              () => error =
                  'Enable notifications in device settings or choose Off.',
            );
          }
          return;
        }
        final lead = reminder < 0 ? null : reminder;
        if (bill == null) {
          await repo.addBill(
            name: name.text,
            category: category!,
            wallet: walletId!,
            amount: n! / 100,
            due: due,
            frequency: frequency,
            manual: manual,
            reminder: lead,
          );
        } else {
          await repo.configure(
            bill,
            manual: manual,
            reminder: lead,
            nextAmount: n == bill.amount ? null : n,
          );
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not save changes');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
