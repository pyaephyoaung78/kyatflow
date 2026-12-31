# Kyat Flow

A local-only personal expense tracker built with Flutter, SQLite, and Riverpod.
The app has no remote backend. Records live in the app's SQLite database.
Exports are readable files. Handle them as sensitive data. Device backup
settings and destinations chosen in the share sheet can move data off-device.

## Structure

```text
lib/
  core/database/database_helper.dart
  core/theme/             # Shared colors, typography, control themes and motion
  core/widgets/           # Page layout, grouped surfaces, filters and routes
  features/budgets/       # Budget domain, SQLite repository, providers, widgets
  features/planning/      # Bills, local reminders, savings, templates and reports
  features/recurring/     # Local recurring transaction execution service
  features/transactions/
    data/                 # SQLite row models and repository implementation
    domain/               # Entities, date filters, repository contract
    presentation/         # Riverpod state and app screens
  main.dart
```

## Interface

The interface uses quiet grouped surfaces, large titles, a restrained green
accent, Cupertino controls, and consistent spacing. Home, Analytics, History,
Settings, transaction entry, and budget progress share the same design tokens.
Tab changes preserve each screen's scroll position. Entry opens with a native
modal transition; custom motion respects the system's reduced-animation setting.

`test/ui_design_test.dart` exercises navigation, filters, transaction editing
and saving, empty states, narrow/landscape screens, and double-sized text with
the keyboard open. Run it with `flutter test test/ui_design_test.dart`.
To also render sample-data previews into the ignored `build/ui-previews/` folder:

```bash
flutter test test/ui_design_test.dart \
  --dart-define=CAPTURE_DESIGN=true \
  --dart-define=FLUTTER_FONT_DIRECTORY=/absolute/path/to/flutter/bin/cache/artifacts/material_fonts
```

These previews load local test fonts; verify platform typography, gestures,
and haptics on a physical device with `flutter run` before shipping.

## Local database

`DatabaseHelper.instance` lazily opens `kyatflow.db` in sqflite's database
directory. Concurrent callers share initialization and can retry failed opens.
The app uses `sqflite` and `path` without a backend, authentication, or network
calls. Repositories connect the database to Riverpod providers.

Initialize explicitly after `WidgetsFlutterBinding.ensureInitialized()` when
wiring startup, or let the first CRUD call open the database:

```dart
import 'package:kyatflow/core/database/database_helper.dart';

Future<void> saveExampleExpense() async {
  final database = DatabaseHelper.instance;
  final categoryId = await database.insertCategory(
    name: 'Food',
    icon: 'restaurant',
    color: 0xFFFF9800,
    type: 'expense',
  );
  await database.insertTransaction(
    amount: 3500,
    type: 'expense',
    categoryId: categoryId,
    timestamp: DateTime.now(),
    note: 'Lunch',
  );
  final expenses = await database.getTransactions(
    type: 'expense',
    start: DateTime(2026, 9, 1),
    end: DateTime(2026, 10, 1),
    limit: 50,
  );
  // Map expenses to domain entities in the feature's data layer.
}
```

Categories and transactions have insert, single-row read, list, update, and delete methods.
Inserts return IDs; updates/deletes return affected row counts; missing single
rows return null. Updates replace all editable fields; omitted notes become null.
Invalid input throws `ArgumentError`; SQLite constraint failures propagate as
`DatabaseException` for the data/presentation layers to handle.

- `categories`: integer ID, text name, text icon key, integer ARGB color, text type.
- `transactions`: local integer ID, permanent UUID, integer amount in hundredths, type, category ID,
  integer epoch-millisecond timestamp, nullable text note.
- `budgets`: category, positive monthly limit, month/year, and warning percentage.
- `recurring_rules`: UUID, name, amount, category/type, frequency, first and next due dates,
  last execution, active flag and optional note.
- Types are `income` and `expense`. Amounts must be finite and positive.
- Foreign keys require a category of the same type. Referenced categories cannot
  be deleted or have their type changed until their transactions are reassigned
  or explicitly deleted.
