import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_ask_sheet.dart';
import 'package:iljujob/presentation/ari/ari_guide.dart';
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 아리가 화면에서 같이 해 주기(12-11) — 채우기만 하고 저장은 사장님이, 만지면 멈춘다
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'userType': 'client', 'userId': 330}));

  final posts = <Map>[];
  http.Client server({bool missingOut = true, Object? correction}) => MockClient((r) async {
    if (r.method == 'POST' && r.url.path.endsWith('/corrections')) posts.add(jsonDecode(r.body) as Map);
    final body =
        r.method == 'POST'
            ? {'ok': true}
            : {
              'id': 31,
              'status': 'active',
              'answer': 'yes',
              'link_url': 'https://example.com/a',
              'missing_out': missingOut,
              'open_correction': correction,
              'slot': {'work_date': '2026-12-10', 'start_time': '10:00', 'end_time': '18:00'},
              'record': {'state': 'needs_check', 'in_at': '2026-12-10T01:01:00Z', 'version': 3},
            };
    return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });

  late NavigatorState nav;
  var opened = 0;
  Widget app() => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (c) {
          nav = Navigator.of(c);
          return const Align(alignment: Alignment.bottomLeft, child: AriSpot('nav_work', child: SizedBox(width: 80, height: 60)));
        },
      ),
    ),
  );
  Future<void> go(WidgetTester t, {Map<String, dynamic> args = const {'id': 31, 'name': '김민지', 'out': '18:00'}}) async {
    posts.clear();
    opened = 0;
    await t.pumpWidget(app());
    AriGuide.start(nav, args, open: (_) => opened++);
  }

  Future<void> run(WidgetTester t, int ms) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('퇴근만 빠졌으면 시각을 채우고 [확인 요청] 앞에서 멈춘다 — 누르면 저장', (t) async {
    await http.runWithClient(() async {
      await go(t);
      await run(t, 1000);
      expect(find.textContaining('출퇴근 칸을 열고'), findsOneWidget);
      await run(t, 9000);
      expect(opened, 1);
      expect(find.text('18:00'), findsOneWidget);
      expect(find.textContaining('맞으면 파란 버튼'), findsOneWidget);
      expect(posts, isEmpty); // 아리는 저장하지 않는다
      await t.tap(find.widgetWithText(ElevatedButton, '확인 요청'));
      await run(t, 2500);
      expect(posts.single['out_at'], '2026-12-10 18:00');
      expect(posts.single['source'], 'ari');
      expect(find.textContaining('맞으면 파란 버튼'), findsNothing);
      await run(t, 5000);
    }, () => server());
  });

  testWidgets('출근·퇴근을 고칠 때는 이유까지 적는다', (t) async {
    await http.runWithClient(() async {
      await go(t, args: {'id': 31, 'name': '김민지', 'in': '10:05', 'out': '18:00'});
      await run(t, 15000);
      expect(find.text('퇴근 기록이 비어 있어서 적었어요'), findsOneWidget);
      expect(find.textContaining('맞으면 파란 버튼'), findsOneWidget);
      expect(posts, isEmpty);
    }, () => server());
  });

  testWidgets('움직이는 동안 화면을 만지면 멈추고 더 열지 않는다', (t) async {
    await http.runWithClient(() async {
      await go(t);
      await run(t, 800);
      await t.tapAt(const Offset(200, 100));
      await run(t, 600);
      expect(find.textContaining('멈췄어요'), findsOneWidget);
      await run(t, 9000);
      expect(opened, 0);
      expect(find.textContaining('멈췄어요'), findsNothing);
    }, () => server());
  });

  testWidgets('이미 확인을 기다리는 기록이면 시트를 열지 않는다', (t) async {
    await http.runWithClient(() async {
      await go(t);
      await run(t, 6000);
      expect(find.textContaining('이미 확인을 기다리고'), findsOneWidget);
      expect(find.text('18:00'), findsNothing);
      await run(t, 5000);
    }, () => server(correction: {'id': 1, 'by_side': 'owner', 'status': 'open', 'after': {}, 'before': {}}));
  });

  testWidgets('대화에서 적어 달라고 하면 답 뒤에 채팅이 내려가고 적으러 간다', (t) async {
    opened = 0;
    http.Response ok(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    await http.runWithClient(() async {
      await t.pumpWidget(
        MaterialApp(
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: w!),
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showAriAskSheet(c, worker: false, first: '민지 어제 6시 퇴근으로 적어 줘', onOpen: (r, _) => r == 'work_records' && ++opened > 0),
                child: const Text('아리'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('아리'));
      await run(t, 900);
      expect(find.byType(AriChatScreen), findsOneWidget);
      await run(t, 1600);
      expect(find.byType(AriChatScreen), findsNothing); // 내려갔다
      expect(find.textContaining('출퇴근 칸을 열고'), findsOneWidget);
      await run(t, 9000);
      expect(opened, 1);
      expect(find.textContaining('맞으면 파란 버튼'), findsOneWidget);
      expect(posts, isEmpty);
    }, () => MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/ask')) {
        return ok({'messages': [
          {'id': 1, 'role': 'me', 'text': '민지 어제 6시 퇴근으로 적어 줘', 'source': 'new', 'created_at': DateTime.now().toUtc().toIso8601String()},
          {'id': 2, 'role': 'ari', 'text': '적어 둘게요.', 'source': 'ask', 'created_at': DateTime.now().toUtc().toIso8601String(),
            'cards': [{'id': 1, 'type': 'confirm', 'title': '출퇴근 적기', 'lines': [], 'button': '적기', 'guide': {'kind': 'record', 'id': 31, 'name': '김민지', 'out': '18:00'},
              'request': {'method': 'POST', 'path': '/api/ari/assignments/31/corrections', 'body': {}}}]},
        ]});
      }
      if (r.url.path.endsWith('/ai-consent')) return ok({'consent': true}); // 동의는 이미 했다
      if (r.url.path.contains('/chat')) return ok({'messages': []});
      return http.Response.fromStream(await server().send(http.Request(r.method, r.url)..body = r.body));
    }));
  });

  testWidgets('지원자 같이 보기: 지원한 순서대로 사실만 말하고, 끝나면 사라진다', (t) async {
    http.Response ok(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    Map card(int id, String name, String status, {String? reason, Map? facts}) =>
        {'worker_id': id, 'name': name, 'status': status, 'chat_room_id': id, 'applied_at': '2026-12-10T01:00:00Z', 'reason': reason, 'facts': facts ?? {}};
    await http.runWithClient(() async {
      await t.pumpWidget(app());
      AriGuide.start(nav, const {'kind': 'applicants', 'job_id': 5}, open: (_) => opened++);
      await run(t, 2500);
      expect(ariOpenApplicantsJob.value, 5); // 지원자 칸이 이 값을 보고 연다
      nav.push(MaterialPageRoute<void>(
        builder: (_) => AriApplicantsScreen(group: JobApplicantGroup(jobId: 5, jobTitle: '홀서빙', jobStatus: 'active', applicants: const [])),
      ));
      await run(t, 1500);
      expect(find.textContaining('박서연님 (1/2)\n지난 출근 3번 모두 왔어요'), findsOneWidget); // 채용된 김확정은 빠진다
      await t.tap(find.text('다음 분'));
      await run(t, 600);
      expect(find.textContaining('이하늘님 (2/2)\n아직 확인된 게 없어요'), findsOneWidget);
      await t.tap(find.text('다 봤어요'));
      await run(t, 400);
      expect(find.textContaining('이하늘님 (2/2)'), findsNothing);
      await run(t, 9000);
      ariOpenApplicantsJob.value = null;
      expect(t.takeException(), isNull);
    }, () => MockClient((r) async {
      if (r.url.path.endsWith('/applicants')) {
        return ok({'cards': [
          card(1, '김확정', 'hired'),
          card(2, '박서연', 'waiting', reason: '지난 출근 3번 모두 왔어요 · 가게에서 1.2km'),
          card(3, '이하늘', 'held'),
        ]});
      }
      return ok({'ready': false, 'recipients': []});
    }));
  });
}
