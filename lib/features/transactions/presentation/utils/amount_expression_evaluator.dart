import '../../../../core/utils/money.dart';

class AmountExpressionEvaluator {
  const AmountExpressionEvaluator();

  static const operators = {'+', '-', '×', '÷'};

  double evaluate(String expression) {
    final result = _calculate(expression);
    final value = result.numerator / result.denominator;
    if (!value.isFinite) throw const FormatException('The result is too large');
    return value;
  }

  /// Round once, after all operators, so 1 ÷ 3 × 3 is exactly 1.
  double evaluateMoney(String expression) {
    final result = _calculate(expression);
    final scaled = result.numerator.abs() * BigInt.from(100);
    final units = (scaled + (result.denominator >> 1)) ~/ result.denominator;
    if (units > BigInt.from(Money.maxMinor)) {
      throw const FormatException('The result is too large');
    }
    return units.toInt() * result.numerator.sign.toInt() / 100;
  }

  _Fraction _calculate(String expression) {
    if (expression.isEmpty) throw const FormatException('Enter an amount');
    var total = _Fraction(BigInt.zero, BigInt.one);
    var term = total;
    var operator = '+';
    var start = 0;
    for (var i = 0; i <= expression.length; i++) {
      if (i < expression.length && !operators.contains(expression[i])) continue;
      final token = expression.substring(start, i);
      if (token.isEmpty || token == '.') {
        throw const FormatException('Complete the calculation');
      }
      final operand = _Fraction.parse(token);
      // Accumulate a product before adding it to the running total.
      switch (operator) {
        case '+':
        case '-':
          total = total + term;
          term = operator == '+' ? operand : -operand;
        case '×':
          term = term * operand;
        case '÷':
          if (operand.numerator == BigInt.zero) {
            throw const FormatException('Cannot divide by zero');
          }
          term = term * _Fraction(operand.denominator, operand.numerator);
      }
      if (i < expression.length) operator = expression[i];
      start = i + 1;
    }
    return total + term;
  }
}

/// A keypad expression is bounded to 48 characters, so exact intermediate
/// fractions stay small even when an operand has a repeating decimal result.
class _Fraction {
  const _Fraction(this.numerator, this.denominator);
  final BigInt numerator;
  final BigInt denominator;

  factory _Fraction.parse(String token) {
    if (!RegExp(r'^[0-9]*\.?[0-9]*$').hasMatch(token)) {
      throw const FormatException('Enter a valid amount');
    }
    final parts = token.split('.');
    return _Fraction(
      BigInt.parse(parts.join(), radix: 10),
      BigInt.from(10).pow(parts.length == 1 ? 0 : parts.last.length),
    );
  }

  _Fraction operator -() => _Fraction(-numerator, denominator);
  _Fraction operator +(_Fraction other) => _Fraction(
    numerator * other.denominator + other.numerator * denominator,
    denominator * other.denominator,
  );
  _Fraction operator *(_Fraction other) =>
      _Fraction(numerator * other.numerator, denominator * other.denominator);
}