- Date ranges include the start and exclude the end. Results are newest first,
  with ID as the tie-breaker. Indexes cover date, type/date, category/date, and
  category type/name queries. IDs are indexed by their primary keys.
- Schema version 8 stores amounts and category limits as integer hundredths
  (`amount_minor`, `amount_limit_minor`). A value of 12.34 MMK is stored as 1234.
  The calculator uses exact fractions and rounds the final result to two
  places, with ties away from zero. Public repository values, CSV and transaction backup
  amounts remain in MMK. Wallet opening balances, fees and movements in the
  JSON backup use integer hundredths. Stored amounts must fit in 1–4,503,599,627,370,495
  hundredths for compatibility with the existing numeric API.
- Upgrades copy legacy rows in batches inside one transaction, preserve IDs
  and assign UUIDs to transactions and recurring rules. The same rounding
  applies to legacy amounts. An unsupported amount (including one that
  rounds to zero) stops and rolls back the upgrade.
- Call `close()` only when all database operations are idle, not on each screen
  disposal. The connection is intended to live for the application lifetime.

The standard [sqflite plugin](https://pub.dev/packages/sqflite) supports Android,
iOS, and macOS. Linux/Windows/web runtime support would require another adapter.

## Transaction state

Watch `transactionStateProvider` in a `ConsumerWidget`. Its state publishes the
filtered transaction list, active-month cash-flow summary, loading/mutation
flags, and any error. Today uses local midnight boundaries, weeks start Monday,
and all date ranges use an exclusive end boundary.

```dart
final state = ref.watch(transactionStateProvider);
final notifier = ref.read(transactionStateProvider.notifier);

Text('Balance: ${state.summary.currentBalance}');
await notifier.setFilter(TransactionDateFilter.today);
await notifier.add(TransactionDraft(
  amount: 3500,
  type: TransactionType.expense,
  categoryId: foodCategoryId,
  timestamp: DateTime.now(),
  note: 'Lunch',
));
```

`SqliteTransactionRepository` emits a revision after each successful insert,
edit, or delete. The notifier listens to those revisions, so repository writes
from another part of the app also refresh the visible list and monthly totals.
The three totals are calculated together by SQLite with `SUM(CASE ...)`; Dart
does not load every transaction to calculate the dashboard.

## Transaction entry screen

`RiverpodTransactionEntryScreen` connects the entry form directly to
`transactionStateProvider`. Pass categories loaded from SQLite as
`TransactionCategoryOption` values; each option must use its real database ID.
The reusable `TransactionEntryScreen` also accepts an `onSubmit` callback for
tests or another state-management boundary.

The form includes an animated expense/income toggle, type-filtered category
chips, a note field, and a fixed 4×4 keypad. Expressions use standard operator
precedence and are evaluated locally as the user enters them. Submitted totals
are rounded to two decimal places. Empty/incomplete expressions, division by
zero, missing categories, non-positive totals, and notes over 200 characters are
blocked before a repository write.

## Everyday money management

Open Wallets from the Home wallet icon or Settings. Existing records and
backups from versions 1–3 use Cash with a zero opening balance. Enter the
balance from before the first recorded transaction as the opening balance.
New entries and recurring rules start on the default wallet. Editing an
existing rule only changes where its future entries are posted.

Transfers are single, reversible movements. The sender must cover both
principal and fee. Only fees appear in spending, budgets and History.
Reconcile compares a counted balance with the displayed balance and saves
only the difference. Adjustments and opening balances affect net worth
without creating income or spending. Undo a movement from Wallets.

History search covers all dates, including scheduled entries. Search by
note, wallet, category or amount and tap a result to duplicate it for today.
Saving creates a new UUID. The + button puts recent categories first and
offers quick amounts and a triple-zero key.

Choose English or မြန်မာ under Settings → Preferences → Language. The
preference stays on this device through backup restores. Wallets and
movements are included in backups. Merge keeps local wallet details for
matching IDs, including the shared Cash wallet, unless the destination
still has just the unused starter wallet.

## Dashboard, ledger, and backup

Home shows the balance through the current instant, month-to-date income
and expenses, and the five most recent posted entries. Future timestamps
are scheduled automatically. They remain editable in History using its date
filter and appear in exports. They affect balances, spending, budgets and
analytics only once their timestamp arrives. Both edit routes retain the
original archived category. The Today and Last 7 days filters follow local
midnight. Explicit date ranges stay fixed.

Settings → Backup & restore creates a version 5 `.kyatflow` JSON file.
Merge preserves local edits when UUIDs match. Two identical purchases with
different UUIDs remain distinct. Backups from versions 1 and 2 have no UUIDs,
so Merge pairs equal records one-for-one. Old files cannot reliably distinguish
unrelated identical records on different devices. Replace restores the file
as a single database transaction. Keep a separate backup before replacing data.

The dashboard export button creates one UTF-8 `.csv` file containing every row
from the nine financial tables. A `record_type` column distinguishes categories from
transactions, allowing unused categories to remain in the backup. Values are
CSV-escaped and text that could be interpreted as a spreadsheet formula is
neutralized. Files are written under `kyatflow_exports` in the application
documents directory, then offered through the platform share/save sheet.

## Navigation and analytics

`MainShellScreen` provides five bottom destinations: Home, Analytics, an
elevated center Add action, History, and Settings. The Add action opens the same
transaction entry route from every tab and keeps the previously selected tab
active after the form closes.

Analytics uses an indexed SQLite `SUM(amount_minor)` query grouped by expense category.
Users can switch between the current Monday-based week and current calendar
month. `fl_chart` renders the result as an interactive donut chart, while the
ranked list shows each category's amount, percentage, and transaction count.
Analytics subscribes to repository revisions, so adding, editing, or deleting a
transaction refreshes the chart without a remote service or network request.

## Budgets and recurring transactions

Monthly category budgets are aggregated inside SQLite. The query joins expense
transactions within the selected local calendar month, calculates the spent
percentage, and returns `safe`, `warning`, or `exceeded` for each limit. The
dashboard renders these results with `MonthlyBudgetProgressSection` and refreshes
when either budgets or transactions change.

Unallocated income is all posted monthly income minus planned category limits.
It describes the plan. Home reports the available balance separately.

`RecurringTransactionService` checks active automatic rules at launch, on resume, and
when an active rule is saved or enabled. A foreground timer checks the next
scheduled entry, recurring due date or local midnight, whichever comes first.
There is no background worker. Automatic rules catch up through the current time.
Resuming an overdue paused rule offers a choice to skip dates before today
or record all missed entries. Each generated entry has a stable UUID derived
from the rule and occurrence time. Inserts and schedule advancement commit
together. Repository subscribers refresh after commit.

## Financial planning

Open Financial planning from Settings or the bills link on Home. The 7-day
and 30-day totals include overdue and repeated payments. The all-bills view
shows one next payment per schedule. New bills default to manual confirmation.
Existing recurring expenses stay automatic on upgrade and on older backup
imports. Marking a bill paid creates an expense today. Skipping it only
advances the schedule. Editing a single payment preserves the regular amount.

Optional device reminders target 9 AM local time on the due date or 1, 3 or
7 days before. Android and iOS may delay or suppress delivery. The app queues
the next 60 distinct reminder dates and refreshes them on launch, resume and
changes. Notification text omits financial details.

Goals reserve money within one wallet. Contributions and withdrawals have
their own history and leave ledger totals unchanged. Spending from the wallet
is still allowed, so the unallocated amount can become negative.

Copy a previous budget or apply a saved template after reviewing each limit.
Existing limits and archived categories are skipped. Only positive unused
amounts from completed months are eligible for opt-in rollover. Templates
and later copies use the underlying limits before rollover.

Monthly comparison shows posted spending, income and net cash flow alongside
the previous calendar month. The forecast uses the higher of spending
extrapolated at the current daily pace and spending plus outstanding bills
and scheduled expenses. It is an estimate. Expected income is separate.

## Validation

```sh
flutter analyze
flutter test
```

Database tests use the development-only `sqflite_common_ffi` adapter and isolated
temporary SQLite files. They cover CRUD, date filtering, pagination, constraints,
reopening, concurrent initialization, retrying failed opens, and query plans.
