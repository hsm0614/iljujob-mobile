import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/phone_interview/phone_interview.dart';
import 'package:iljujob/widget/ari_confirm_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    expect(find.textContaining('안 함 · '), findsOneWidget);
  });

  testWidgets('사장님이 한 번 확인한 뒤에만 전화 면접을 요청하고 서버 문구를 보여 준다', (t) async {
    SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1});
    const result = '아리가 2분 뒤 전화할게요. 끝나면 요약을 알려 드려요.';
    var sent = 0;
    await http.runWithClient(() async {
      await show(t, {
        'type': 'confirm',
        'action': 'phone_interview',
        'title': '지원자 전화 면접',
        'lines': [
          ['지원자', '김민지님'],
        ],
        'button': '전화 면접 요청',
        'request': {'method': 'POST', 'path': '/api/ari/rooms/12/call', 'body': {'confirmed': true}},
      });
      expect(sent, 0);
      await t.tap(find.text('전화 면접 요청'));
      await t.pumpAndSettle();
      expect(sent, 1);
      expect(find.text(result), findsOneWidget);
      expect(find.text('전화 면접 요청'), findsNothing);
    }, () => MockClient((r) async {
      expect(r.url.path, '/api/ari/rooms/12/call');
      expect(r.method, 'POST');
      expect(jsonDecode(r.body)['confirmed'], true);
      sent++;
      return http.Response.bytes(utf8.encode(jsonEncode({'message': result})), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
  });

  testWidgets('일부 답을 완료로 표시하거나 고치게 하지 않는다', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PhoneInterviewLine({
      'call_id': 1,
      'call_status': 'partial',
      'call_summary': '주말 가능',
      'call_answers': [
        {'key': 'date', 'answer': '주말 가능'},
      ],
    }))));
    expect(find.text('전화 면접 일부 · 주말 가능'), findsOneWidget);
    expect(find.textContaining('통화 끝'), findsNothing);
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
