// 알바생 마이(#719 토스형): 320pt 넘침 없음 · '일한 횟수' 칸은 서버가 completedCount를 줄 때만.
import 'dart:async';
import 'dart:convert';

import 'package:iljujob/presentation/screens/client_screen/client_my_page_screen.dart';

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
  testWidgets('조회 실패 뒤 다시 확인하면 정산 대기 금액을 표시한다', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    var attempts = 0;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/settlement-summary')) {
        if (++attempts == 1) return http.Response('{}', 500);
        return http.Response('{"completedAmount":0,"expectedAmount":23000}', 200);
      }
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: WorkerMyPageScreen()));
      await t.pumpAndSettle();
      expect(find.text('불러오지 못했어요'), findsOneWidget);
      expect(find.text('0원'), findsNothing);
      await t.tap(find.text('다시 확인'));
      await t.pumpAndSettle();
      expect(find.text('0원'), findsOneWidget);
      expect(find.text('23,000원'), findsOneWidget);
      expect(find.text('다시 확인'), findsNothing);
    }, () => client);
  });

  testWidgets('사장님 이용권·구독은 조회가 끝나야 수량·가입 상태를 표시한다', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    final first = Completer<http.Response>();
    var passes = 0;
    var subscriptions = 0;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/remain')) {
        if (++passes == 1) return first.future;
        return http.Response('{"remaining":0}', 200);
      }
      if (req.url.path.endsWith('/subscription/status')) {
        if (++subscriptions == 1) return http.Response('{}', 503);
        return http.Response('{"active":true,"plan":"many"}', 200);
      }
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: ClientMyPageScreen()));
      await t.pump();
      expect(find.text('0개'), findsNothing);
      expect(find.text('남은 이용권을 확인하지 못했어요'), findsNothing);
      first.complete(http.Response('{}', 200));
      await t.pumpAndSettle();
      expect(find.text('남은 이용권을 확인하지 못했어요'), findsOneWidget);
      expect(find.text('0개'), findsNothing);
      expect(find.text('구독하기'), findsNothing);
      await t.tap(find.text('다시 확인').first);
      await t.pumpAndSettle();
      expect(find.text('0개'), findsOneWidget);
      await t.ensureVisible(find.text('구독 상태를 확인하지 못했어요'));
      await t.tap(find.text('다시 확인'));
      await t.pumpAndSettle();
      expect(find.text('구독 관리'), findsOneWidget);
    }, () => client);
  });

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
    expect(find.text('정산 예정'), findsOneWidget);
    expect(find.text('0원'), findsNWidgets(2));
  });

  testWidgets('돈이 0원이면 정산 완료 대신 일한 횟수', (tester) async {
    await _pump(tester, {'completedAmount': 0, 'expectedAmount': 0, 'completedCount': 3});
    expect(find.textContaining('정산 완료'), findsNothing);
    expect(find.text('3회 일했어요'), findsOneWidget);
    expect(find.text('0원'), findsNothing);
  });
}
