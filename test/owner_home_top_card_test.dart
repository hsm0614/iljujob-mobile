// 사장님 홈 맨 위 한 칸(12-16 시안): 상태마다 할 일 하나만 고르는지 + 320pt·1.3배에서 넘치지 않는지
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final day = DateTime.now().add(const Duration(days: 3)).toIso8601String().substring(0, 10);
  final old = DateTime.now().toUtc().subtract(const Duration(hours: 10)).toIso8601String();
  Map<String, Object?> job({int applicants = 0, String status = 'active'}) => {
        'id': 42,
        'title': '연남동 팝업스토어 음료 서빙과 행사 보조 아주 긴 제목',
        'status': status,
        'pay': '120000',
        'pay_type': '일급',
        'start_date': day,
        'end_date': day,
        'start_time': '09:00',
        'end_time': '18:00',
        'created_at': old,
        'applicant_count': applicants,
        'is_urgent': 1,
      };

  final cases = <String, (int, Map<String, Object?>)>{
    '2명이 답장을 기다려요': (2, job(applicants: 3)),
    '아직 지원이 없어요': (0, job()),
    '지원자에게 아리가 먼저 답장할까요?': (0, job(applicants: 3)),
    '지난 공고 그대로 다시 올릴까요?': (0, job(applicants: 1, status: 'closed')),
  };

  for (final c in cases.entries) {
    testWidgets('맨 위 한 칸: ${c.key} (320pt·1.3배)', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'userId': 1});
      await http.runWithClient(
        () async {
          await t.pumpWidget(MaterialApp(home: ClientHomeScreen(api: AiApi(''))));
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(find.text(keepWords(c.key)), findsOneWidget);
          // 한 칸만 — 다른 상태 제목은 없다
          for (final other in cases.keys.where((k) => k != c.key)) {
            expect(find.text(keepWords(other)), findsNothing);
          }
          expect(find.text('오늘 할 일'), findsNothing);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 15));
        },
        () => MockClient((r) async {
          if (r.url.path.endsWith('/my-jobs')) {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'jobs': [c.value.$2],
                'pagination': {'totalCount': 1, 'totalPages': 1},
              })),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (r.url.path.endsWith('/client/summary')) {
            return http.Response(jsonEncode({'unansweredApplicants': c.value.$1}), 200);
          }
          return http.Response('{}', 404);
        }),
      );
    });
  }

  // 맨 끝에 둔다 — 전화 가능 여부는 앱이 켜 있는 동안 한 번 읽고 그대로라(PhoneInterviewApi 캐시) 앞 테스트에 번진다
  testWidgets('채팅만 선택했으면 다시 전화를 권하지 않고 공고 줄에서 공유할 수 있다', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({'userId': 1});
    await http.runWithClient(
      () async {
        await t.pumpWidget(MaterialApp(home: ClientHomeScreen(api: AiApi(''))));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text(keepWords('다음 지원자부터 아리가 먼저 전화할까요?')), findsNothing);
        expect(find.text(keepWords('지원자에게 아리가 먼저 답장할까요?')), findsNothing);
        expect(find.byTooltip('공고 공유'), findsOneWidget);
        expect(find.text('지원자 3명 ›'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 15));
      },
      () => MockClient((r) async {
        if (r.url.path.endsWith('/my-jobs')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'jobs': [{...job(applicants: 3), 'ai_reply_config': {'enabled': true}}],
              'pagination': {'totalCount': 1, 'totalPages': 1},
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (r.url.path.endsWith('/phone-interviews/me')) return http.Response(jsonEncode({'available': true}), 200);
        if (r.url.path.endsWith('/client/summary')) return http.Response(jsonEncode({'unansweredApplicants': 0}), 200);
        return http.Response('{}', 404);
      }),
    );
  });
}
