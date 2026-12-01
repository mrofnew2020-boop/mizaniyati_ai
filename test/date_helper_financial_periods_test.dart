import 'package:flutter_test/flutter_test.dart';
import 'package:mizaniyati_ai/core/utils/date_helper.dart';

void main() {
  group('DateHelper financial periods', () {
    test('pay day 31 clamps to February end and next period starts on March 31', () {
      final ref = DateTime(2025, 2, 15);
      final (start, end) = DateHelper.currentPeriod(31, ref: ref);
      expect(start, DateTime(2025, 1, 31));
      expect(end, DateTime(2025, 2, 27));

      final next = DateHelper.currentPeriod(31, ref: DateTime(2025, 3, 31));
      expect(next.$1, DateTime(2025, 3, 31));
      expect(next.$2, DateTime(2025, 4, 29));
    });

    test('pay day 30 handles February and leap year', () {
      final regular = DateHelper.currentPeriod(30, ref: DateTime(2025, 2, 20));
      expect(regular.$1, DateTime(2025, 1, 30));
      expect(regular.$2, DateTime(2025, 2, 27));

      final leap = DateHelper.currentPeriod(30, ref: DateTime(2024, 2, 20));
      expect(leap.$1, DateTime(2024, 1, 30));
      expect(leap.$2, DateTime(2024, 2, 28));
    });

    test('period offsets are adjacent and do not overlap for pay day 31', () {
      final current = DateHelper.currentPeriod(31, ref: DateTime(2025, 4, 10));
      final previous = DateHelper.periodOffset(31, -1, ref: DateTime(2025, 4, 10));
      expect(previous.$2.add(const Duration(days: 1)), current.$1);
      expect(previous.$1, DateTime(2025, 2, 28));
      expect(previous.$2, DateTime(2025, 3, 30));
    });

    test('pay day 29 handles non-leap February', () {
      final period = DateHelper.currentPeriod(29, ref: DateTime(2025, 2, 10));
      expect(period.$1, DateTime(2025, 1, 29));
      expect(period.$2, DateTime(2025, 2, 27));
    });
  });
}
