import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/language.dart';
import 'core/database/database_helper.dart';
import 'core/theme/app_theme.dart';
import 'features/recurring/data/services/recurring_transaction_service.dart';
import 'features/transactions/presentation/screens/main_shell_screen.dart';
import 'finance_lifecycle.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var language = "en";
  try {
    language = await loadLanguage(DatabaseHelper.instance);
    await RecurringTransactionService(
      databaseHelper: DatabaseHelper.instance,
    ).executeDueTransactions();
  } catch (error, stackTrace) {
    debugPrint('Recurring transaction check failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
  runApp(
    ProviderScope(
      overrides: [languageProvider.overrideWith((ref) => language)],
      child: const FinanceLifecycle(child: KyatFlowApp()),
    ),
  );
}

class KyatFlowApp extends ConsumerWidget {
  const KyatFlowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Kyat Flow',
      locale: Locale(ref.watch(languageProvider)),
      supportedLocales: const [Locale('en'), Locale('my')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const MainShellScreen(),
    );
  }
}
