import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moa/ledger.dart';
import 'package:moa/ledger_store.dart';

void main() {
  final today = DateTime.utc(2026, 12, 19);
  final date = DateTime.utc(2026, 12, 18);
  final expense = LedgerEntry(
    id: '9b8dce7e-65e8-4a18-9f99-3a1e8cf38af1',
    date: date,
    category: Category.household,
    amount: 12000,
    memo: '세제, "휴지"\n두 줄',
  );

  test('CSV 생성 후 저장하고 다시 열면 거래와 메모를 복원한다', () async {
    final directory = await Directory.systemTemp.createTemp('moa-store-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/moa.csv');
    expect(await LedgerStore(file).load(today), isEmpty);
    expect(await file.readAsString(), LedgerStore.header.join(','));
    await LedgerStore(file).save([expense]);
    final loaded = (await LedgerStore(file).load(today)).single;
    expect(loaded.id, expense.id);
    expect(loaded.date, expense.date);
    expect(loaded.category, expense.category);
    expect(loaded.amount, expense.amount);
    expect(loaded.memo, expense.memo);
    await LedgerStore(file).save([]);
    expect(await LedgerStore(file).load(today), isEmpty);
  });

  test('CSV에서 LF, BOM, 잘못된 값과 중복 ID를 처리한다', () {
    final encoded = LedgerStore.encode([expense]);
    expect(
      LedgerStore.decode(
        '\uFEFF${encoded.replaceAll('\r\n', '\n')}',
        today,
      ).single.memo,
      expense.memo,
    );
    expect(
      () => LedgerStore.decode(LedgerStore.encode([expense, expense]), today),
      throwsFormatException,
    );
    expect(
      () => LedgerStore.decode(encoded.replaceFirst('12000', '12,000'), today),
      throwsFormatException,
    );
    expect(
      () => LedgerStore.decode(encoded, date.subtract(const Duration(days: 1))),
      throwsFormatException,
    );
    for (final invalid in ['12.50', '-12000', '1,20', '1e4']) {
      expect(parseAmount(invalid), isNull, reason: invalid);
    }
    expect(parseAmount('12,000'), 12000);
  });

  test('조회 범위의 합계와 이전 거래를 포함한 누적 수지를 계산한다', () {
    final before = LedgerEntry(
      id: 'b222a035-e1d3-49f9-87cf-e7838c8db789',
      date: DateTime.utc(2026, 12, 1),
      category: Category.salary,
      amount: 50000,
    );
    final entries = [expense, before];
    final report = LedgerReport.build(
      entries,
      DateTime.utc(2026, 12, 10),
      today,
      PeriodUnit.month,
    );
    final row = report.buckets.single;
    expect(row.start, DateTime.utc(2026, 12, 10));
    expect(row.end, today);
    expect(row.income, isNull);
    expect(row.value(Category.groceries), isNull);
    expect(row.value(Category.household), 12000);
    expect(row.net, -12000);
    expect(row.cumulative, 38000);
    expect(report.balance, 38000);
    final empty = LedgerReport.build(entries, today, today, PeriodUnit.day);
    expect(empty.buckets, isEmpty);
    expect(empty.balance, 38000);
  });
}
