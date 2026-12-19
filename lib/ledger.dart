enum TransactionKind {
  income('수입'),
  expense('지출');

  const TransactionKind(this.label);
  final String label;
}

enum Category {
  salary('급여', TransactionKind.income),
  bonus('상여·성과급', TransactionKind.income),
  sideIncome('부수입', TransactionKind.income, 'side_income'),
  financialIncome('금융수입', TransactionKind.income, 'financial_income'),
  otherIncome('기타 수입', TransactionKind.income, 'other_income'),
  groceries('장보기'),
  diningDelivery('외식·배달', TransactionKind.expense, 'dining_delivery'),
  household('생활용품'),
  housingUtilities('주거·공과금', TransactionKind.expense, 'housing_utilities'),
  transportVehicle('교통·차량', TransactionKind.expense, 'transport_vehicle'),
  telecom('통신'),
  clothingBeauty('의류·미용', TransactionKind.expense, 'clothing_beauty'),
  healthcare('의료·건강'),
  insurance('보험'),
  education('교육'),
  leisureCulture('여가·문화', TransactionKind.expense, 'leisure_culture'),
  giftsEvents('선물·경조사', TransactionKind.expense, 'gifts_events'),
  otherExpense('기타 지출', TransactionKind.expense, 'other_expense');

  const Category(this.label, [this.kind = TransactionKind.expense, this._id]);
  final String? _id;
  String get id => _id ?? name;
  final String label;
  final TransactionKind kind;
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.date,
    required this.category,
    required this.amount,
    this.memo = '',
  });

  final String id;
  final DateTime date;
  final Category category;
  final int amount;
  final String memo;

  TransactionKind get kind => category.kind;
  int get signedAmount => kind == TransactionKind.income ? amount : -amount;
}

DateTime calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

String dateText(DateTime date) => date.toIso8601String().substring(0, 10);

String formatAmount(int amount, {bool signed = false}) {
  final digits = amount.abs().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final sign = amount < 0
      ? '−'
      : signed && amount > 0
      ? '+'
      : '';
  return '$sign$digits';
}

String money(int amount, {bool signed = false}) =>
    '${formatAmount(amount, signed: signed)}원';

int? parseAmount(String input) {
  final value = input.trim();
  if (!RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)$').hasMatch(value)) {
    return null;
  }
  final amount = int.tryParse(value.replaceAll(',', ''));
  return amount != null && amount > 0 ? amount : null;
}

enum PeriodUnit {
  day('일별'),
  week('주별'),
  month('월별'),
  year('연도별');

  const PeriodUnit(this.label);
  final String label;

  DateTime start(DateTime date) => switch (this) {
    day => date,
    week => date.subtract(Duration(days: date.weekday - 1)),
    month => DateTime.utc(date.year, date.month),
    year => DateTime.utc(date.year),
  };

  DateTime end(DateTime start) => switch (this) {
    day => start,
    week => start.add(const Duration(days: 6)),
    month => DateTime.utc(start.year, start.month + 1, 0),
    year => DateTime.utc(start.year, 12, 31),
  };
}

enum Metric {
  all('전체'),
  income('수입'),
  expense('지출'),
  net('수지');

  const Metric(this.label);
  final String label;
}

class LedgerBucket {
  LedgerBucket(this.start, this.end);

  final DateTime start;
  final DateTime end;
  final entries = <LedgerEntry>[];
  int? income;
  int? expense;
  int cumulative = 0;

  int get net => (income ?? 0) - (expense ?? 0);

  List<LedgerEntry> forItem(Object item) => switch (item) {
    Category category =>
      entries.where((entry) => entry.category == category).toList(),
    Metric.income =>
      entries.where((entry) => entry.kind == TransactionKind.income).toList(),
    Metric.expense =>
      entries.where((entry) => entry.kind == TransactionKind.expense).toList(),
    _ => List.of(entries),
  };

  int? value(Object item) => switch (item) {
    Metric.income => income,
    Metric.expense => expense,
    Metric.net => net,
    Category category => _categoryTotal(category),
    _ => null,
  };

  int? _categoryTotal(Category category) {
    final matching = forItem(category);
    return matching.isEmpty
        ? null
        : matching.fold<int>(0, (sum, entry) => sum + entry.amount);
  }
}

class LedgerReport {
  const LedgerReport(this.buckets, this.balance);

  final List<LedgerBucket> buckets;
  final int? balance;

  factory LedgerReport.build(
    List<LedgerEntry> entries,
    DateTime start,
    DateTime end,
    PeriodUnit unit,
  ) {
    var total = 0;
    var hasHistory = false;
    final groups = <DateTime, LedgerBucket>{};
    final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));
    for (final entry in sorted) {
      if (entry.date.isAfter(end)) break;
      hasHistory = true;
      total += entry.signedAmount;
      if (entry.date.isBefore(start)) continue;
      final key = unit.start(entry.date);
      final last = unit.end(key);
      final bucket = groups.putIfAbsent(
        key,
        () => LedgerBucket(
          key.isBefore(start) ? start : key,
          last.isAfter(end) ? end : last,
        ),
      );
      bucket.entries.add(entry);
      if (entry.kind == TransactionKind.income) {
        bucket.income = (bucket.income ?? 0) + entry.amount;
      } else {
        bucket.expense = (bucket.expense ?? 0) + entry.amount;
      }
      bucket.cumulative = total;
    }
    return LedgerReport(groups.values.toList(), hasHistory ? total : null);
  }
}
