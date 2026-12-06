// 알바생 마이(#719 토스형): 320pt 넘침 없음 · '일한 횟수' 칸은 서버가 completedCount를 줄 때만.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_my_page_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, Map<String, dynamic> summary) async {
  SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1, 'workerName': '김일주'});
  tester.view.physicalSize = const Size(320, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient((req) async {
    final p = req.url.path;
    final body = p.endsWith('/settlement-summary')
        ? summary
        : p.endsWith('/activity-score')
        ? {'total_score': 72, 'grade': 'A'}
        : {'name': '김일주', 'phone': '01012345678'};
    return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });
  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(home: WorkerMyPageScreen(onGoCalendar: () {})));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }, () => client);
}

void main() {
  testWidgets('320pt: 새 서버 — 일한 횟수 칸 · S등급까지 28점', (tester) async {
    await _pump(tester, {'completedAmount': 412000, 'expectedAmount': 130000, 'completedCount': 6});
    expect(tester.takeException(), isNull);
    expect(find.text('412,000원'), findsOneWidget);
    expect(find.text('6회'), findsOneWidget);
    // 12-05: 신뢰도 줄을 '신뢰도 N점 · 등급 · 다음 등급까지 N점' 한 줄로
    expect(find.textContaining('까지 28점'), findsOneWidget);
  });

  testWidgets('옛 서버(completedCount 없음) — 일한 횟수 칸 없이 2칸', (tester) async {
    await _pump(tester, {'completedAmount': 0, 'expectedAmount': 0});
    expect(tester.takeException(), isNull);
    expect(find.text('일한 횟수'), findsNothing);
    expect(find.text('일할 예정'), findsOneWidget);
  });
}
