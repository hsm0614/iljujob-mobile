// 근무 칸의 아리(12-25 시안 #ari): 보던 현장의 확인할 일 → 대상과 글 확인 → 답 기다림 → 근무 칸으로 복귀.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';
import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

class _Board extends AriBoardService {
  final data = jsonDecode(File('test/fixtures/work_tab/four_sites.json').readAsStringSync()) as Map<String, dynamic>;
  final asked = <String>[];
  bool fail = false, app = true;
  String? inAt;

  @override
  Future<BoardJson> request(String method, String path, [BoardJson? body]) async {
    asked.add('$method $path');
    final uri = Uri.parse(path);
    if (uri.path == '/board/records') {
      if (fail) throw const SocketException('시험');
      if (uri.queryParameters['date'] != '2026-12-07') return {'rows': [], 'corrections': []};
      final site = uri.queryParameters['site_id'];
      final r = (data['/board/records'] as Map).cast<String, dynamic>();
      return {...r, 'rows': [for (final x in r['rows'] as List) if (site == null || '${x['site_id']}' == site) x]};
    }
    if (uri.path == '/assignments/2') {
      return {
        'id': 2, 'status': 'active', 'state': 'before', 'chat_room_id': 31,
        'slot': {'id': 2, 'job_id': 0, 'work_date': '2026-12-07', 'start_time': '10:00', 'end_time': '13:00'},
        'staff': {'id': 2, 'name': '민재', 'has_app': app, 'phone': '010-0000-0000'},
        'record': {'in_at': inAt, 'out_at': null},
      };
    }
    return (data[uri.path] as Map?)?.cast<String, dynamic>() ?? {};
  }
}

