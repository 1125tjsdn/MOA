import 'dart:io';

// Use Flutter's bundled Material API for compatibility with stable SDK releases.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moa/ledger.dart';
import 'package:moa/ledger_store.dart';
import 'package:moa/main.dart';

void main() {
  for (final width in [390.0, 1120.0]) {
    testWidgets('거래 저장과 재실행 후 집계 확인 ($width)', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      final directory = Directory.systemTemp.createTempSync('moa-app-');
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        directory.deleteSync(recursive: true);
      });
      final file = File('${directory.path}/moa.csv');
      Widget app() => MoaApp(openStore: () async => LedgerStore(file));

      await tester.runAsync(() => LedgerStore(file).save([]));
      await tester.runAsync(() async {
        await tester.pumpWidget(app());
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('− 지출'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, '금액'), '12.50');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('1원 이상의 정수를 입력해 주세요.'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, '금액'),
        '1,000,000',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('저장'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('저장 완료'), findsOneWidget);
      expect(
        LedgerStore.decode(
          file.readAsStringSync(),
          calendarDay(DateTime.now()),
        ).single.amount,
        1000000,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.pumpWidget(app());
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('1,000,000'), findsWidgets);
      expect(find.text('−1,000,000'), findsWidgets);
      expect(find.text('1M'), findsNothing);
      final dateLabel = find.text(
        '${dateText(calendarDay(DateTime.now()))} 기준',
      );
      final balance = find.text('−1,000,000원');
      expect(
        tester.getCenter(dateLabel).dy,
        closeTo(tester.getCenter(balance).dy, 1),
      );

      await tester.tap(find.text('표'));
      await tester.pumpAndSettle();
      expect(find.text('−1,000,000원'), findsWidgets);
      await tester.tap(find.text('거래 내역'));
      await tester.pumpAndSettle();
      expect(find.text('생활용품'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
