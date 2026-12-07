import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';

class FixtureService extends AriBoardService {
  final BoardJson data = jsonDecode(
    File('test/fixtures/work_tab/one_site.json').readAsStringSync(),
  );
  final requests = <String>[];

  @override
  Future<BoardJson> request(
    String method,
    String path, [
    BoardJson? body,
  ]) async {
    requests.add('$method $path');
    return data[Uri.parse(path).path] ?? {};
  }
}

Future<void> pumpOwner(
  WidgetTester tester,
  FixtureService service, {
  int initialTab = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
      home: Scaffold(
        body: WorkTab(
          service: service,
          date: DateTime(2026, 12, 7),
          initialTab: initialTab,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));
  setUp(
    () => SharedPreferences.setMockInitialValues({'work_tab_intro_v1': true}),
  );

  testWidgets('근무표: 네 칸과 월 달력, 날짜 시트', (tester) async {
    final service = FixtureService();
    await pumpOwner(tester, service);
    for (final tab in ['근무표', '출퇴근', '급여', '직원']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-day-2026-12-07')), findsOneWidget);
    expect(
      service.requests.where((s) => s.contains('/board/week?')).length,
      greaterThanOrEqualTo(6),
    );
    await tester.tap(find.byKey(const ValueKey('work-day-2026-12-07')));
    await tester.pumpAndSettle();
    expect(find.text('12월 7일 근무'), findsOneWidget);
    expect(find.textContaining('기본급 참고'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('출퇴근: 네 상태와 기록 없음 안내', (tester) async {
    await pumpOwner(tester, FixtureService(), initialTab: 2);
    expect(find.text('출근 전 1'), findsOneWidget);
    expect(find.text('일하는 중 1'), findsOneWidget);
    expect(find.text('퇴근 0'), findsOneWidget);
    expect(find.text('기록 없음 1'), findsOneWidget);
    expect(find.text('기록 없음'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('급여: 확인된 시급 기본급만 표시', (tester) async {
    await pumpOwner(tester, FixtureService(), initialTab: 4);
    expect(find.text('기본급 참고'), findsOneWidget);
    expect(find.textContaining('계산 안 된'), findsWidgets);
    expect(find.textContaining('시급제 아님'), findsWidgets);
    expect(find.textContaining('주휴'), findsNothing);
    expect(find.textContaining('명세서'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('직원: 현재 명단과 사람 화면의 준비 중 표시', (tester) async {
    await pumpOwner(tester, FixtureService(), initialTab: 3);
    expect(find.text('일하는 중 3'), findsOneWidget);
    await tester.tap(find.text('민지').first);
    await tester.pumpAndSettle();
    expect(find.text('보건증 만료'), findsOneWidget);
    expect(find.text('문서함'), findsOneWidget);
    expect(find.text('준비 중'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
