import 'package:flutter_test/flutter_test.dart';
import 'package:ljmr/src/core/format.dart';

void main() {
  test('dates are shown without time-zone shifts', () {
    expect(formatDate('2027-05-30'), '30 May 2027');
    expect(formatDate(null), '-');
    expect(isoDate(DateTime(2026, 1, 5)), '2026-01-05');
  });

  test('validity labels', () {
    expect(validityOf(null).label, 'Not on file');
    expect(validityOf(isoDate(DateTime.now().subtract(const Duration(days: 3)))).label, 'Expired');
    expect(validityOf(isoDate(DateTime.now().add(const Duration(days: 200)))).label, 'Valid');
    expect(validityOf(isoDate(DateTime.now().add(const Duration(days: 10)))).label, 'Due in 10 days');
  });

  test('money', () {
    expect(formatMoney('50.00'), '₹50');
    expect(formatMoney(12.5), '₹12.50');
    expect(formatMoney('1881746.0'), '₹18,81,746');
    expect(formatMoney(100000), '₹1,00,000');
    expect(formatMoney(999), '₹999');
  });
}
