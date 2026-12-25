import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import 'package:iljujob/data/services/ari_ask_service.dart';
import 'package:iljujob/presentation/ari/ari_ask_sheet.dart';
import 'package:iljujob/widget/ari_confirm_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 외부 AI 동의 시트(Apple 5.1.2(i)) · 아리 대화방 첫 화면 · 대화 속 카드가 굳은 모습(12-08)
/// 시험 안에서는 서버를 못 부른다(HTTP 400) — 동의 '안 물음', 대화 '빈 방'으로 그려진다.
// 시트 설명은 keepWords로 글자 사이에 \u2060(줄바꿈 막기)이 들어간다 — 빼고 비교
Finder shown(String part) =>
    find.byWidgetPredicate((w) => w is Text && (w.data ?? '').replaceAll('\u2060', '').contains(part));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'userType': 'client', 'userId': 330}));

  testWidgets('동의 시트: 처음 AI를 누르면 뜨고, 방침과 같은 말·끄는 곳을 보여 준다. [안 쓸래요]면 false', (t) async {
    bool? got;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () async => got = await ensureAiConsent(c), child: const Text('AI'))),
      ),
    ));
    await t.tap(find.text('AI'));
    await t.pumpAndSettle();
    expect(find.text('외부 AI를 써도 될까요?'), findsOneWidget);
    expect(shown('Google의 AI(Gemini)'), findsOneWidget);
    expect(shown('직원 이름'), findsOneWidget);
    expect(shown('마이 > 외부 AI 사용(아리)'), findsOneWidget);
    await t.tap(find.text('안 쓸래요'));
    await t.pumpAndSettle();
    expect(got, false);
    expect(AiConsent.agreedNow, false);
  });

  testWidgets('아리 대화: 빈 방이면 인사·추천 말, AI 표시와 안내는 ☰ 안에(12-11)', (t) async {
    await t.pumpWidget(const MaterialApp(home: AriChatScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('오늘은 뭘 도와드릴까요?'), findsOneWidget);
    expect(find.text('AI'), findsOneWidget); // 챗봇인 걸 알 수 있게(12-08 대표)
    expect(find.text('오늘·내일 출근 확인'), findsOneWidget);
    await t.tap(find.byTooltip('시킬 수 있는 일'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('지원자 전화 면접').hitTestable(), findsOneWidget);
    await t.ensureVisible(find.text('지난번 공고 다시 올려 줘'));
    await t.pumpAndSettle();
    await t.tap(find.text('지난번 공고 다시 올려 줘'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '지난번 공고 다시 올려 줘');
    await t.tap(find.byTooltip('지난 대화'));
    await t.pumpAndSettle();
    expect(find.textContaining('90일'), findsOneWidget);
    expect(find.textContaining('직접 눌러야'), findsOneWidget);
    await t.tap(find.text('아리가 기억하는 것'));
    await t.pumpAndSettle();
    expect(find.text('아리가 기억하는 것'), findsWidgets); // 시트 제목
  });

  testWidgets('아리 대화: 알바생은 알바생 추천 말', (t) async {
    await t.pumpWidget(const MaterialApp(home: AriChatScreen(worker: true)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('다음 근무 언제야?'), findsOneWidget);
    expect(find.text('알바 공고 올려 줘'), findsNothing);
    await t.tap(find.byTooltip('시킬 수 있는 일'));
    await t.pumpAndSettle();
    expect(find.text('지원자 전화 면접'), findsNothing);
  });

  testWidgets('아리 대화: 챙길 일을 먼저 말하고, 물으면 답·카드가 나온다. 첫 말은 새 대화로 보낸다', (t) async {
    t.view.physicalSize = const Size(320 * 3, 640 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    AriAskService.todos = [
      {'kind': 'applicants', 'text': '지원자 2명이 사장님 답을 기다려요.', 'ask': '지원자 중에 누가 좋아 보여?'},
      {'kind': 'chat', 'text': '안 읽은 채팅이 1개 있어요.', 'ask': '안 읽은 채팅 보여 줘'},
    ];
    addTearDown(() => AriAskService.todos = const []);
    Map? sent;
    http.Response ok(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3), disableAnimations: true),
            child: const AriChatScreen(),
          ),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('챙기면 좋을 일이 2가지', findRichText: true), findsOneWidget);
      await t.tap(find.text('지원자 중에 누가 좋아 보여?'));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(sent?['fresh'], true);
      expect(find.textContaining('박서연 님이 좋아 보여요', findRichText: true), findsOneWidget);
      expect(find.text('2가지를 확인했어요'), findsOneWidget);
      expect(find.text('안녕하세요. 내일 오실 수 있나요?'), findsOneWidget); // 초안 글(quote)
      expect(find.text('보내기'), findsOneWidget);
      expect(find.byTooltip('복사'), findsOneWidget);
      expect(t.takeException(), isNull);
    }, () => MockClient((r) async {
      if (r.url.path.endsWith('/ask') && r.method == 'POST') {
        sent = jsonDecode(r.body) as Map;
        return ok({'messages': [
          {'id': 1, 'role': 'me', 'text': sent!['text'], 'source': 'new', 'created_at': DateTime.now().toUtc().toIso8601String()},
          {'id': 2, 'role': 'ari', 'text': '**박서연** 님이 좋아 보여요.', 'source': 'ask', 'steps': ['지원자 살펴봄', '보낼 글 씀'],
            'created_at': DateTime.now().toUtc().toIso8601String(),
            'cards': [{'id': 1, 'type': 'confirm', 'title': '채팅 보내기', 'lines': [['받는 사람', '박서연님']], 'button': '보내기',
              'quote': '안녕하세요. 내일 오실 수 있나요?', 'request': {'method': 'POST', 'path': '/api/ari/rooms/1/message', 'body': {}}}]},
        ]});
      }
      return ok({'messages': []});
    }));
  });

  testWidgets('사장님이 제안 전 대화부터 출근 기록까지 조회만 하고 답을 다시 본다', (t) async {
    t.view.physicalSize = const Size(375, 812);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    AriAskService.todos = const [];
    const steps = ['근무 제안할 대화 보기', '오늘·내일 출근 확인', '내일 출근 미응답자', '오늘 출근 기록 대조'];
    final requests = <Map>[];
    http.Response ok(Object body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json; charset=utf-8'},
    );
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: true, textScaler: const TextScaler.linear(1.25)),
          child: const AriChatScreen(),
        )),
      ));
      await t.pumpAndSettle();
      for (final step in steps) {
        final target = find.text(step).last;
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
        expect(requests.last['text'], step);
        expect(requests.last['work_lookup'], true);
        expect(t.takeException(), isNull);
      }
      expect(requests.length, steps.length);
      expect(find.textContaining('출근 기록 1건', findRichText: true), findsOneWidget);
    }, () => MockClient((r) async {
      if (r.method == 'GET') return ok({'work_lookup': true, 'messages': []});
      expect(r.url.path, endsWith('/ari/ask'));
      requests.add(jsonDecode(r.body) as Map);
      final i = requests.length;
      return ok({'messages': [
        {'id': i * 2 - 1, 'role': 'me', 'text': steps[i - 1], 'source': 'review'},
        {'id': i * 2, 'role': 'ari', 'source': 'review', 'text': i == steps.length ? '출근 기록 1건' : '확인했어요',
          'cards': [
            if (i < steps.length) {'id': 1, 'type': 'open', 'route': 'work_lookup', 'ask': steps[i], 'button': steps[i]},
          ]},
      ]});
    }));
  });

  test('대화 나누기: 새 대화 표시와 6시간 쉼에서 끊는다', () {
    Map<String, dynamic> m(String at, [String source = 'ask']) => {'created_at': at, 'source': source};
    final talks = ariTalks([
      m('2026-12-11T01:00:00Z'), m('2026-12-11T01:01:00Z'), // 한 대화
      m('2026-12-11T02:00:00Z', 'new'), // [+ 새 대화]
      m('2026-12-11T09:00:00Z', 'morning'), // 7시간 뒤 아리가 먼저
      {'source': 'ask'}, // 방금 보낸 말(시각 아직 없음)
    ]);
    expect(talks.map((t) => t.length), [2, 1, 2]);
    expect(ariTalks(const []), isEmpty);
  });

  testWidgets('대화 속 카드: 보냄은 칩, 안 함은 접힌 한 줄로 다시 열어도 그대로', (t) async {
    Widget card(String state) => AriConfirmCard(
      card: {'id': 1, 'type': 'confirm', 'title': '근무 넣기', 'lines': [['언제', '12/9']], 'button': '넣기', 'state': state,
        'request': {'method': 'POST', 'path': '/api/ari/slots', 'body': {'source': 'ari'}}},
      onOpen: (_, __) {},
    );
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [card('sent'), card('skipped')]))));
    expect(find.text('보냄'), findsOneWidget);
    expect(find.text('넣기'), findsNothing); // 보낸 카드엔 버튼이 없다
    expect(find.text('안 함 · 근무 넣기'), findsOneWidget);
  });
}
