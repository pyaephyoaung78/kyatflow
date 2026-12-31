import 'package:kyatflow/core/language.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/finance_widgets.dart';

/// An offline guide for the workflows currently available in Kyat Flow.
class UserGuideScreen extends StatelessWidget {
  const UserGuideScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('How to use Kyat Flow'))),
    body: SafeArea(
      top: false,
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: CustomScrollView(
            key: const PageStorageKey('user_guide'),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                sliver: SliverList.list(
                  children: const [
                    _GuideWelcome(),
                    SizedBox(height: 28),
                    SectionHeading('Start here'),
                    SurfaceGroup(
                      separatorInset: 68,
                      children: [
                        _GuideStep(
                          number: '1',
                          icon: CupertinoIcons.money_dollar_circle,
                          title: 'Add your income',
                          message:
                              'Tap the + button, choose Income, select Salary or another source, enter the amount, then save.',
                        ),
                        _GuideStep(
                          number: '2',
                          icon: CupertinoIcons.minus_circle,
                          title: 'Record an expense',
                          message:
                              'Tap +, choose Expense, select a category, enter the amount, and add an optional note.',
                        ),
                        _GuideStep(
                          number: '3',
                          icon: CupertinoIcons.house,
                          title: 'Check your overview',
                          message:
                              'Home counts entries through the current time. Future entries appear in History as scheduled. Use the Date filter to find a future month.',
                        ),
                      ],
                    ),
                    SizedBox(height: 28),
                    SectionHeading('Stay on track'),
                    SurfaceGroup(
                      separatorInset: 68,
                      children: [
                        _GuideStep(
                          number: '4',
                          icon: CupertinoIcons.chart_bar,
                          title: 'Set monthly limits',
                          message:
                              'On Home, tap Manage beside Monthly budgets. '
                              'Choose a category, enter its limit, and select '
                              'when Kyat Flow should warn you. The summary shows '
                              'your total plan and unallocated income.',
                        ),
                        _GuideStep(
                          number: '5',
                          icon: CupertinoIcons.repeat,
                          title: 'Automate regular entries',
                          message:
                              'Open Settings → Recurring transactions to '
                              'schedule salary, rent, internet, subscriptions, '
                              'or other regular entries. When resuming a paused rule, choose to '
                              'skip or record missed entries.',
                        ),
                        _GuideStep(
                          number: '6',
                          icon: CupertinoIcons.chart_pie,
                          title: 'Review your spending',
                          message:
                              'Use Analytics to compare This Week and This Month. '
                              'In History, filter by type, exact dates, or category. '
                              'Tap a transaction to edit or delete it.',
                        ),
                        _GuideStep(
                          number: '7',
                          icon: CupertinoIcons.square_arrow_up,
                          title: 'Keep a backup',
                          message:
                              'Open Settings → Backup & restore to create a '
                              'restorable Kyat Flow backup. Keep CSV export '
                              'from Home for spreadsheet viewing.',
                        ),
                      ],
                    ),
                    SizedBox(height: 28),
                    SectionHeading('Financial planning'),
                    SurfaceGroup(
                      children: [
                        _GuideTip(
                          icon: Icons.event_note_outlined,
                          title: 'Bills & savings',
                          message:
                              'Open Financial planning in Settings to confirm bills, set reminders and save toward goals. Copy last month’s limits with optional rollover, then check your forecast in Monthly comparison.',
                        ),
                      ],
                    ),
                    SizedBox(height: 28),
                    SectionHeading('Wallets'),
                    SurfaceGroup(
                      children: [
                        _GuideTip(
                          icon: Icons.account_balance_wallet_outlined,
                          title: 'Transfers and adjustments',
                          message:
                              'Open Wallets on Home to set opening balances, transfer money or reconcile a counted balance. Only transfer fees count as spending.',
                        ),
                        _GuideTip(
                          icon: CupertinoIcons.search,
                          title: 'Duplicate transaction',
                          message:
                              'Search all dates in History. Tap a result and choose Duplicate transaction to save a new copy dated today.',
                        ),
                      ],
                    ),
                    SizedBox(height: 28),
                    SectionHeading('Helpful reminders'),
                    SurfaceGroup(
                      children: [
                        _GuideTip(
                          icon: CupertinoIcons.clock,
                          title: 'Record spending when it happens',
                          message:
                              'Small purchases are easy to forget. A quick entry keeps your monthly totals reliable.',
                        ),
                        _GuideTip(
                          icon: CupertinoIcons.text_alignleft,
                          title: 'Use notes for details',
                          message:
                              'Notes such as “Groceries” or “Weekend bus” make similar transactions easier to understand later.',
                        ),
                        _GuideTip(
                          icon: CupertinoIcons.square_grid_2x2,
                          title: 'Keep categories tidy',
                          message:
                              'Open Settings → Manage categories to add or edit '
                              'categories. Archive one to hide it from new entries '
                              'while keeping its old transactions and reports.',
                        ),
                        _GuideTip(
                          icon: CupertinoIcons.lock_shield,
                          title: 'Your local records',
                          message:
                              'Kyat Flow stores records locally. Device backups may include them. '
                              'Create a restorable backup regularly and before '
                              'reinstalling or changing phones.',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _GuideWelcome extends StatelessWidget {
  const _GuideWelcome();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: AppTheme.accentSoft,
      borderRadius: BorderRadius.circular(AppTheme.radius),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(CupertinoIcons.hand_thumbsup, color: AppTheme.accent, size: 26),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.tr('A simple daily habit'), style: AppTheme.section),
              SizedBox(height: 6),
              Text(
                context.tr(
                  'Add income when you receive it and record each expense as it happens. Your monthly picture becomes clearer every day.',
                ),
                style: AppTheme.caption,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.number,
    required this.icon,
    required this.title,
    required this.message,
  });
  final String number;
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppTheme.accentSoft,
            shape: BoxShape.circle,
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: AppTheme.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: AppTheme.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.tr(title),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(context.tr(message), style: AppTheme.caption),
            ],
          ),
        ),
      ],
    ),
  );
}

class _GuideTip extends StatelessWidget {
  const _GuideTip({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: AppTheme.secondary),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(title),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 5),
              Text(context.tr(message), style: AppTheme.caption),
            ],
          ),
        ),
      ],
    ),
  );
}