void main() {
  setUpAll(loadAppFonts);

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    Future<List<Map>> open(WidgetTester t, _Board api, Future<void> Function() body, {Object? Function()? message}) async {
      final sent = <Map>[];
      await runScreen(t, () => Scaffold(body: WorkTab(service: api, date: DateTime(2026, 12, 7), initialTab: 2)), (http.Request r) {
        if (r.url.path == '/api/ari/ask') {
          if (r.method == 'GET') return {'enabled': true};
          return {
            'answer': '내일 근무 답변이에요.',
            'messages': [
              {'id': 1, 'role': 'me', 'text': '내일 출근 확인'},
              {'id': 2, 'role': 'ari', 'text': '내일 유효 근무 1건 · 미응답 1건', 'cards': [{'id': 1, 'type': 'open', 'route': 'work_week', 'button': '근무표 확인', 'args': {}}]},
            ],
          };
        }
        if (r.url.path == '/api/user/ai-consent') return {'consent': true};
        if (r.url.path == '/api/ari/rooms/31/message') {
          sent.add(jsonDecode(r.body) as Map);
          return message?.call() ?? {'ok': true, 'chatRoomId': 31};
        }
        return {};
      }, body, width: w, height: h, scale: scale, prefs: {'userId': 8, 'userType': 'client', 'work_tab_intro_v1': true});
      return sent;
    }

    testWidgets('짚어준 일 → 한 사람에게 묻기 → 답 기다림 → 보던 칸으로 $n', (t) async {
      final api = _Board();
      final sent = await open(t, api, () async {
        await t.tap(find.text('아리'));
        await settle(t);
        expect(find.textContaining(keepWords('모든 현장 · 12월 7일(월)')), findsOneWidget);
        expect(find.textContaining('결근'), findsNothing);
        await shot(t, '아리-짚어준-일_$n');
        await t.scrollUntilVisible(find.text('도착했는지 물어볼까요?'), 80, scrollable: find.byType(Scrollable).last);
        await t.tap(find.text('도착했는지 물어볼까요?'));
        await settle(t);
        expect(find.text(keepWords('출근 기록이 없어요')), findsOneWidget);
        await shot(t, '아리-출근-확인_$n');
        await t.tap(find.widgetWithText(AppPrimaryButton, '도착했는지 물어보기'));
        await settle(t);
        expect(find.textContaining(keepWords('성수 팝업 근무에 도착하셨나요?')), findsOneWidget);
        expect(find.text('민재님에게 보내기').hitTestable(), findsOneWidget);
        await shot(t, '아리-대상과-질문_$n');
        await t.tap(find.text('민재님에게 보내기'));
        await settle(t);
        expect(find.text(keepWords('답변을 기다리고 있어요')), findsOneWidget);
        expect(find.text('아직 없음'), findsOneWidget); // 물어본 것은 출근이 아니다
        await shot(t, '아리-답변-대기_$n');
        await t.tap(find.text('확인할 일로 돌아가기'));
        await settle(t);
        await t.pageBack();
        await settle(t);
        expect(find.textContaining('확인할 기록 1건'), findsOneWidget); // 보던 출퇴근 칸
      });
      expect(sent.single['source'], 'ari');
      expect(sent.single['message'], contains('민재님'));
    });

    testWidgets('보내기 전에 닫으면 안 가고, 끊기면 같은 번호로 다시 보낸다 $n', (t) async {
      var first = true;
      final sent = await open(t, _Board(), () async {
        await t.tap(find.text('아리'));
        await settle(t);
        await t.scrollUntilVisible(find.text('도착했는지 물어볼까요?'), 80, scrollable: find.byType(Scrollable).last);
        await t.tap(find.text('도착했는지 물어볼까요?'));
        await settle(t);
        await t.tap(find.text('도착했는지 물어보기'));
        await settle(t);
        await t.tapAt(const Offset(20, 20));
        await settle(t);
        expect(find.text(keepWords('출근 기록이 없어요')), findsOneWidget);
        await t.tap(find.text('도착했는지 물어보기'));
        await settle(t);
        await t.tap(find.text('민재님에게 보내기'));
        await settle(t);
        expect(find.textContaining(keepWords('두 번 가지 않아요')), findsOneWidget);
        await shot(t, '아리-전송-실패_$n');
        await t.tapAt(const Offset(20, 20)); // 창을 닫고 새로 물어도 같은 번호
        await settle(t);
        await t.tap(find.text('도착했는지 물어보기'));
        await settle(t);
        await t.tap(find.text('민재님에게 보내기'));
        await settle(t);
        expect(find.text(keepWords('답변을 기다리고 있어요')), findsOneWidget);
      }, message: () {
        if (first) {
          first = false;
          throw const SocketException('시험');
        }
        return null;
      });
      expect(sent.length, 2);
      expect(sent[0]['request_id'], sent[1]['request_id']);
    });

    testWidgets('아리 답에서 근무표를 고르면 고른 현장 그대로 근무 칸으로 $n', (t) async {
      await open(t, _Board(), () async {
        await t.tap(find.text('모든 현장'));
        await settle(t);
        await t.tap(find.text('성수 팝업').last);
        await settle(t);
        await t.tap(find.text('아리'));
        await settle(t);
        final ask = find.text('내일 올 수 있는지 답 보기');
        await t.scrollUntilVisible(ask, 80, scrollable: find.byType(Scrollable).last);
        await t.ensureVisible(ask);
        await settle(t);
        await t.tap(ask);
        await settle(t);
        for (var i = 0; i < 30 && find.text('근무표 확인').evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await shot(t, '아리-답과-근무표_$n');
        await t.tap(find.text('근무표 확인'));
        await settle(t);
        expect(find.byTooltip('근무 넣기 메뉴'), findsOneWidget); // 근무표 탭
        expect(find.text('성수 팝업'), findsWidgets);
        expect(find.text('모든 현장'), findsNothing);
      });
    });

    testWidgets('빈자리를 누르면 근무 칸으로 돌아와 그 자리 사람 구하기가 열린다 $n', (t) async {
      await open(t, _Board(), () async {
        await t.tap(find.text('아리'));
        await settle(t);
        final gap = find.textContaining('빈자리 2곳');
        await t.scrollUntilVisible(gap, 80, scrollable: find.byType(Scrollable).last);
        await t.tap(gap);
        await settle(t);
        expect(find.text(keepWords('확인할 일이 2건 있어요')), findsNothing);
        await shot(t, '아리-빈자리에서-사람-구하기_$n');
        expect(find.byType(AppSheetFrame), findsOneWidget);
      });
    });

    testWidgets('앱 없는 사람·이미 출근·조회 실패·고른 현장 $n', (t) async {
      final api = _Board()..app = false;
      await open(t, api, () async {
        await t.tap(find.text('모든 현장'));
        await settle(t);
        await t.tap(find.text('성수 팝업').last);
        await settle(t);
        await t.tap(find.text('아리'));
        await settle(t);
        expect(find.textContaining(keepWords('성수 팝업 · 12월 7일(월)')), findsOneWidget);
        await t.scrollUntilVisible(find.text('도착했는지 물어볼까요?'), 80, scrollable: find.byType(Scrollable).last);
        await t.tap(find.text('도착했는지 물어볼까요?'));
        await settle(t);
        expect(find.text('도착했는지 물어보기'), findsNothing);
        expect(find.text('채팅 열기'), findsNothing);
        expect(find.text('번호 보기'), findsOneWidget);
        await shot(t, '아리-앱-없는-사람_$n');
        await t.tap(find.text('확인할 일로 돌아가기'));
        await settle(t);
        api.inAt = '2026-12-07T01:00:00Z';
        await t.scrollUntilVisible(find.text('도착했는지 물어볼까요?'), 80, scrollable: find.byType(Scrollable).last);
        await t.tap(find.text('도착했는지 물어볼까요?'));
        await settle(t);
        expect(find.text(keepWords('10:00 출근 기록이 있어요')), findsOneWidget);
        expect(find.text('도착했는지 물어보기'), findsNothing);
        await t.pageBack();
        await settle(t);
        await t.pageBack();
        await settle(t);
        expect(find.text('성수 팝업'), findsWidgets); // 고른 현장 그대로
        expect(find.text('모든 현장'), findsNothing);
      });
      final bad = _Board();
      await open(t, bad, () async {
        await t.tap(find.text('직원'));
        await settle(t);
        bad.fail = true;
        await t.tap(find.text('아리'));
        await settle(t);
        expect(find.text('확인할 일을 다시 불러오기'), findsOneWidget);
        expect(find.textContaining(keepWords('확인할 일이 없어요')), findsNothing);
        bad.fail = false;
        await t.tap(find.text('확인할 일을 다시 불러오기'));
        await settle(t);
        expect(find.textContaining(keepWords('확인할 일이')), findsOneWidget);
      });
    });
  }
}
