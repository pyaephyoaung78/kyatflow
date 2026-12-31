import 'package:flutter/material.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:sqflite/sqflite.dart';
import 'database/database_helper.dart';

final languageProvider = StateProvider<String>((ref) => 'en');

Future<String> loadLanguage(DatabaseHelper db) async {
  final rows = await (await db.database).query(
    'preferences',
    where: 'key=?',
    whereArgs: ['language'],
  );
  return rows.firstOrNull?['value'] == 'my' ? 'my' : 'en';
}

Future<void> saveLanguage(DatabaseHelper db, String code) async {
  await (await db.database).insert('preferences', {
    'key': 'language',
    'value': code,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

String asciiDigits(String text) => text.replaceAllMapped(
  RegExp('[၀-၉]'),
  (m) => (m[0]!.codeUnitAt(0) - 0x1040).toString(),
);

extension AppLanguage on BuildContext {
  bool get burmese => Localizations.maybeLocaleOf(this)?.languageCode == 'my';

  String categoryLabel(String name) =>
      standardCategoryNames.contains(name) ? tr(name) : name;

  String tr(String key) {
    if (!burmese) return key;
    return myanmar[key] ?? _localizedSummary(key);
  }
}

// Localize the formatted amounts and dates used by the existing report cards.
// Input, saved notes, file names and database identifiers stay unchanged.
String _localizedSummary(String value) {
  if (!value.contains(RegExp('[0-9]'))) return value;
  return value.replaceAllMapped(
    _summaryPattern,
    (m) => _summaryTerms[m[0]] ?? myanmar[m[0]] ?? m[0]!,
  );
}

const _summaryTerms = {
  'No budgets for': 'ဘတ်ဂျက်မရှိပါ ·',
  'No transactions from': 'စာရင်းမရှိပါ ·',
  'No transactions in': 'စာရင်းမရှိပါ ·',
  'Entire': 'တစ်လလုံး',
  'Scheduled': 'ကြိုတင်',
  'Next': 'နောက်တစ်ကြိမ်',
  'transaction': 'စာရင်း',
  'transactions': 'စာရင်း',
  'left': 'ကျန်',
  'over': 'ကျော်',
  'of': '/',
  'Jan': 'ဇန်',
  'Feb': 'ဖေ',
  'Mar': 'မတ်',
  'Apr': 'ဧပြီ',
  'Jun': 'ဇွန်',
  'Jul': 'ဇူ',
  'Aug': 'ဩ',
  'Sep': 'စက်',
  'Oct': 'အောက်',
  'Nov': 'နို',
  'Dec': 'ဒီ',
};
final _summaryPattern = RegExp(
  r'\b(?:' +
      [
        ..._summaryTerms.keys,
        'Mmk',
        'AM',
        'PM',
        'Daily',
        'Weekly',
        'Monthly',
        'Yearly',
        'Paused',
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ].join('|') +
      r')\b',
);

const standardCategoryNames = {
  'Food',
  'Transport',
  'Shopping',
  'Bills',
  'Health',
  'Other',
  'Salary',
  'Freelance',
  'Gift',
  'Transfer fees',
};
const myanmar = <String, String>{
  'Home': 'ပင်မ',
  'History': 'မှတ်တမ်း',
  'Settings': 'ဆက်တင်',
  'Analytics': 'သုံးသပ်ချက်',
  'Transaction history': 'ငွေစာရင်း',
  'Recent transactions': 'နောက်ဆုံး ငွေစာရင်းများ',
  'Transaction': 'ငွေစာရင်း',
  'Total balance': 'စုစုပေါင်း လက်ကျန်',
  'Current balance': 'လက်ရှိလက်ကျန်',
  'Monthly expenses': 'လစဉ်အသုံးစရိတ်',
  'Monthly income': 'လစဉ်ဝင်ငွေ',
  'Income': 'ဝင်ငွေ',
  'Expense': 'ထွက်ငွေ',
  'All': 'အားလုံး',
  'Mmk': 'ကျပ်',
  'Cash': 'လက်ငင်းငွေ',
  'Wallets': 'ပိုက်ဆံအိတ်များ',
  'Wallet': 'ပိုက်ဆံအိတ်',
  'Wallet name': 'ပိုက်ဆံအိတ်အမည်',
  'Default': 'မူလ',
  'Default wallet': 'မူလပိုက်ဆံအိတ်',
  'Opening balance': 'အဖွင့်လက်ကျန်',
  'Opening balances, transfers and reconciliation':
      'အဖွင့်လက်ကျန်၊ ငွေလွှဲခြင်းနှင့် စာရင်းညှိခြင်း',
  'Add wallet': 'ပိုက်ဆံအိတ် ထည့်ရန်',
  'Edit wallet': 'ပိုက်ဆံအိတ် ပြင်ရန်',
  'Reconcile': 'စာရင်းညှိရန်',
  'Actual balance': 'အမှန်တကယ် လက်ကျန်',
  'Transfer': 'ငွေလွှဲရန်',
  'Transfer fees': 'ငွေလွှဲခ',
  'Fee': 'ဝန်ဆောင်ခ',
  'Fee (optional)': 'ဝန်ဆောင်ခ (ရှိလျှင်)',
  'Transfers and adjustments': 'ငွေလွှဲနှင့် စာရင်းညှိမှတ်တမ်း',
  'Adjustment': 'ညှိငွေ',
  'No wallet movements yet': 'ငွေလွှဲ၊ စာရင်းညှိမှတ်တမ်း မရှိသေးပါ',
  'From': 'ပေးပို့မည့်အိတ်',
  'To': 'လက်ခံမည့်အိတ်',
  'Total debit': 'စုစုပေါင်း နုတ်ငွေ',
  'Only the fee counts as spending.':
      'ငွေလွှဲခကိုသာ အသုံးစရိတ်အဖြစ် မှတ်တမ်းတင်ပါမည်။',
  'This changes your balance only. Income and spending stay the same.':
      'လက်ကျန်သာ ပြောင်းမည်။ ဝင်ငွေနှင့် ထွက်ငွေ မပြောင်းပါ။',
  'Undo': 'ပြန်ဖျက်ရန်',
  'Undo this movement?': 'ဤမှတ်တမ်းကို ပြန်ဖျက်မလား။',
  'Balances and any fee will be reversed.':
      'လက်ကျန်ငွေနှင့် ဝန်ဆောင်ခတို့ကို မူလအတိုင်း ပြန်ညှိပါမည်။',
  'Balance changed. Reopen and check again.':
      'လက်ကျန် ပြောင်းသွားပါပြီ။ ပြန်ဖွင့်ပြီး စစ်ဆေးပါ။',
  'Insufficient funds including fee': 'ဝန်ဆောင်ခအပါအဝင် လက်ကျန်ငွေ မလုံလောက်ပါ',
  'Choose different wallets': 'မတူသော ပိုက်ဆံအိတ်နှစ်ခု ရွေးပါ',
  'Wallet name already exists': 'ဤအမည်ဖြင့် ပိုက်ဆံအိတ် ရှိပြီးသားပါ',
  'Wallet no longer exists': 'ဤပိုက်ဆံအိတ် မရှိတော့ပါ',
  'Enter a wallet name': 'ပိုက်ဆံအိတ်အမည် ထည့်ပါ',
  'Search': 'ရှာရန်',
  'Search all dates': 'ရက်အားလုံးတွင် ရှာရန်',
  'Note, category, wallet or amount':
      'မှတ်စု၊ အမျိုးအစား၊ အိတ် သို့မဟုတ် ငွေပမာဏ',
  'No matching transactions': 'ကိုက်ညီသော ငွေစာရင်း မရှိပါ',
  'Show more': 'ထပ်ကြည့်ရန်',
  'Duplicate transaction': 'စာရင်းမိတ္တူ ထည့်ရန်',
  'Add transaction': 'စာရင်းထည့်ရန်',
  'New transaction': 'စာရင်းအသစ်',
  'Edit transaction': 'စာရင်းပြင်ရန်',
  'Update transaction': 'ပြင်ဆင်ချက် သိမ်းရန်',
  'Save transaction': 'စာရင်းသိမ်းရန်',
  'Delete transaction': 'စာရင်းဖျက်ရန်',
  'Delete this transaction?': 'ဤစာရင်းကို ဖျက်မလား။',
  'This removes it from your balance and reports. This cannot be undone.':
      'လက်ကျန်နှင့် အစီရင်ခံစာမှ ဖယ်ရှားမည်။ ပြန်ယူ၍ မရပါ။',
  'Transaction deleted': 'စာရင်းဖျက်ပြီးပါပြီ',
  'Date': 'ရက်စွဲ',
  'Time': 'အချိန်',
  'Date & time': 'ရက်စွဲနှင့် အချိန်',
  'Choose transaction date': 'စာရင်းရက်စွဲ ရွေးပါ',
  'Choose transaction dates': 'စာရင်းရက်များ ရွေးပါ',
  'Choose transaction time': 'စာရင်းအချိန် ရွေးပါ',
  'Filter by date': 'ရက်စွဲဖြင့် စစ်ရန်',
  'Filter by category': 'အမျိုးအစားဖြင့် စစ်ရန်',
  'Choose a quick range or select exact dates.':
      'ကာလ သို့မဟုတ် ရက်အတိအကျ ရွေးပါ။',
  'Choose date range': 'ရက်အပိုင်းအခြား ရွေးပါ',
  'Last 7 days': 'ပြီးခဲ့သော ၇ ရက်',
  'Today': 'ယနေ့',
  'Yesterday': 'မနေ့က',
  'Next month': 'နောက်လ',
  'Previous month': 'ယခင်လ',
  'This Week': 'ယခုအပတ်',
  'This Month': 'ယခုလ',
  'January': 'ဇန်နဝါရီ',
  'February': 'ဖေဖော်ဝါရီ',
  'March': 'မတ်',
  'April': 'ဧပြီ',
  'May': 'မေ',
  'June': 'ဇွန်',
  'July': 'ဇူလိုင်',
  'August': 'ဩဂုတ်',
  'September': 'စက်တင်ဘာ',
  'October': 'အောက်တိုဘာ',
  'November': 'နိုဝင်ဘာ',
  'December': 'ဒီဇင်ဘာ',
  'AM': 'နံနက်',
  'PM': 'ညနေ',
  'Amount': 'ငွေပမာဏ',
  'Enter an amount': 'ငွေပမာဏ ထည့်ပါ',
  'Enter a valid amount': 'မှန်ကန်သော ငွေပမာဏ ထည့်ပါ',
  'Enter an amount greater than zero': 'သုညထက်ကြီးသော ငွေပမာဏ ထည့်ပါ',
  'Amount must be greater than zero': 'ငွေပမာဏသည် သုညထက် ကြီးရမည်',
  'Cannot divide by zero': 'သုညဖြင့် စား၍မရပါ',
  'Complete the calculation': 'တွက်ချက်မှုကို အပြီးသတ်ပါ',
  'The result is too large': 'ရလဒ် ကြီးလွန်းပါသည်',
  'Note': 'မှတ်စု',
  'Note (optional)': 'မှတ်စု (ရှိလျှင်)',
  'Optional details': 'အပိုအချက်အလက်',
  'Keep the note under 200 characters': 'မှတ်စု စာလုံး ၂၀၀ ထက်မပိုပါစေနှင့်',
  'Name': 'အမည်',
  'Enter a name': 'အမည် ထည့်ပါ',
  'Add': 'ထည့်ရန်',
  'Save': 'သိမ်းရန်',
  'Save changes': 'ပြင်ဆင်ချက် သိမ်းရန်',
  'Delete': 'ဖျက်ရန်',
  'Cancel': 'မလုပ်တော့ပါ',
  'Clear': 'ရှင်းရန်',
  'Close': 'ပိတ်ရန်',
  'Done': 'ပြီးပါပြီ',
  'Apply': 'အသုံးပြုရန်',
  'Try again': 'ပြန်လုပ်ရန်',
  'No transactions yet': 'ငွေစာရင်း မရှိသေးပါ',
  'Tap + to add your first income or expense.':
      'ပထမဆုံး ဝင်ငွေ သို့မဟုတ် ထွက်ငွေ ထည့်ရန် + ကိုနှိပ်ပါ။',
  'Tap an entry to edit or delete it.':
      'ပြင်ရန်၊ မိတ္တူထည့်ရန် သို့မဟုတ် ဖျက်ရန် စာရင်းကိုနှိပ်ပါ။',
  'Clear a filter or choose a different date range.':
      'စစ်ထုတ်မှုကို ရှင်းပါ သို့မဟုတ် အခြားရက်များ ရွေးပါ။',
  'Try another month or add a new entry.':
      'အခြားလ ရွေးပါ သို့မဟုတ် စာရင်းအသစ် ထည့်ပါ။',
  'Pull down to try again.': 'ပြန်လုပ်ရန် အောက်သို့ ဆွဲပါ။',
  'Your records are still stored on this device.':
      'မှတ်တမ်းများ ဤစက်ထဲတွင် ရှိနေဆဲပါ။',
  'Try loading your local records again.':
      'စက်ထဲရှိ မှတ်တမ်းများကို ပြန်ဖွင့်ကြည့်ပါ။',
  'See where your money goes': 'ငွေသုံးစွဲမှုကို လေ့လာပါ',
  'Total expenses': 'စုစုပေါင်း အသုံးစရိတ်',
  'Spending by category': 'အမျိုးအစားအလိုက် သုံးစွဲငွေ',
  'No expenses in this period': 'ဤကာလအတွင်း ထွက်ငွေမရှိပါ',
  'Add an expense to see your spending breakdown.':
      'သုံးစွဲမှု အသေးစိတ်ကြည့်ရန် ထွက်ငွေထည့်ပါ။',
  'Food': 'စားသောက်စရိတ်',
  'Transport': 'သွားလာစရိတ်',
  'Shopping': 'ဈေးဝယ်',
  'Bills': 'ဘေလ်များ',
  'Health': 'ကျန်းမာရေး',
  'Other': 'အခြား',
  'Salary': 'လစာ',
  'Freelance': 'အလွတ်တန်းအလုပ်',
  'Gift': 'လက်ဆောင်',
  'Savings': 'စုငွေ',
  'Category': 'အမျိုးအစား',
  'Categories': 'အမျိုးအစားများ',
  'All categories': 'အားလုံး',
  'Choose a category': 'အမျိုးအစား ရွေးပါ',
  'Manage categories': 'အမျိုးအစားများ စီမံရန်',
  'Category name': 'အမျိုးအစားအမည်',
  'Enter a category name': 'အမျိုးအစားအမည် ထည့်ပါ',
  'Color': 'အရောင်',
  'Icon': 'အိုင်ကွန်',
  'New category': 'အမျိုးအစားအသစ်',
  'Add category': 'အမျိုးအစား ထည့်ရန်',
  'Edit category': 'အမျိုးအစား ပြင်ရန်',
  'Archive category': 'အမျိုးအစား သိမ်းထားရန်',
  'Restore category': 'ပြန်လည်အသုံးပြုရန်',
  'Archive': 'သိမ်းထားရန်',
  'Archived': 'သိမ်းထားသည်',
  'Category archived': 'အမျိုးအစား သိမ်းထားပြီးပါပြီ',
  'Category restored': 'အမျိုးအစား ပြန်ဖွင့်ပြီးပါပြီ',
  'Category deleted': 'အမျိုးအစား ဖျက်ပြီးပါပြီ',
  'Delete permanently': 'အပြီးဖျက်ရန်',
  'This category is hidden from new transactions.':
      'စာရင်းအသစ်များတွင် ဤအမျိုးအစားကို ဖျောက်ထားသည်။',
  'Choose how you want to manage this category.':
      'ဤအမျိုးအစားအတွက် လုပ်ဆောင်ချက် ရွေးပါ။',
  'This category is in use. Archive it instead.':
      'အသုံးပြုနေဆဲ ဖြစ်သောကြောင့် သိမ်းထားနိုင်ပါသည်။',
  'Archived categories stay on old transactions and reports, but no longer appear when adding a new entry.':
      'သိမ်းထားသည့် အမျိုးအစားများကို စာရင်းဟောင်းနှင့် အစီရင်ခံစာများတွင်သာ တွေ့ရမည်။',
  'Old transactions and reports will keep this category. It will be hidden when you add a new transaction.':
      'စာရင်းဟောင်းများတွင် ဆက်ရှိမည်။ စာရင်းအသစ်ထည့်ချိန်တွင် မပေါ်တော့ပါ။',
  'A category can only be deleted when no transactions, budgets, templates, or recurring rules use it.':
      'စာရင်း၊ ဘတ်ဂျက်၊ ပုံစံနှင့် ပုံမှန်စာရင်းတို့တွင် အသုံးမပြုမှသာ ဖျက်နိုင်သည်။',
  'Tap + to create your first category.':
      'အမျိုးအစားအသစ် ထည့်ရန် + ကိုနှိပ်ပါ။',
  'Categories are still loading. Try again.':
      'အမျိုးအစားများ ဖွင့်နေပါသည်။ ပြန်လုပ်ပါ။',
  'Monthly budgets': 'လစဉ်ဘတ်ဂျက်',
  'Manage': 'စီမံရန်',
  'Budget used': 'အသုံးပြုပြီး',
  'Total planned budget': 'စုစုပေါင်း လျာထားငွေ',
  'Unallocated income': 'မခွဲဝေရသေးသော ဝင်ငွေ',
  'Over planned': 'ဝင်ငွေထက် ပိုလျာထားငွေ',
  'No category budgets set for this month.':
      'ယခုလအတွက် ဘတ်ဂျက် မသတ်မှတ်ရသေးပါ။',
  'Category limits': 'အမျိုးအစားအလိုက် ကန့်သတ်ငွေ',
  'Set one spending limit for each expense category. Transactions are compared with the limit automatically.':
      'ထွက်ငွေအမျိုးအစားတိုင်းအတွက် ကန့်သတ်ငွေ သတ်မှတ်ပါ။ သုံးစွဲငွေနှင့် အလိုအလျောက် နှိုင်းယှဉ်ပေးမည်။',
  'Add a category limit to start tracking your monthly plan.':
      'လစဉ်အစီအစဉ်အတွက် ကန့်သတ်ငွေ သတ်မှတ်ပါ။',
  'Monthly limit': 'လစဉ်ကန့်သတ်ငွေ',
  'Limit reached': 'ကန့်သတ်ငွေ ပြည့်ပြီ',
  'Approaching limit': 'ကန့်သတ်ငွေ ပြည့်ခါနီးပြီ',
  'New budget': 'ဘတ်ဂျက်အသစ်',
  'Add budget': 'ဘတ်ဂျက် ထည့်ရန်',
  'Edit budget': 'ဘတ်ဂျက် ပြင်ရန်',
  'Delete budget': 'ဘတ်ဂျက် ဖျက်ရန်',
  'Delete this budget?': 'ဤဘတ်ဂျက်ကို ဖျက်မလား။',
  'Your transactions will stay unchanged. Only this spending limit will be removed.':
      'ကန့်သတ်ငွေကိုသာ ဖယ်ရှားမည်။ ငွေစာရင်းများ မပြောင်းပါ။',
  'Expense category': 'ထွက်ငွေ အမျိုးအစား',
  'Choose an expense category': 'ထွက်ငွေ အမျိုးအစား ရွေးပါ',
  'Enter a budget amount greater than zero': 'သုညထက်ကြီးသော ဘတ်ဂျက် ထည့်ပါ',
  'Warn me when I reach': 'သတိပေးရမည့် ရာခိုင်နှုန်း',
  'The progress bar turns amber at this percentage.':
      'ဤရာခိုင်နှုန်းရောက်လျှင် အဝါရောင်ပြမည်။',
  'Your spending is measured from the first to the last day of this month.':
      'လစမှ လကုန်အထိ သုံးစွဲငွေကို တွက်ပါမည်။',
  'This category already has a budget for this month.':
      'ဤအမျိုးအစားအတွက် ယခုလ ဘတ်ဂျက်ရှိပြီးသားပါ။',
  'Every active expense category already has a budget for this month.':
      'ယခုလအတွက် ထွက်ငွေအမျိုးအစားအားလုံးတွင် ဘတ်ဂျက်ရှိပြီးသားပါ။',
  'Recurring transactions': 'ပုံမှန်ငွေစာရင်းများ',
  'New recurring transaction': 'ပုံမှန်စာရင်းအသစ်',
  'Edit recurring transaction': 'ပုံမှန်စာရင်း ပြင်ရန်',
  'Add recurring transaction': 'ပုံမှန်စာရင်း ထည့်ရန်',
  'Delete recurring transaction': 'ပုံမှန်စာရင်း ဖျက်ရန်',
  'Delete this recurring transaction?': 'ဤပုံမှန်စာရင်းကို ဖျက်မလား။',
  'Transactions already created by this rule will remain in History.':
      'ထည့်ပြီးသော စာရင်းများ မှတ်တမ်းတွင် ကျန်ရှိမည်။',
  'No recurring transactions': 'ပုံမှန်ငွေစာရင်း မရှိသေးပါ',
  'Automate regular income and expenses such as salary, rent, or subscriptions.':
      'လစာ၊ အိမ်လခနှင့် လစဉ်ကြေးများကို အလိုအလျောက် ထည့်ပါ။',
  'Automatic rules record entries when due. Confirm manual bills in Financial planning. Paused rules keep their schedule.':
      'အလိုအလျောက်စာရင်းကို သတ်မှတ်ချိန်တွင် ထည့်မည်။ ကိုယ်တိုင်ပေးချေမှုကို ငွေကြေးစီမံချက်တွင် အတည်ပြုပါ။ ခေတ္တရပ်ထားပါက အချိန်ဇယားသာ သိမ်းထားမည်။',
  'Create an active category for this transaction type first.':
      'အသုံးပြုနိုင်သော အမျိုးအစားတစ်ခု အရင်ထည့်ပါ။',
  'Daily': 'နေ့စဉ်',
  'Weekly': 'အပတ်စဉ်',
  'Monthly': 'လစဉ်',
  'Yearly': 'နှစ်စဉ်',
  'Active': 'ဖွင့်ထားသည်',
  'Paused': 'ခေတ္တရပ်ထားသည်',
  'Schedule': 'အချိန်ဇယား',
  'Frequency': 'အကြိမ်ရေ',
  'First due date': 'စတင်မည့်ရက်',
  'Choose first due date': 'စတင်မည့်ရက် ရွေးပါ',
  'Next transaction': 'နောက်တစ်ကြိမ်',
  'Home internet': 'အိမ်သုံးအင်တာနက်',
  'Resume from today': 'ယနေ့မှ ပြန်စရန်',
  'Record all missed entries': 'ကျန်ခဲ့သမျှ ထည့်ရန်',
  'Resume recurring transaction?': 'ပုံမှန်စာရင်း ပြန်စမလား။',
  'Language': 'ဘာသာစကား',
  'Help': 'အကူအညီ',
  'Preferences': 'နှစ်သက်ရာ သတ်မှတ်ချက်များ',
  'Money setup': 'ငွေစာရင်း သတ်မှတ်ချက်များ',
  'Add, edit, archive, or delete':
      'ထည့်ရန်၊ ပြင်ရန်၊ သိမ်းထားရန် သို့မဟုတ် ဖျက်ရန်',
  'Automate salary, rent, bills, and subscriptions':
      'လစာ၊ အိမ်လခ၊ ဘေလ်နှင့် လစဉ်ကြေးများ အလိုအလျောက် ထည့်ရန်',
  'Local-first by design': 'စက်ထဲတွင် သိမ်းဆည်းသည်',
  'Kyat Flow stores your records locally. Device backups may include them.':
      'Kyat Flow သည် မှတ်တမ်းများကို ဤစက်တွင် သိမ်းသည်။ စက်၏ အရန်မိတ္တူတွင်လည်း ပါနိုင်သည်။',
  'About': 'အကြောင်း',
  'About Kyat Flow': 'Kyat Flow အကြောင်း',
  'Version 1.0.0': 'ဗားရှင်း 1.0.0',
  'Week starts on': 'အပတ်စတင်ရက်',
  'Monday': 'တနင်္လာနေ့',
  'Currency': 'ငွေကြေး',
  'Myanmar Kyat (Mmk)': 'မြန်မာကျပ်',
  'Data': 'ဒေတာ',
  'Backup & restore': 'အရန်သိမ်းနှင့် ပြန်ယူရန်',
  'Protect or recover your local records':
      'မှတ်တမ်းများ ကာကွယ်ရန် သို့မဟုတ် ပြန်ယူရန်',
  'CSV export remains available from Home for spreadsheet viewing.':
      'ဇယားဖြင့်ကြည့်ရန် ပင်မစာမျက်နှာမှ CSV ထုတ်နိုင်သည်။',
  'Export CSV backup': 'CSV မိတ္တူ ထုတ်ရန်',
  'Backup created': 'အရန်မိတ္တူ သိမ်းပြီးပါပြီ',
  'Backup file': 'အရန်ဖိုင်',
  'Create backup': 'အရန်သိမ်းရန်',
  'Restore backup': 'အရန်ဖိုင်မှ ပြန်ယူရန်',
  'Your data stays yours': 'သင့်ဒေတာကို သင်ပိုင်သည်',
  'A Kyat Flow backup contains your categories, wallets, transactions, budgets, rules and financial plans. Anyone with the file can read it. Keep a copy somewhere safe.':
      'အရန်ဖိုင်တွင် ပိုက်ဆံအိတ်၊ ငွေစာရင်း၊ အမျိုးအစား၊ ဘတ်ဂျက်၊ ငွေကြေးစီမံချက်နှင့် ပုံမှန်စာရင်းများ ပါဝင်သည်။ ဖိုင်ရထားသူတိုင်း ဖတ်နိုင်သဖြင့် လုံခြုံစွာ သိမ်းပါ။',
  'Save or share a restorable .kyatflow file':
      'ပြန်ယူနိုင်သော .kyatflow ဖိုင် သိမ်းရန် သို့မဟုတ် မျှဝေရန်',
  'Preview a backup before changing local data':
      'ဒေတာမပြောင်းမီ အရန်ဖိုင်ကို ကြိုကြည့်ရန်',
  'Merge keeps your current records and skips duplicates. Replace removes current records and restores the backup exactly.':
      'ပေါင်းစည်းလျှင် လက်ရှိစာရင်းကို ထိန်းထားပြီး ထပ်နေသည်များကို ကျော်မည်။ အစားထိုးလျှင် လက်ရှိစာရင်းကို ဖယ်ရှားပြီး အရန်ဖိုင်အတိုင်း ပြန်ယူမည်။',
  'Restore this backup?': 'ဤအရန်ဖိုင်မှ ပြန်ယူမလား။',
  'Merge with current data': 'လက်ရှိဒေတာနှင့် ပေါင်းရန်',
  'Replace all current data': 'လက်ရှိဒေတာအားလုံး အစားထိုးရန်',
  'Replace all current data?': 'လက်ရှိဒေတာအားလုံး အစားထိုးမလား။',
  'Replace and restore': 'အစားထိုးပြီး ပြန်ယူရန်',
  'Restore complete': 'ပြန်ယူပြီးပါပြီ',
  'Restore failed. Your existing data was not changed.':
      'ပြန်ယူ၍ မရပါ။ လက်ရှိဒေတာ မပြောင်းလဲပါ။',
  'All current financial data, including wallets and plans, will be removed and replaced with the backup.':
      'လက်ရှိ ပိုက်ဆံအိတ်၊ ငွေစာရင်း၊ အမျိုးအစား၊ ဘတ်ဂျက်၊ ငွေကြေးစီမံချက်နှင့် ပုံမှန်စာရင်းများကို ဖယ်ရှားပြီး အရန်ဖိုင်မှ အစားထိုးမည်။',
  'Backup saved, but the share menu could not open.':
      'အရန်ဖိုင် သိမ်းပြီးပါပြီ။ မျှဝေသည့် မီနူး ဖွင့်မရပါ။',
  'Could not save changes': 'ပြင်ဆင်ချက် သိမ်းမရပါ',
  'Could not read the selected backup.': 'ရွေးထားသော အရန်ဖိုင် ဖတ်မရပါ။',
  'Could not create the backup.': 'အရန်ဖိုင် ပြုလုပ်မရပါ။',
  'Could not export the backup. Please try again.':
      'အရန်ဖိုင် ထုတ်မရပါ။ ပြန်လုပ်ပါ။',
  'Could not calculate expense analytics': 'အသုံးစရိတ် တွက်မရပါ',
  'Could not load your local data': 'စက်ထဲရှိ ဒေတာ ဖွင့်မရပါ',
  'Could not load budgets': 'ဘတ်ဂျက်များ ဖွင့်မရပါ',
  'Could not load categories': 'အမျိုးအစားများ ဖွင့်မရပါ',
  'Could not load monthly budgets': 'လစဉ်ဘတ်ဂျက် ဖွင့်မရပါ',
  'Could not load recurring transactions': 'ပုံမှန်စာရင်းများ ဖွင့်မရပါ',
  'Could not load transaction history': 'ငွေမှတ်တမ်း ဖွင့်မရပါ',
  'Could not open the budget editor': 'ဘတ်ဂျက်ပြင်ရန် ဖွင့်မရပါ',
  'Could not open the recurring editor.': 'ပုံမှန်စာရင်းပြင်ရန် ဖွင့်မရပါ။',
  'Could not save this transaction. Please try again.':
      'စာရင်းသိမ်းမရပါ။ ပြန်လုပ်ပါ။',
  'Could not save this recurring transaction.': 'ပုံမှန်စာရင်း သိမ်းမရပါ။',
  'Could not save this category. Please try again.':
      'အမျိုးအစား သိမ်းမရပါ။ ပြန်လုပ်ပါ။',
  'Could not save this budget. Please try again.':
      'ဘတ်ဂျက် သိမ်းမရပါ။ ပြန်လုပ်ပါ။',
  'Could not delete this transaction': 'စာရင်းဖျက်မရပါ',
  'Could not delete this recurring transaction.': 'ပုံမှန်စာရင်း ဖျက်မရပါ။',
  'Could not delete this category': 'အမျိုးအစား ဖျက်မရပါ',
  'Could not delete this budget. Please try again.':
      'ဘတ်ဂျက် ဖျက်မရပါ။ ပြန်လုပ်ပါ။',
  'Could not update this rule.': 'ပုံမှန်စာရင်း ပြင်မရပါ။',
  'Could not update this category': 'အမျိုးအစား ပြင်မရပါ',
  'A quick guide to tracking your money': 'ငွေစာရင်းမှတ်နည်း အတိုချုပ်',
  'How to use Kyat Flow': 'Kyat Flow အသုံးပြုနည်း',
  'A simple daily habit': 'နေ့စဉ် အလေ့အကျင့်',
  'Add income when you receive it and record each expense as it happens. Your monthly picture becomes clearer every day.':
      'ငွေရလျှင် ဝင်ငွေထည့်ပြီး သုံးတိုင်း ထွက်ငွေ မှတ်ပါ။ လစဉ်ငွေစာရင်း ပိုရှင်းလင်းလာပါမည်။',
  'Start here': 'ဒီမှာ စတင်ပါ',
  'Add your income': 'ဝင်ငွေထည့်ပါ',
  'Tap the + button, choose Income, select Salary or another source, enter the amount, then save.':
      '+ ကိုနှိပ်ပါ။ ဝင်ငွေနှင့် လစာစသည့် အမျိုးအစားကို ရွေးပါ။ ငွေပမာဏထည့်ပြီး သိမ်းပါ။',
  'Record an expense': 'ထွက်ငွေ မှတ်ပါ',
  'Tap +, choose Expense, select a category, enter the amount, and add an optional note.':
      '+ ကိုနှိပ်ပါ။ ထွက်ငွေနှင့် အမျိုးအစားကို ရွေးပါ။ ပမာဏနှင့် လိုအပ်ပါက မှတ်စုထည့်ပါ။',
  'Check your overview': 'ခြုံငုံကြည့်ပါ',
  'Home counts entries through the current time. Future entries appear in History as scheduled. Use the Date filter to find a future month.':
      'ပင်မစာမျက်နှာတွင် လက်ရှိအချိန်အထိ တွက်ပေးသည်။ ကြိုတင်စာရင်းများကို မှတ်တမ်းတွင် ရက်စွဲဖြင့် ရှာနိုင်သည်။',
  'Stay on track': 'ပုံမှန်စစ်ဆေးပါ',
  'Set monthly limits': 'လစဉ် ကန့်သတ်ငွေ သတ်မှတ်ပါ',
  'On Home, tap Manage beside Monthly budgets. Choose a category, enter its limit, and select when Kyat Flow should warn you. The summary shows your total plan and unallocated income.':
      'ပင်မတွင် လစဉ်ဘတ်ဂျက်ဘေးမှ စီမံရန်ကို နှိပ်ပါ။ အမျိုးအစား၊ ကန့်သတ်ငွေနှင့် သတိပေးရမည့် ပမာဏရွေးပါ။ လျာထားငွေနှင့် မခွဲဝေရသေးသည့် ဝင်ငွေကို ကြည့်နိုင်သည်။',
  'Automate regular entries': 'ပုံမှန်စာရင်း အလိုအလျောက် ထည့်ပါ',
  'Open Settings → Recurring transactions to schedule salary, rent, internet, subscriptions, or other regular entries. When resuming a paused rule, choose to skip or record missed entries.':
      'ဆက်တင်ရှိ ပုံမှန်ငွေစာရင်းတွင် လစာ၊ အိမ်လခနှင့် လစဉ်ကြေးများ သတ်မှတ်ပါ။ ပြန်စချိန်တွင် ကျန်ခဲ့သောစာရင်းများ ထည့်ရန် သို့မဟုတ် ကျော်ရန် ရွေးပါ။',
  'Review your spending': 'သုံးစွဲငွေ ပြန်စစ်ပါ',
  'Use Analytics to compare This Week and This Month. In History, filter by type, exact dates, or category. Tap a transaction to edit or delete it.':
      'သုံးသပ်ချက်တွင် ယခုအပတ်နှင့် ယခုလကို နှိုင်းယှဉ်ပါ။ မှတ်တမ်းတွင် ရက်နှင့် အမျိုးအစားအလိုက် စစ်ပါ။ စာရင်းကိုနှိပ်ပြီး ပြင်ရန် သို့မဟုတ် ဖျက်ရန် ရွေးပါ။',
  'Keep a backup': 'အရန်မိတ္တူ သိမ်းပါ',
  'Open Settings → Backup & restore to create a restorable Kyat Flow backup. Keep CSV export from Home for spreadsheet viewing.':
      'ဆက်တင်တွင် အရန်သိမ်းနှင့် ပြန်ယူရန်ကို ရွေးပါ။ ဇယားကြည့်ရန် ပင်မမှ CSV ထုတ်ပါ။',
  'Helpful reminders': 'သတိပြုရန်',
  'Record spending when it happens': 'သုံးသည့်အချိန်တွင် မှတ်ပါ',
  'Small purchases are easy to forget. A quick entry keeps your monthly totals reliable.':
      'အသေးစားဝယ်ယူမှုများ မေ့တတ်သဖြင့် ချက်ချင်းမှတ်ပါ။',
  'Use notes for details': 'မှတ်စုတွင် အသေးစိတ်ရေးပါ',
  'Notes such as “Groceries” or “Weekend bus” make similar transactions easier to understand later.':
      'ဈေးဖိုး၊ ကားခ စသည့် မှတ်စုများဖြင့် နောက်မှ ပြန်ခွဲခြားနိုင်ပါသည်။',
  'Keep categories tidy': 'အမျိုးအစားများ စီမံပါ',
  'Open Settings → Manage categories to add or edit categories. Archive one to hide it from new entries while keeping its old transactions and reports.':
      'ဆက်တင်မှ အမျိုးအစားများ စီမံရန်ကို ရွေးပါ။ စာရင်းဟောင်း မပျက်ဘဲ အသစ်များတွင် မပေါ်စေရန် သိမ်းထားပါ။',
  'Your local records': 'စက်ထဲရှိ မှတ်တမ်းများ',
  'Kyat Flow stores records locally. Device backups may include them. Create a restorable backup regularly and before reinstalling or changing phones.':
      'မှတ်တမ်းများကို စက်တွင် သိမ်းသည်။ စက်အရန်ဖိုင်တွင်လည်း ပါနိုင်သည်။ ဖုန်းမပြောင်းမီ၊ အက်ပ်ပြန်မတင်မီနှင့် ပုံမှန် အရန်သိမ်းပါ။',
  'Open Wallets on Home to set opening balances, transfer money or reconcile a counted balance. Only transfer fees count as spending.':
      'ပင်မမှ ပိုက်ဆံအိတ်ကို ဖွင့်ပြီး အဖွင့်လက်ကျန် ထည့်ပါ။ ငွေလွှဲနိုင်ပြီး လက်ကျန်အမှန်နှင့် စာရင်းညှိနိုင်သည်။ ငွေလွှဲခသာ စရိတ်ဖြစ်သည်။',
  'Search all dates in History. Tap a result and choose Duplicate transaction to save a new copy dated today.':
      'မှတ်တမ်းတွင် ရက်အားလုံး ရှာပါ။ ရလဒ်ကိုနှိပ်ပြီး စာရင်းမိတ္တူထည့်ရန် ရွေးပါ။ ယနေ့ရက်စွဲဖြင့် သိမ်းနိုင်သည်။',
  'No expense categories': 'ထွက်ငွေ အမျိုးအစား မရှိပါ',
  'No income categories': 'ဝင်ငွေ အမျိုးအစား မရှိပါ',
  'Add an expense category before saving.': 'ထွက်ငွေ အမျိုးအစား အရင်ထည့်ပါ။',
  'Add an income category before saving.': 'ဝင်ငွေ အမျိုးအစား အရင်ထည့်ပါ။',
  'A expense category already uses this name.':
      'ဤထွက်ငွေအမျိုးအစားအမည် ရှိပြီးသားပါ။',
  'A income category already uses this name.':
      'ဤဝင်ငွေအမျိုးအစားအမည် ရှိပြီးသားပါ။',
  'Open Financial planning in Settings to confirm bills, set reminders and save toward goals. Copy last month’s limits with optional rollover, then check your forecast in Monthly comparison.':
      'ဆက်တင်ရှိ ငွေကြေးစီမံချက်တွင် ပေးချေမှုကို အတည်ပြု၊ သတိပေးချက်သတ်မှတ်ပြီး ရည်မှန်းချက်အတွက် ငွေစုပါ။ ယခင်လဘတ်ဂျက်နှင့် လက်ကျန်ကို ကူးယူနိုင်ပြီး လအလိုက် နှိုင်းယှဉ်ချက်တွင် ခန့်မှန်းအသုံးစရိတ်ကို ကြည့်ပါ။',
  'Financial planning': 'ငွေကြေးစီမံချက်',
  'Bills & savings': 'ပေးရန်ငွေနှင့် စုငွေ',
  'Bills, savings and forecasts': 'ပေးရန်ငွေ၊ စုငွေနှင့် ခန့်မှန်းချက်များ',
  'Bills due': 'ပေးရန်ငွေ',
  'Upcoming bills': 'မကြာမီ ပေးရန်ငွေ',
  '7 days': '၇ ရက်',
  '30 days': '၃၀ ရက်',
  'Balance after bills': 'ပေးချေပြီး လက်ကျန်',
  'Next payments': 'နောက်တစ်ကြိမ် ပေးရန်',
  'One upcoming payment per schedule.':
      'အချိန်ဇယားတစ်ခုလျှင် နောက်တစ်ကြိမ်သာ ပြထားသည်။',
  'Includes overdue bills and repeats. Other income and spending excluded.':
      'ရက်လွန်ငွေနှင့် ထပ်မံပေးရမည့်ငွေများ ပါသည်။ အခြားဝင်ငွေ၊ ထွက်ငွေများ မပါပါ။',
  'Overdue': 'ရက်လွန်',
  'Add bill': 'ပေးရန်ငွေ ထည့်ရန်',
  'Bill name': 'ပေးရန်ငွေ အမည်',
  'Due date': 'ပေးရမည့်ရက်',
  'Once': 'တစ်ကြိမ်',
  'Manual': 'ကိုယ်တိုင်',
  'Automatic': 'အလိုအလျောက်',
  'Confirm manually': 'ကိုယ်တိုင် အတည်ပြုမည်',
  'Wait for confirmation before recording an expense.':
      'အတည်ပြုပြီးမှသာ ထွက်ငွေ မှတ်မည်။',
  'Record automatically when due, including missed dates.':
      'သတ်မှတ်ရက်ရောက်လျှင် ကျန်ခဲ့သောရက်များအပါအဝင် အလိုအလျောက် မှတ်မည်။',
  'No bills due in this period.': 'ယခုကာလတွင် ပေးရန်ငွေ မရှိပါ။',
  'Bill details': 'ပေးရန်ငွေ အသေးစိတ်',
  'Regular amount': 'ပုံမှန်ပမာဏ',
  'This payment only': 'ယခုတစ်ကြိမ် ပမာဏ',
  'Payment reminder': 'ငွေပေးရန် သတိပေးချက်',
  'Off': 'ပိတ်ထားမည်',
  'On the due date': 'ပေးရမည့်နေ့',
  '1 day before': '၁ ရက်ကြို',
  '3 days before': '၃ ရက်ကြို',
  '7 days before': '၇ ရက်ကြို',
  'Local alerts at 9 AM. Delivery depends on device settings.':
      'နံနက် ၉ နာရီတွင် သတိပေးမည်။ ဖုန်းဆက်တင်အပေါ် မူတည်သည်။',
  'Enable notifications in device settings or choose Off.':
      'ဖုန်းဆက်တင်တွင် သတိပေးချက်ဖွင့်ပါ သို့မဟုတ် ပိတ်ထားမည်ကို ရွေးပါ။',
  'Record payment now': 'ပေးပြီးကြောင်း မှတ်ရန်',
  'Only record money already paid.': 'ပေးချေပြီးသော ငွေကိုသာ မှတ်ပါ။',
  'Skip this payment': 'ယခုတစ်ကြိမ် ကျော်ရန်',
  'End schedule': 'အချိန်ဇယား ရပ်ရန်',
  'Confirm': 'အတည်ပြုရန်',
  'No expense will be added. Previous entries stay in History.':
      'ထွက်ငွေ ထည့်မည်မဟုတ်ပါ။ အရင်စာရင်းများ မှတ်တမ်းတွင် ဆက်ရှိမည်။',
  'Possible duplicate': 'စာရင်းထပ်နေနိုင်သည်',
  'A similar payment exists. Skip this payment if already recorded.':
      'အလားတူ စာရင်းရှိသည်။ မှတ်ပြီးသားဖြစ်လျှင် ယခုတစ်ကြိမ် ကျော်ပါ။',
  'Record anyway': 'ထပ်မှတ်ရန်',
  'Enter a name and select a category and wallet.':
      'အမည်ထည့်ပြီး အမျိုးအစားနှင့် ပိုက်ဆံအိတ် ရွေးပါ။',
  'Savings goals': 'စုငွေရည်မှန်းချက်များ',
  'Savings are set aside within your wallet. Contributions and withdrawals do not change spending.':
      'ပိုက်ဆံအိတ်ထဲတွင် စုငွေသီးသန့် ဖယ်ထားသည်။ စုငွေထည့်ခြင်း၊ ထုတ်ခြင်းဖြင့် အသုံးစရိတ် မပြောင်းပါ။',
  'Add goal': 'ရည်မှန်းချက် ထည့်ရန်',
  'Edit goal': 'ရည်မှန်းချက် ပြင်ရန်',
  'Goal name': 'ရည်မှန်းချက် အမည်',
  'Emergency fund': 'အရေးပေါ်ရန်ပုံငွေ',
  'Education': 'ပညာရေး',
  'Travel': 'ခရီး',
  'Laptop': 'လက်ပ်တော့',
  'Target amount': 'ရည်မှန်းပမာဏ',
  'Deadline (optional)': 'နောက်ဆုံးရက် (ရှိလျှင်)',
  'Deadline passed': 'ရက်ကျော်သွားပြီ',
  'Unallocated': 'မခွဲဝေရသေး',
  'Remaining': 'လိုသေးသောငွေ',
  'Suggested per month': 'တစ်လလျှင် စုသင့်သောငွေ',
  'Contribute': 'စုငွေထည့်ရန်',
  'Withdraw': 'ထုတ်ရန်',
  'Contribution history': 'စုငွေမှတ်တမ်း',
  'No contributions yet': 'စုငွေမထည့်ရသေးပါ',
  'Savings milestone reached!': 'စုငွေမှတ်တိုင်တစ်ခု ရောက်ပြီ။',
  'Goal reached!': 'ရည်မှန်းချက် ပြည့်ပြီ။',
  'Enter a name and a positive target.': 'အမည်နှင့် သုညထက်ကြီးသော ပမာဏ ထည့်ပါ။',
  'Cannot withdraw more than saved.': 'စုငွေထက် ပိုထုတ်၍ မရပါ။',
  'Not enough unallocated money in this wallet.':
      'ဤအိတ်တွင် မခွဲဝေရသေးသည့်ငွေ မလုံလောက်ပါ။',
  'Budget templates': 'ဘတ်ဂျက်ပုံစံများ',
  'Copy previous month': 'ယခင်လမှ ကူးယူရန်',
  'Optional rollover per category': 'အမျိုးအစားအလိုက် လက်ကျန် သယ်ယူနိုင်သည်',
  'Save this month as template': 'ဤလကို ပုံစံအဖြစ် သိမ်းရန်',
  'Template name': 'ပုံစံအမည်',
  'Saved templates': 'သိမ်းထားသော ပုံစံများ',
  'No templates yet': 'ပုံစံ မရှိသေးပါ',
  'Delete template?': 'ဤပုံစံကို ဖျက်မလား။',
  'Preview and edit before applying. Existing budgets and archived categories are skipped.':
      'အသုံးမပြုမီ ကြိုကြည့်ပြီး ပြင်ပါ။ ဘတ်ဂျက်ရှိပြီးသားနှင့် သိမ်းထားသော အမျိုးအစားများကို ကျော်မည်။',
  'No new category limits to copy.': 'ထပ်ကူးယူရန် ကန့်သတ်ငွေ မရှိပါ။',
  'Add budgets before saving a template.': 'ပုံစံမသိမ်းမီ ဘတ်ဂျက် ထည့်ပါ။',
  'Review limits': 'ကန့်သတ်ငွေများ စစ်ရန်',
  'Only unused funds from a closed month can roll over. This is a one-time addition.':
      'ပြီးခဲ့သောလမှ မသုံးရသေးသောငွေကို တစ်ကြိမ်သာ သယ်ယူမည်။',
  'Carry over': 'သယ်ယူရန်',
  'Total planned additions': 'ထပ်လျာထားငွေ စုစုပေါင်း',
  'Budgets added': 'ဘတ်ဂျက်များ ထည့်ပြီးပါပြီ',
  'Monthly comparison': 'လအလိုက် နှိုင်းယှဉ်ချက်',
  'Month to date compared with the full previous month.':
      'ယခုလ ယနေ့အထိနှင့် ယခင်တစ်လလုံးကို နှိုင်းယှဉ်ထားသည်။',
  'Projected month-end spending': 'လကုန် ခန့်မှန်းအသုံးစရိတ်',
  'Estimate based on daily spending, at least the amount spent plus outstanding commitments.':
      'နေ့စဉ်သုံးငွေပေါ် အခြေခံသည်။ အနည်းဆုံး သုံးပြီးငွေနှင့် ပေးရန်ကျန်ငွေ ပေါင်းထားသည်။',
  'days': 'ရက်',
  'Income received': 'ရပြီးဝင်ငွေ',
  'Income still expected': 'ရရန်ကျန် ဝင်ငွေ',
  'Actual spending': 'တကယ်သုံးပြီးငွေ',
  'Bills and scheduled expenses': 'ပေးရန်ငွေနှင့် ကြိုတင်ထွက်ငွေ',
  'Remaining category limits': 'အမျိုးအစားအလိုက် သုံးနိုင်သေးသောငွေ',
  'Projected over budget': 'ဘတ်ဂျက်ထက် ပိုသုံးနိုင်သည့်ငွေ',
  'Net cash flow': 'အသားတင် ငွေစီးဆင်းမှု',
  'Daily average': 'နေ့စဉ် ပျမ်းမျှ',
  'Change': 'ပြောင်းလဲမှု',
};
