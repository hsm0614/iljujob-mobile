import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ai_consent.dart';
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

  testWidgets('아리 대화방: 빈 방이면 인사·사장님 추천 질문 5개·90일 안내', (t) async {
    await t.pumpWidget(const MaterialApp(home: AriChatScreen()));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    for (final q in ['오늘 누가 와?', '빈 근무 찾기', '근무 넣기', '공고 올리기', '이번 달 인건비']) {
      expect(find.text(q), findsOneWidget, reason: q);
    }
    expect(find.textContaining('90일'), findsOneWidget);
    // 챗봇인 걸 알 수 있게(12-08 대표): 머리에 'AI 비서' 표시, 할 수 있는 것·못 하는 것 소개
    expect(find.text('AI 비서'), findsOneWidget);
    expect(find.text('아리는 알바일주의 AI 비서예요'), findsOneWidget);
    expect(find.textContaining('직접 눌러야'), findsOneWidget);
  });

  testWidgets('아리 대화방: 알바생은 알바생 추천 질문', (t) async {
    await t.pumpWidget(const MaterialApp(home: AriChatScreen(worker: true)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    for (final q in ['다음 근무 언제?', '이번 달 몇 시간?', '내 지원 현황']) {
      expect(find.text(q), findsOneWidget, reason: q);
    }
    expect(find.text('빈 근무 찾기'), findsNothing);
  });

  testWidgets('아리가 기억하는 것: ⋯ 메뉴에 있고, 못 불러오면 안내', (t) async {
    await t.pumpWidget(const MaterialApp(home: AriChatScreen()));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byTooltip('더 보기'));
    await t.pumpAndSettle();
    expect(find.text('아리가 기억하는 것'), findsOneWidget);
    await t.tap(find.text('아리가 기억하는 것'));
    await t.pumpAndSettle();
    expect(find.text('아리가 기억하는 것'), findsOneWidget); // 시트 제목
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
