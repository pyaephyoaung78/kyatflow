import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/database/database_helper.dart';
import '../../core/utils/recurrence_schedule.dart';
import 'planning.dart';

/// Native queues have limited capacity. Keep the nearest 60 alerts across
/// all bills, replenishing at startup, on resume and on finance changes.
class BillReminders {
  static const channel = MethodChannel('kyatflow/bills');
  int _generation = 0;
  static Future<bool> request() async {
    try {
      return await channel.invokeMethod<bool>('request') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static List<int> times(List<Bill> bills, DateTime now) {
    final times = <int>{};
    for (final bill in bills) {
      final lead = bill.reminder;
      if (lead == null) continue;
      var date = bill.due;
      final earliest = DateTime(
        now.year,
        now.month,
        now.day + lead + (now.hour >= 9 ? 1 : 0),
      );
      if (date.isBefore(earliest)) {
        if (bill.once) continue;
        date = RecurrenceSchedule.firstOccurrenceAfter(
          bill.anchor,
          bill.frequency,
          earliest.subtract(const Duration(milliseconds: 1)),
        );
      }
      for (int i = 0; i < 60; i++) {
        final at = DateTime(date.year, date.month, date.day - lead, 9);
        if (at.isAfter(now)) times.add(at.millisecondsSinceEpoch);
        if (bill.once) break;
        date = bill.next(date);
      }
    }
    return (times.toList()..sort()).take(60).toList();
  }

  Future<void> refresh(DatabaseHelper db, bool burmese) async {
    final token = ++_generation;
    try {
      final bills = await Planning(db).bills();
      if (token != _generation) return;
      await channel.invokeMethod<void>('schedule', {
        'times': times(bills, db.clock()),
        'body': burmese
            ? 'ပေးချေရမည့်ငွေစာရင်းများကို စစ်ဆေးပါ။'
            : 'Review your upcoming payments in Kyat Flow.',
      });
    } on MissingPluginException {
      // In-app reminders remain usable on hosts without a notification plugin.
    } on Exception catch (e) {
      // A notification failure cannot roll back or block financial writes.
      debugPrint('Could not schedule bill reminders: $e');
    }
  }
}
