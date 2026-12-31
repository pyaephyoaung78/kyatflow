import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_helper.dart';
import '../../core/language.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/finance_widgets.dart';
import '../transactions/presentation/providers/transaction_providers.dart';
import '../transactions/presentation/utils/finance_formatters.dart';

final walletsProvider = FutureProvider.autoDispose<List<Wallet>>((ref) {
  ref.watch(transactionRevisionProvider);
  return ref.watch(databaseHelperProvider).getWallets();
});
final _eventsProvider = FutureProvider.autoDispose((ref) {
  ref.watch(transactionRevisionProvider);
  return ref.watch(databaseHelperProvider).walletEvents();
});

String walletLabel(BuildContext context, Wallet w) =>
    w.id == 'cash' && w.name == 'Cash' ? context.tr('Cash') : w.name;
String _money(BuildContext context, int minor) =>
    formatMoney(minor / 100, currencyCode: context.tr('Mmk'));

Future<void> openWallets(BuildContext context, {int? eventId}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => WalletsScreen(eventId: eventId)),
    );

class WalletLoadScreen extends ConsumerWidget {
  const WalletLoadScreen({required this.state, super.key});
  final AsyncValue<List<Wallet>> state;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: state.hasError
          ? TextButton(
              onPressed: () => ref.invalidate(walletsProvider),
              child: Text(context.tr('Try again')),
            )
          : const FinanceLoading(),
    ),
  );
}

