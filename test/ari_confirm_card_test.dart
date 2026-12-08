import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/ari_confirm_card.dart';

/// 아리 확인 카드(12-08 B): 무엇을·누구에게 줄 · [고치기]·[안 해요] · 화면 열기 카드
void main() {
  Future<List<(String, Map)>> show(WidgetTester t, Map<String, dynamic> card) async {
    final opened = <(String, Map)>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: AriConfirmCard(card: card, onOpen: (r, a) => opened.add((r, a))))),
    ));
    return opened;
  }

  testWidgets('확인 카드: 줄·버튼, [고치기]는 화면 열기, [안 해요]는 접힘', (t) async {
    final opened = await show(t, {
      'type': 'confirm',
      'title': '대타 묻기',
      'lines': [
        ['언제', '12/9(수) 10:00–16:00'],
        ['누구에게', '김민지'],
      ],
      'button': '물어보기',
      'request': {'method': 'POST', 'path': '/api/ari/slots/2/ask', 'body': {'staff_ids': [6], 'source': 'ari'}},
      'edit': {'route': 'work_today', 'args': {'date': '2026-12-09'}},
    });
    expect(find.text('대타 묻기'), findsOneWidget);
    expect(find.text('김민지'), findsOneWidget);
    expect(find.text('물어보기'), findsOneWidget);
    await t.tap(find.text('고치기'));
    expect(opened.single.$1, 'work_today');
    await t.tap(find.text('안 해요'));
    await t.pump();
    expect(find.text('물어보기'), findsNothing);
    expect(find.textContaining('안 하기로 했어요'), findsOneWidget);
  });

  testWidgets('공고 초안 카드: 서버 실행 없이 공고 화면을 채워서 연다', (t) async {
    final opened = await show(t, {
      'type': 'confirm',
      'title': '공고 초안',
      'lines': [
        ['하는 일', '홀'],
      ],
      'button': '공고 화면에서 확인',
      'route': 'job_post',
      'args': {'title': '홀', 'headcount': 2},
    });
    await t.tap(find.text('공고 화면에서 확인'));
    expect(opened.single.$1, 'job_post');
    expect(opened.single.$2['headcount'], 2);
  });
}
