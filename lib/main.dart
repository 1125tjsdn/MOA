import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
// Use Flutter's bundled Material API for compatibility with stable SDK releases.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'ledger.dart';
import 'ledger_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MoaApp(
      openStore: () async {
        final directory = await getApplicationSupportDirectory();
        return LedgerStore(
          File('${directory.path}${Platform.pathSeparator}moa.csv'),
        );
      },
    ),
  );
}

class MoaApp extends StatelessWidget {
  const MoaApp({super.key, required this.openStore});

  final Future<LedgerStore> Function() openStore;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MOA',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff365e96)),
      scaffoldBackgroundColor: const Color(0xffeaf1fa),
      cardTheme: const CardThemeData(color: Color(0xfff5f8fd), elevation: 0),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
      ),
    ),
    home: LedgerHome(openStore: openStore),
  );
}

class LedgerHome extends StatefulWidget {
  const LedgerHome({super.key, required this.openStore});

  final Future<LedgerStore> Function() openStore;

  @override
  State<LedgerHome> createState() => _LedgerHomeState();
}

class _LedgerHomeState extends State<LedgerHome> {
  LedgerStore? _store;
  List<LedgerEntry> _entries = [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  PeriodUnit _unit = PeriodUnit.day;
  Object _item = Metric.all;
  bool _table = false;
  int _days = 0;
  DateTimeRange? _custom;
  LedgerEntry? _savedEntry;

  DateTime get _today => calendarDay(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final store = await widget.openStore();
      final entries = await store.load(_today);
      if (!mounted) return;
      setState(() {
        _store = store;
        _entries = entries;
        _loading = false;
        _loadError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error is FormatException
            ? error.message
            : '저장된 기록을 불러오지 못했어요.';
      });
    }
  }

