/// The UI and old backups use major units. Persist and sum integer hundredths.
/// Decimal ties round away from zero, including values such as 1.005.
abstract final class Money {
  // Leave enough precision for the existing double-based form and backup API.
  static const maxMinor = 4503599627370495;

  static int minor(num value) {
    if (!value.isFinite || value.abs() > maxMinor / 100) {
      throw ArgumentError.value(value, 'amount', 'Outside the supported range');
    }
    if (value.abs() < 0.005) return 0;
    final parts = value.abs().toString().split('.');
    final fraction = (parts.length == 1 ? '' : parts.last).padRight(3, '0');
    final units =
        int.parse(parts.first) * 100 +
        int.parse(fraction.substring(0, 2)) +
        (int.parse(fraction[2]) >= 5 ? 1 : 0);
    return value.isNegative ? -units : units;
  }

  static int positiveMinor(num amount) {
    final units = minor(amount);
    if (units <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Must be at least 0.01');
    }
    return units;
  }

  static double sum(Iterable<double> amounts) =>
      amounts.fold<int>(0, (total, amount) => total + minor(amount)) / 100;
}
