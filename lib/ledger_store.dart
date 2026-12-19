import 'dart:io';

import 'package:csv/csv.dart';

import 'ledger.dart';

class LedgerStore {
  LedgerStore(this.file);

  final File file;

  static const header = [
    'version',
    'id',
    'date',
    'type',
    'amount_krw',
    'category_id',
    'memo',
  ];

  Future<List<LedgerEntry>> load(DateTime today) async {
    if (!await file.exists()) {
      await save(const []);
      return [];
    }
    return decode(await file.readAsString(), today);
  }

  Future<void> save(List<LedgerEntry> entries) async {
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.moa-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}moa.csv');
      await pending.writeAsString(encode(entries), flush: true);
      await pending.rename(file.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // A cleanup failure does not undo a completed replacement.
      }
    }
  }

  static String encode(List<LedgerEntry> entries) =>
      const ListToCsvConverter().convert([
        header,
        for (final entry in entries)
          [
            '1',
            entry.id,
            dateText(entry.date),
            entry.kind.name,
            entry.amount,
            entry.category.id,
            entry.memo,
          ],
      ]);

  static List<LedgerEntry> decode(String source, DateTime today) {
    if (source.startsWith('\uFEFF')) source = source.substring(1);
    // Detect the record separator from the header to preserve embedded memo newlines.
    final lineEnd = source.indexOf('\n');
    final separator = lineEnd > 0 && source[lineEnd - 1] == '\r'
        ? '\r\n'
        : '\n';
    final rows = CsvToListConverter(
      eol: separator,
      shouldParseNumbers: false,
      allowInvalid: false,
    ).convert(source);
    if (rows.isEmpty ||
        rows.first.length != header.length ||
        List.generate(
          header.length,
          (i) => rows.first[i] == header[i],
        ).contains(false)) {
      throw const FormatException('MOA CSV 헤더가 올바르지 않아요.');
    }

    final entries = <LedgerEntry>[];
    final ids = <String>{};
    final idPattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i].cast<String>();
      Never invalid(String reason) =>
          throw FormatException('CSV 레코드 ${i + 1} · $reason');
      if (row.length != header.length || row[0] != '1') {
        invalid('열이나 형식 버전을 확인해 주세요.');
      }
      if (!idPattern.hasMatch(row[1]) || !ids.add(row[1].toLowerCase())) {
        invalid('거래 ID가 올바르지 않거나 중복됐어요.');
      }
      final parsed = DateTime.tryParse('${row[2]}T00:00:00Z');
      if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(row[2]) ||
          parsed == null ||
          dateText(parsed) != row[2] ||
          parsed.isAfter(today)) {
        invalid('거래 날짜가 올바르지 않아요.');
      }
      final amount = parseAmount(row[4]);
      if (!RegExp(r'^[0-9]+$').hasMatch(row[4]) || amount == null) {
        invalid('거래 금액이 올바르지 않아요.');
      }
      final index = Category.values.indexWhere(
        (category) => category.id == row[5],
      );
      if (index < 0 || Category.values[index].kind.name != row[3]) {
        invalid('거래 유형과 카테고리를 확인해 주세요.');
      }
      entries.add(
        LedgerEntry(
          id: row[1],
          date: parsed,
          category: Category.values[index],
          amount: amount,
          memo: row[6],
        ),
      );
    }
    return entries;
  }
}