  Future<bool> _write(List<LedgerEntry> next, {LedgerEntry? saved}) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await _store!.save(next);
      if (!mounted) return false;
      setState(() {
        _entries = next;
        _savedEntry = saved;
      });
      return true;
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('거래를 저장하지 못했어요. 기존 기록은 유지했어요.')),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(TransactionKind kind, [LedgerEntry? existing]) async {
    if (_saving) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EntryDialog(
        kind: kind,
        entry: existing,
        today: _today,
        save: (entry) => _write([
          ..._entries.map(
            (current) => current.id == entry.id ? entry : current,
          ),
          if (existing == null) entry,
        ], saved: entry),
      ),
    );
  }

  Future<void> _details(
    List<LedgerEntry> entries, {
    String title = '거래 내역',
  }) async {
    final today = _today;
    var month = 0;
    Object filter = Metric.all;
    final history = title == '거래 내역';
    final months =
        entries
            .map((entry) => entry.date.year * 100 + entry.date.month)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final sorted = entries.reversed.toList()
      ..sort((a, b) {
        final dateOrder = b.date.compareTo(a.date);
        if (dateOrder != 0) return dateOrder;
        return _entries.indexOf(b).compareTo(_entries.indexOf(a));
      });
    final selected = await showDialog<LedgerEntry>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final visible = sorted.where((entry) {
            return (month == 0 ||
                    month == entry.date.year * 100 + entry.date.month) &&
                switch (filter) {
                  Metric.income => entry.kind == TransactionKind.income,
                  Metric.expense => entry.kind == TransactionKind.expense,
                  Category category => entry.category == category,
                  _ => true,
                };
          });
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (history && entries.isNotEmpty)
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          DropdownButton<int>(
                            value: month,
                            onChanged: (value) => update(() => month = value!),
                            items: [
                              const DropdownMenuItem(
                                value: 0,
                                child: Text('전체 기간'),
                              ),
                              for (final value in months)
                                DropdownMenuItem(
                                  value: value,
                                  child: Text(
                                    '${value ~/ 100}년 ${value % 100}월',
                                  ),
                                ),
                            ],
                          ),
                          DropdownButton<Object>(
                            value: filter,
                            onChanged: (value) => update(() => filter = value!),
                            items: [
                              for (final item in [
                                Metric.all,
                                Metric.income,
                                Metric.expense,
                                ...Category.values,
                              ])
                                DropdownMenuItem(
                                  value: item,
                                  child: Text(itemLabel(item)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    for (final entry in visible)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.category.label),
                        subtitle: Text(
                          [
                            entry.date == today ? '오늘' : dateText(entry.date),
                            if (entry.memo.isNotEmpty) entry.memo,
                          ].join(' · '),
                        ),
                        trailing: Text(
                          money(entry.signedAmount, signed: true),
                          style: TextStyle(
                            color: balanceColor(entry.signedAmount),
                          ),
                        ),
                        onTap: () => Navigator.pop(context, entry),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('닫기'),
              ),
            ],
          );
        },
      ),
    );
    if (selected != null && mounted) await _entryActions(selected);
  }

  Future<void> _entryActions(LedgerEntry entry) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(entry.category.label),
        content: Text(
          '${dateText(entry.date)}  ${money(entry.signedAmount, signed: true)}'
          '${entry.memo.isEmpty ? '' : '\n${entry.memo}'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('삭제'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'edit'),
            child: const Text('수정'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'edit') {
      await _edit(entry.kind, entry);
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('이 거래를 삭제할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) {
        await _write(
          _entries.where((current) => current.id != entry.id).toList(),
        );
      }
    }
  }

  Future<void> _pickRange() async {
    final today = _today;
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: _custom == null
          ? null
          : DateTimeRange(
              start: DateTime(
                _custom!.start.year,
                _custom!.start.month,
                _custom!.start.day,
              ),
              end: DateTime(
                _custom!.end.year,
                _custom!.end.month,
                _custom!.end.day,
              ),
            ),
    );
    if (result != null && mounted) {
      setState(() {
        _days = -1;
        _custom = DateTimeRange(
          start: calendarDay(result.start),
          end: calendarDay(result.end),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('MOA')),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_loadError!),
                    TextButton(
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      child: const Text('다시 시도'),
                    ),
                  ],
                ),
        ),
      );
    }
    final today = _today;
    final first = _entries.fold(
      today,
      (date, entry) => entry.date.isBefore(date) ? entry.date : date,
    );
    final start = _days == -1
        ? _custom!.start
        : _days == 0
        ? first
        : today.subtract(Duration(days: _days - 1));
    final end = _days == -1 ? _custom!.end : today;
    final report = LedgerReport.build(_entries, start, end, _unit);
    final items = _item == Metric.all
        ? <Object>[Metric.income, Metric.expense, Metric.net]
        : [_item];
    final inRange = report.buckets
        .where((bucket) => items.any((item) => bucket.value(item) != null))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'MOA',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xff294e83),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xffa7bad4)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _edit(TransactionKind.income),
                    child: const Text('+ 수입'),
                  ),
                  const Text('│', style: TextStyle(color: Color(0xffa7bad4))),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _edit(TransactionKind.expense),
                    child: const Text('− 지출'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_savedEntry case final entry?)
                    Card(
                      child: ListTile(
                        title: const Text('저장 완료'),
                        subtitle: Text(
                          '${entry.category.label} · ${money(entry.signedAmount, signed: true)}',
                        ),
                        trailing: TextButton(
                          onPressed: () => _entryActions(entry),
                          child: const Text('방금 기록 보기'),
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '거래 추이',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('그래프')),
                          ButtonSegment(value: true, label: Text('표')),
                        ],
                        selected: {_table},
                        showSelectedIcon: false,
                        onSelectionChanged: (value) =>
                            setState(() => _table = value.single),
                      ),
                      TextButton(
                        onPressed: () => _details(_entries),
                        child: const Text('거래 내역'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<int>(
                        value: _days,
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('전체 기간'),
                          ),
                          for (final days in [7, 30, 90, 365])
                            DropdownMenuItem(
                              value: days,
                              child: Text('최근 $days일'),
                            ),
                          const DropdownMenuItem(
                            value: -1,
                            child: Text('직접 선택'),
                          ),
                        ],
                        onChanged: (value) async {
                          if (value == -1) {
                            await _pickRange();
                          } else {
                            setState(() => _days = value!);
                          }
                        },
                      ),
                      DropdownButton<Object>(
                        value: _item,
                        items: [
                          for (final item in [
                            ...Metric.values,
                            ...Category.values,
                          ])
                            DropdownMenuItem(
                              value: item,
                              child: Text(itemLabel(item)),
                            ),
                        ],
                        onChanged: (value) => setState(() => _item = value!),
                      ),
                    ],
                  ),
                  SegmentedButton<PeriodUnit>(
                    segments: [
                      for (final unit in PeriodUnit.values)
                        ButtonSegment(value: unit, label: Text(unit.label)),
                    ],
                    selected: {_unit},
                    showSelectedIcon: false,
                    onSelectionChanged: (value) =>
                        setState(() => _unit = value.single),
                  ),
                  const SizedBox(height: 8),
                  Text('${dateText(start)} ~ ${dateText(end)}'),
                  const SizedBox(height: 8),
                  _ReportCard(
                    title: _item is Category
                        ? '${itemLabel(_item)} 추이'
                        : '수입·지출 추이',
                    buckets: inRange,
                    items: items,
                    start: start,
                    end: end,
                    table: _table,
                    onSelect: (bucket, item) => _details(
                      bucket.forItem(item),
                      title: periodLabel(bucket),
                    ),
                  ),
                  _ReportCard(
                    title: '누적 수지',
                    buckets: report.buckets,
                    items: const [_cumulative],
                    start: start,
                    end: end,
                    table: _table,
                    balance: report.balance,
                    first: _entries.isEmpty ? null : first,
                    onSelect: (bucket, _) =>
                        _details(bucket.entries, title: periodLabel(bucket)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _cumulative = '누적 수지';
const _blue = Color(0xff336eb1);
const _teal = Color(0xff267381);
const _violet = Color(0xff625c99);

String itemLabel(Object item) => switch (item) {
  Category category => category.label,
  Metric metric => metric.label,
  _ => _cumulative,
};

String periodLabel(LedgerBucket bucket) => bucket.start == bucket.end
    ? dateText(bucket.start)
    : '${dateText(bucket.start)} ~ ${dateText(bucket.end)}';

Color balanceColor(int value) => value > 0
    ? const Color(0xff15803d)
    : value < 0
    ? const Color(0xffb91c1c)
    : Colors.black;

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.title,
    required this.buckets,
    required this.items,
    required this.start,
    required this.end,
    required this.table,
    required this.onSelect,
    this.balance,
    this.first,
  });

  final String title;
  final List<LedgerBucket> buckets;
  final List<Object> items;
  final DateTime start;
  final DateTime end;
  final bool table;
  final int? balance;
  final DateTime? first;
  final void Function(LedgerBucket, Object) onSelect;

  int? _value(LedgerBucket bucket, Object item) =>
      item == _cumulative ? bucket.cumulative : bucket.value(item);

  Color _color(Object item) => switch (item) {
    Metric.expense || Category(kind: TransactionKind.expense) => _teal,
    Metric.net => _violet,
    _ => _blue,
  };

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          if (first != null) Text('계산 시작일 ${dateText(first!)}'),
          const SizedBox(height: 8),
          if (table)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                horizontalMargin: 6,
                columnSpacing: 18,
                columns: [
                  const DataColumn(label: Text('기간')),
                  for (final item in items)
                    DataColumn(label: Text(itemLabel(item)), numeric: true),
                ],
                rows: [
                  for (final bucket in buckets)
                    DataRow(
                      cells: [
                        DataCell(
                          Text(periodLabel(bucket)),
                          onTap: () => onSelect(
                            bucket,
                            items.length == 1 ? items.first : Metric.all,
                          ),
                        ),
                        for (final item in items)
                          DataCell(_tableValue(_value(bucket, item), item)),
                      ],
                    ),
                ],
              ),
            )
          else ...[
            Wrap(
              spacing: 12,
              children: [
                for (final item in items)
                  Text(itemLabel(item), style: TextStyle(color: _color(item))),
              ],
            ),
            SizedBox(
              height: 165,
              child: buckets.isEmpty ? null : _chart(context),
            ),
          ],
          if (balance case final value?) ...[
            const Divider(),
            Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('${dateText(end)} 기준', maxLines: 1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      money(value, signed: true),
                      maxLines: 1,
                      style: TextStyle(
                        color: balanceColor(value),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _tableValue(int? value, Object item) {
    if (value == null) return const SizedBox.shrink();
    final signed = item == Metric.net || item == _cumulative;
    return Text(
      money(value, signed: signed),
      style: signed ? TextStyle(color: balanceColor(value)) : null,
    );
  }

  Widget _chart(BuildContext context) {
    final points = [
      for (final item in items)
        buckets.where((bucket) => _value(bucket, item) != null).toList(),
    ];
    final maxX = end.difference(start).inDays.toDouble();
    var minimum = 0;
    var maximum = 0;
    for (final item in items) {
      for (final bucket in buckets) {
        final value = _value(bucket, item);
        if (value == null) continue;
        if (value < minimum) minimum = value;
        if (value > maximum) maximum = value;
      }
    }
    final unit = minimum <= -1000000 || maximum >= 1000000 ? 1000 : 1;
    final firstTick = (minimum / unit).floor();
    final lastTick = minimum == maximum ? 1 : (maximum / unit).ceil();
    const axisStyle = TextStyle(fontSize: 11);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var axisWidth = 44.0;
    for (final value in [firstTick, lastTick]) {
      painter.text = TextSpan(text: formatAmount(value), style: axisStyle);
      painter.layout();
      final requiredWidth = painter.width + 12;
      if (requiredWidth > axisWidth) axisWidth = requiredWidth;
    }
    painter.dispose();
    final chart = LineChart(
      LineChartData(
        minX: maxX == 0 ? -1 : 0,
        maxX: maxX == 0 ? 1 : maxX,
        minY: (firstTick * unit).toDouble(),
        maxY: (lastTick * unit).toDouble(),
        lineBarsData: [
          for (var index = 0; index < items.length; index++)
            LineChartBarData(
              spots: [
                for (final bucket in points[index])
                  FlSpot(
                    bucket.start.difference(start).inDays.toDouble(),
                    _value(bucket, items[index])!.toDouble(),
                  ),
              ],
              color: _color(items[index]),
              barWidth: 2,
              dashArray: items[index] == Metric.expense
                  ? [6, 4]
                  : items[index] == Metric.net
                  ? [2, 3]
                  : null,
              dotData: const FlDotData(show: true),
            ),
        ],
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: maxX == 0 ? 1 : (maxX / 3).ceilToDouble(),
              maxIncluded: false,
              getTitlesWidget: (value, meta) {
                if (value < 0 || value > maxX) return const SizedBox.shrink();
                final date = start.add(Duration(days: value.round()));
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    '${date.month}.${date.day}',
                    style: const TextStyle(fontSize: 11),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: axisWidth,
              interval: (((lastTick - firstTick) / 4).ceil() * unit).toDouble(),
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  formatAmount((value / unit).round()),
                  style: axisStyle,
                ),
              ),
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchSpotThreshold: 22,
          touchCallback: (event, response) {
            final spot = response?.lineBarSpots?.firstOrNull;
            if (event is FlTapUpEvent && spot != null) {
              onSelect(
                points[spot.barIndex][spot.spotIndex],
                items.length == 1 ? items.first : Metric.all,
              );
            }
          },
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (spots) => [
              for (final spot in spots)
                LineTooltipItem(
                  '${periodLabel(points[spot.barIndex][spot.spotIndex])}\n'
                  '${itemLabel(items[spot.barIndex])} ${money(spot.y.toInt())}',
                  const TextStyle(color: Colors.white),
                ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(unit == 1000 ? '단위: 천 원' : '단위: 원', style: axisStyle),
        const SizedBox(height: 4),
        Expanded(child: chart),
      ],
    );
  }
}

class _EntryDialog extends StatefulWidget {
  const _EntryDialog({
    required this.kind,
    required this.entry,
    required this.today,
    required this.save,
  });

  final TransactionKind kind;
  final LedgerEntry? entry;
  final DateTime today;
  final Future<bool> Function(LedgerEntry entry) save;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _memo;
  late Category _category;
  late DateTime _date;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _amount = TextEditingController(text: entry?.amount.toString());
    _memo = TextEditingController(text: entry?.memo);
    _category =
        entry?.category ??
        (widget.kind == TransactionKind.income
            ? Category.salary
            : Category.household);
    _date = entry?.date ?? widget.today;
  }

  @override
  void dispose() {
    _amount.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await widget.save(
      LedgerEntry(
        id: widget.entry?.id ?? const Uuid().v4(),
        date: _date,
        category: _category,
        amount: parseAmount(_amount.text)!,
        memo: _memo.text,
      ),
    );
    if (!mounted) return;
    if (saved) {
      setState(() => _saving = false);
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = '저장하지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text('${widget.kind.label} ${widget.entry == null ? '입력' : '수정'}'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _amount,
                  autofocus: true,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '금액',
                    suffixText: '원',
                  ),
                  validator: (value) => parseAmount(value ?? '') == null
                      ? '1원 이상의 정수를 입력해 주세요.'
                      : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Category>(
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: '카테고리'),
                  items: [
                    for (final category in Category.values.where(
                      (value) => value.kind == widget.kind,
                    ))
                      DropdownMenuItem(
                        value: category,
                        child: Text(category.label),
                      ),
                  ],
                  onChanged: _saving ? null : (value) => _category = value!,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () async {
                          final value = await showDatePicker(
                            context: context,
                            firstDate: DateTime(1),
                            lastDate: DateTime(
                              widget.today.year,
                              widget.today.month,
                              widget.today.day,
                            ),
                            initialDate: DateTime(
                              _date.year,
                              _date.month,
                              _date.day,
                            ),
                          );
                          if (value != null && mounted) {
                            setState(() => _date = calendarDay(value));
                          }
                        },
                  child: Text('날짜  ${dateText(_date)}'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _memo,
                  enabled: !_saving,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '메모 (선택)'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('저장'),
        ),
      ],
    ),
  );
}