class WalletSelector extends StatelessWidget {
  const WalletSelector({
    super.key,
    required this.wallets,
    required this.selected,
    required this.onChanged,
    this.label = 'Wallet',
  });
  final List<Wallet> wallets;
  final String? selected;
  final ValueChanged<String> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (wallets.isEmpty) return const SizedBox.shrink();
    final wallet =
        wallets.where((w) => w.id == selected).firstOrNull ?? wallets.first;
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: const Icon(
          Icons.account_balance_wallet_outlined,
          color: AppTheme.accent,
        ),
        title: Text(
          '${context.tr(label)} · ${walletLabel(context, wallet)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          _money(context, wallet.balanceMinor),
          style: AppTheme.caption,
        ),
        trailing: const Icon(CupertinoIcons.chevron_down, size: 16),
        onTap: () async {
          final choice = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (context) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final w in wallets)
                    ListTile(
                      title: Text(walletLabel(context, w)),
                      subtitle: Text(_money(context, w.balanceMinor)),
                      trailing: w.id == wallet.id
                          ? const Icon(Icons.check, color: AppTheme.accent)
                          : null,
                      onTap: () => Navigator.pop(context, w.id),
                    ),
                ],
              ),
            ),
          );
          if (choice != null && context.mounted) onChanged(choice);
        },
      ),
    );
  }
}

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key, this.eventId});
  final int? eventId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(walletsProvider);
    final activity = ref.watch(_eventsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Wallets')),
        actions: [
          IconButton(
            tooltip: context.tr('Add wallet'),
            icon: const Icon(CupertinoIcons.add),
            onPressed: state.hasValue
                ? () => _form(context, state.requireValue, _Mode.wallet)
                : null,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: state.when(
              loading: () => const FinanceLoading(),
              error: (_, _) => TextButton(
                onPressed: () => ref.invalidate(walletsProvider),
                child: Text(context.tr('Try again')),
              ),
              data: (wallets) {
                final events =
                    activity.value
                        ?.where((e) => eventId == null || e['id'] == eventId)
                        .toList() ??
                    [];
                final names = {
                  for (final w in wallets) w.id: walletLabel(context, w),
                };
                final heading = <Widget>[
                  if (eventId == null) ...[
                    SurfaceGroup(
                      children: [
                        for (final w in wallets)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        names[w.id]!,
                                        style: AppTheme.section,
                                      ),
                                    ),
                                    if (w.isDefault)
                                      Text(
                                        context.tr('Default'),
                                        style: AppTheme.caption,
                                      ),
                                    IconButton(
                                      tooltip: context.tr('Edit wallet'),
                                      icon: const Icon(CupertinoIcons.pencil),
                                      onPressed: () => _form(
                                        context,
                                        wallets,
                                        _Mode.wallet,
                                        w,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  _money(context, w.balanceMinor),
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        color: AppTheme.accent,
                                        fontFeatures: AppTheme.numbers,
                                      ),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${context.tr('Opening balance')} · ${_money(context, w.openingMinor)}',
                                        style: AppTheme.caption,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => _form(
                                        context,
                                        wallets,
                                        _Mode.reconcile,
                                        w,
                                      ),
                                      child: Text(context.tr('Reconcile')),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => wallets.length == 1
                          ? _form(context, wallets, _Mode.wallet)
                          : _form(context, wallets, _Mode.transfer),
                      icon: Icon(
                        wallets.length == 1 ? Icons.add : Icons.swap_horiz,
                      ),
                      label: Text(
                        context.tr(
                          wallets.length == 1 ? 'Add wallet' : 'Transfer',
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  SectionHeading(context.tr('Transfers and adjustments')),
                  if (activity.hasError)
                    TextButton(
                      onPressed: () => ref.invalidate(_eventsProvider),
                      child: Text(context.tr('Try again')),
                    )
                  else if (activity.isLoading)
                    const FinanceLoading()
                  else if (events.isEmpty)
                    Text(
                      context.tr('No wallet movements yet'),
                      style: AppTheme.caption,
                    ),
                ];
                return ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: heading.length + events.length,
                  itemBuilder: (context, index) {
                    if (index < heading.length) return heading[index];
                    final e = events[index - heading.length];
                    final target = e['destination_id'];
                    final fee = e['fee_minor'] as int;
                    final date = DateTime.fromMillisecondsSinceEpoch(
                      e['timestamp'] as int,
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SurfaceGroup(
                        children: [
                          ListTile(
                            title: Text(
                              "${names[e['source_id']]} ${target == null ? context.tr('Adjustment') : '→ ${names[target]}'}",
                            ),
                            subtitle: Text(
                              [
                                _money(context, e['amount_minor'] as int),
                                if (fee > 0)
                                  '${context.tr('Fee')} · ${_money(context, fee)}',
                                '${MaterialLocalizations.of(context).formatMediumDate(date)} ${TimeOfDay.fromDateTime(date).format(context)}',
                                if (e['note'] != null) e['note'] as String,
                              ].join('\n'),
                            ),
                            trailing: IconButton(
                              tooltip: context.tr('Undo'),
                              icon: const Icon(Icons.undo),
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: Text(
                                      context.tr('Undo this movement?'),
                                    ),
                                    content: Text(
                                      context.tr(
                                        'Balances and any fee will be reversed.',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(context),
                                        child: Text(context.tr('Cancel')),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: Text(context.tr('Undo')),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true || !context.mounted) {
                                  return;
                                }
                                try {
                                  await ref
                                      .read(databaseHelperProvider)
                                      .undoWalletEvent(e['uuid'] as String);
                                  if (eventId != null && context.mounted) {
                                    Navigator.pop(context);
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          context.tr('Could not save changes'),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _form(
    BuildContext context,
    List<Wallet> wallets,
    _Mode mode, [
    Wallet? wallet,
  ]) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            _WalletForm(wallets: wallets, wallet: wallet, mode: mode),
      ),
    );
  }
}

enum _Mode { wallet, transfer, reconcile }

class _WalletForm extends ConsumerStatefulWidget {
  const _WalletForm({
    required this.wallets,
    required this.wallet,
    required this.mode,
  });
  final _Mode mode;
  final List<Wallet> wallets;
  final Wallet? wallet;
  @override
  ConsumerState<_WalletForm> createState() => _WalletFormState();
}

class _WalletFormState extends ConsumerState<_WalletForm> {
  late String from = widget.wallets.first.id;
  late String to = widget.wallets.last.id;
  late bool makeDefault = widget.wallet?.isDefault ?? false;
  late final name = TextEditingController(text: widget.wallet?.name);
  late final amount = TextEditingController(
    text: widget.wallet != null && widget.mode == _Mode.wallet
        ? (widget.wallet!.openingMinor / 100).toStringAsFixed(2)
        : null,
  );
  final fee = TextEditingController(), note = TextEditingController();
  bool saving = false;
  String? error;

  @override
  void dispose() {
    for (final field in [name, amount, fee, note]) {
      field.dispose();
    }
    super.dispose();
  }

  double? _read(String text) {
    final value = asciiDigits(text.trim());
    if (!RegExp(
      r'^-?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]{1,2})?$',
    ).hasMatch(value)) {
      return null;
    }
    final result = double.tryParse(value.replaceAll(',', ''));
    return result != null && result.abs() <= Money.maxMinor / 100
        ? result
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wallet;
    final transfer = widget.mode == _Mode.transfer;
    final reconcile = widget.mode == _Mode.reconcile;
    final title = context.tr(
      transfer
          ? 'Transfer'
          : reconcile
          ? 'Reconcile'
          : w == null
          ? 'Add wallet'
          : 'Edit wallet',
    );
    final value = _read(amount.text);
    final charge = fee.text.trim().isEmpty ? 0.0 : _read(fee.text);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: AbsorbPointer(
              absorbing: saving,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (transfer) ...[
                    WalletSelector(
                      wallets: widget.wallets,
                      selected: from,
                      label: 'From',
                      onChanged: (id) => setState(() {
                        if (to == id) to = from;
                        from = id;
                      }),
                    ),
                    const SizedBox(height: 12),
                    WalletSelector(
                      wallets: widget.wallets,
                      selected: to,
                      label: 'To',
                      onChanged: (id) => setState(() {
                        if (from == id) from = to;
                        to = id;
                      }),
                    ),
                  ] else if (reconcile) ...[
                    Text(walletLabel(context, w!), style: AppTheme.section),
                    Text(
                      '${context.tr('Current balance')} · ${_money(context, w.balanceMinor)}',
                    ),
                  ] else
                    TextField(
                      controller: name,
                      maxLength: 50,
                      decoration: InputDecoration(
                        labelText: context.tr('Wallet name'),
                        counterText: '',
                      ),
                    ),
                  const SizedBox(height: 16),
                  _number(
                    amount,
                    transfer
                        ? 'Amount'
                        : reconcile
                        ? 'Actual balance'
                        : 'Opening balance',
                    signed: !transfer,
                  ),
                  if (transfer) ...[
                    const SizedBox(height: 16),
                    _number(fee, 'Fee (optional)'),
                  ],
                  const SizedBox(height: 12),
                  if (transfer && value != null && charge != null)
                    Text(
                      '${context.tr('Total debit')} · ${_money(context, Money.minor(value) + Money.minor(charge))}',
                      style: AppTheme.section,
                    ),
                  if (reconcile && value != null)
                    Text(
                      '${context.tr('Adjustment')} · ${_money(context, Money.minor(value) - w!.balanceMinor)}',
                      style: AppTheme.section,
                    ),
                  Text(
                    context.tr(
                      transfer
                          ? 'Only the fee counts as spending.'
                          : 'This changes your balance only. Income and spending stay the same.',
                    ),
                    style: AppTheme.caption,
                  ),
                  const SizedBox(height: 16),
                  if (widget.mode == _Mode.wallet)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('Default wallet')),
                      value: makeDefault,
                      onChanged: w?.isDefault == true
                          ? null
                          : (v) => setState(() => makeDefault = v),
                    )
                  else
                    TextField(
                      controller: note,
                      maxLength: 200,
                      decoration: InputDecoration(
                        labelText: context.tr('Note (optional)'),
                      ),
                    ),
                  if (error != null)
                    Text(
                      context.tr(error!),
                      style: const TextStyle(color: AppTheme.expense),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: saving ? null : _submit,
                    child: Text(transfer ? title : context.tr('Save')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _number(
    TextEditingController controller,
    String label, {
    bool signed = false,
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(
      decimal: true,
      signed: signed,
    ),
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: context.tr(label),
      suffixText: context.tr('Mmk'),
      hintText: '0',
    ),
  );

  Future<void> _submit() async {
    var value = _read(amount.text);
    final charge = fee.text.trim().isEmpty ? 0.0 : _read(fee.text);
    if (saving) return;
    final db = ref.read(databaseHelperProvider);
    final memo = note.text.trim().isEmpty ? null : note.text.trim();
    if (widget.mode == _Mode.wallet && amount.text.trim().isEmpty) value = 0;
    if (value == null ||
        charge == null ||
        charge < 0 ||
        (widget.mode == _Mode.transfer && value <= 0)) {
      setState(() => error = 'Enter a valid amount');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      switch (widget.mode) {
        case _Mode.wallet:
          await db.saveWallet(
            id: widget.wallet?.id,
            name: name.text,
            opening: value,
            makeDefault: makeDefault,
          );
        case _Mode.transfer:
          await db.transfer(
            from: from,
            to: to,
            amount: value,
            fee: charge,
            note: memo,
          );
        case _Mode.reconcile:
          await db.reconcile(
            walletId: widget.wallet!.id,
            actual: value,
            expectedMinor: widget.wallet!.balanceMinor,
            note: memo,
          );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is StateError
              ? e.message
              : e is ArgumentError
              ? e.message.toString()
              : 'Could not save changes';
        });
      }
    }
  }
}
