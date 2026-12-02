// 근무 캘린더(#719 토스형): 320pt 폰에서 요약 카드 하나 · 고른 날 '+ 근무 기록' · 줄 아래 완료/삭제가 넘침 없이 보이는지.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/presentation/screens/worker_calendar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('320pt: 요약 카드 · 공고별 정산 접기 · 고른 날 + 근무 기록', (tester) async {
    await initializeDateFormatting('ko_KR');
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final today = DateTime.now();
    String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/worker-sessions/month')) {
        return http.Response(jsonEncode({
          'items': [
            {'id': 1, 'source': 'manual', 'work_date': ymd(today), 'title': '물류센터 상하차 야간 아주 긴 제목', 'pay': 130000,
              'start_time': '22:00', 'end_time': '06:00', 'status': 'scheduled'},
          ],
        }), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response('[]', 200);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: WorkerCalendarScreen()));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }, () => client);

    expect(tester.takeException(), isNull);
    expect(find.text('${today.month}월에 버는 돈'), findsOneWidget);
    expect(find.text('+ 근무 기록'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);

    await tester.tap(find.text('공고별 정산'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('접기'), findsOneWidget);
  });
}
