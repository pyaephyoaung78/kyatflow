import '../../../planning/planning_screen.dart';
import '../../../wallets/wallets_screen.dart';
import '../../../../core/language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/transaction_providers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/finance_widgets.dart';
import '../../../recurring/presentation/screens/recurring_rules_screen.dart';
import 'backup_restore_screen.dart';
import 'category_management_screen.dart';
import 'user_guide_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => FinancePage(
    title: 'Settings',
    children: [
      SurfaceGroup(
        children: [
          Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  CupertinoIcons.lock_shield,
                  size: 30,
                  color: AppTheme.accent,
                ),
                SizedBox(height: 16),
                Text(
                  context.tr('Local-first by design'),
                  style: AppTheme.section,
                ),
                SizedBox(height: 8),
                Text(
                  context.tr(
                    'Kyat Flow stores your records locally. Device backups may include them.',
                  ),
                  style: AppTheme.caption,
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionHeading('Help'),
      SurfaceGroup(
        children: [
          _SettingsLinkRow(
            key: const ValueKey('open_user_guide'),
            icon: CupertinoIcons.question_circle,
            title: 'How to use Kyat Flow',
            value: 'A quick guide to tracking your money',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const UserGuideScreen()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionHeading('Money setup'),
      SurfaceGroup(
        children: [
          _SettingsLinkRow(
            key: const ValueKey('manage_categories'),
            icon: CupertinoIcons.square_grid_2x2,
            title: 'Manage categories',
            value: 'Add, edit, archive, or delete',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const CategoryManagementScreen(),
              ),
            ),
          ),
          _SettingsLinkRow(
            key: const ValueKey('manage_recurring_rules'),
            icon: CupertinoIcons.repeat,
            title: 'Recurring transactions',
            value: 'Automate salary, rent, bills, and subscriptions',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const RecurringRulesScreen()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionHeading('Data'),
      SurfaceGroup(
        children: [
          _SettingsLinkRow(
            key: const ValueKey('backup_restore'),
            icon: CupertinoIcons.arrow_up_arrow_down,
            title: 'Backup & restore',
            value: 'Protect or recover your local records',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const BackupRestoreScreen()),
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionHeading('Preferences'),
      SurfaceGroup(
        children: [
          _SettingsLinkRow(
            icon: Icons.language,
            title: 'Language',
            value: context.burmese ? 'မြန်မာ' : 'English · မြန်မာ',
            onTap: () async {
              final code = await showModalBottomSheet<String>(
                context: context,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final entry in const {
                        'en': 'English',
                        'my': 'မြန်မာ',
                      }.entries)
                        ListTile(
                          title: Text(
                            entry.value,
                            style: const TextStyle(
                              fontFamilyFallback: ['Myanmar'],
                            ),
                          ),
                          trailing:
                              Localizations.localeOf(context).languageCode ==
                                  entry.key
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(context, entry.key),
                        ),
                    ],
                  ),
                ),
              );
              if (code == null || !context.mounted) return;
              try {
                await saveLanguage(ref.read(databaseHelperProvider), code);
                if (context.mounted) {
                  ref.read(languageProvider.notifier).state = code;
                }
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.tr('Could not save changes')),
                    ),
                  );
                }
              }
            },
          ),
          _SettingsLinkRow(
            icon: Icons.event_note_outlined,
            title: 'Financial planning',
            value: 'Bills, savings and forecasts',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const PlanningScreen()),
            ),
          ),
          _SettingsLinkRow(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Wallets',
            value: 'Opening balances, transfers and reconciliation',
            onTap: () => openWallets(context),
          ),
        ],
      ),
      const SizedBox(height: 28),

      const SurfaceGroup(
        children: [
          _SettingsRow(
            icon: CupertinoIcons.money_dollar_circle,
            title: 'Currency',
            value: 'Myanmar Kyat (Mmk)',
          ),
          _SettingsRow(
            icon: CupertinoIcons.calendar,
            title: 'Week starts on',
            value: 'Monday',
          ),
        ],
      ),
      const SizedBox(height: 28),
      const SectionHeading('About'),
      const SurfaceGroup(
        children: [
          _SettingsRow(
            icon: CupertinoIcons.info_circle,
            title: 'About Kyat Flow',
            value: 'Version 1.0.0',
          ),
        ],
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
        child: Text(
          context.tr(
            'CSV export remains available from Home for spreadsheet viewing.',
          ),
          style: AppTheme.caption,
        ),
      ),
    ],
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.value,
  });
  final IconData icon;
  final String title;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: Row(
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
              const SizedBox(height: 4),
              Text(context.tr(value), style: AppTheme.caption),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SettingsLinkRow extends StatelessWidget {
  const _SettingsLinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onTap,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Icon(icon, size: 22, color: AppTheme.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr(title),
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(context.tr(value), style: AppTheme.caption),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(
            CupertinoIcons.chevron_forward,
            size: 16,
            color: AppTheme.secondary,
          ),
        ],
      ),
    ),
  );
}
