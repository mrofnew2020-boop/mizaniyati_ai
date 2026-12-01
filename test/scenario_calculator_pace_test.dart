import 'package:flutter_test/flutter_test.dart';
import 'package:mizaniyati_ai/core/utils/scenario_calculator.dart';
import 'package:mizaniyati_ai/models/expense_category.dart';

ExpenseCategory category(int id, String mode, {String type = 'variable'}) {
  return ExpenseCategory(
    id: id,
    name: 'Category $id',
    type: type,
    icon: 'category',
    paceMode: mode,
    createdAt: '2025-01-01T00:00:00.000',
  );
}

PaceResult calculate({
  required List<ExpenseCategory> categories,
  required Map<int, double> actual,
  Map<int, List<double>> history = const {},
}) {
  return ScenarioCalculator.computePace(
    categories: categories,
    categoryTotals: actual,
    periodExpenseTotal: actual.values.fold<double>(0, (a, b) => a + b),
    completedCategoryTotals: history,
    periodStart: DateTime(2025, 1, 1),
    periodEnd: DateTime(2025, 1, 30),
    today: DateTime(2025, 1, 10),
  );
}

void main() {
  test('recurring categories extend actual spending to period end', () {
    final result = calculate(
      categories: [category(1, 'recurring')],
      actual: {1: 100},
    );
    expect(result.rows.single.projected, 300);
    expect(result.dailyRate, 10);
  });

  test('one-time categories are not extended', () {
    final result = calculate(
      categories: [category(1, 'one_time')],
      actual: {1: 100},
    );
    expect(result.rows.single.projected, 100);
    expect(result.dailyRate, 0);
  });

  test('irregular average includes zero-spending completed periods', () {
    final result = calculate(
      categories: [category(1, 'irregular')],
      actual: {1: 100},
      history: {1: [0, 900, 0]},
    );
    expect(result.rows.single.projected, 300);
    expect(result.rows.single.insufficientHistory, isFalse);
  });

  test('irregular category falls back to actual with insufficient history', () {
    final result = calculate(
      categories: [category(1, 'irregular')],
      actual: {1: 100},
      history: {1: [0, 900]},
    );
    expect(result.rows.single.projected, 100);
    expect(result.rows.single.insufficientHistory, isTrue);
  });

  test('irregular category with no current spending remains visible from history', () {
    final result = calculate(
      categories: [category(1, 'irregular')],
      actual: {1: 0},
      history: {1: [100, 0, 200]},
    );
    expect(result.rows.single.projected, 100);
    expect(result.rows.single.actual, 0);
  });

  test('one-time and irregular expenses do not inflate recurring daily rate', () {
    final result = calculate(
      categories: [
        category(1, 'recurring'),
        category(2, 'one_time'),
        category(3, 'irregular'),
      ],
      actual: {1: 100, 2: 200, 3: 300},
      history: {3: [300, 300, 300]},
    );
    expect(result.dailyRate, 10);
  });

  test('fixed categories keep cap-based calculation regardless of pace mode', () {
    final result = calculate(
      categories: [category(1, 'one_time', type: 'fixed')],
      actual: {1: 50},
    );
    expect(result.rows.single.projected, 50);
    expect(result.rows.single.paceMode, 'fixed');
  });
}
