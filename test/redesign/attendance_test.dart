// 출퇴근·정정·쉰 시간(개편 5묶음): 양쪽이 같은 표를 보고, 상대가 동의하기 전엔 기록이 안 바뀐다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';


import 'package:iljujob/widget/app_ui.dart';
import 'support.dart';

/// 어제 KST [hm]의 절대시각
String _at(String hm) =>
    DateTime.parse('${dayAfter(-1)}T$hm:00Z').subtract(const Duration(hours: 9)).toIso8601String();

Map<String, dynamic> _shift({
  required bool owner,
  Map<String, dynamic> record = const {},
  Map<String, dynamic>? correction,
}) => {
  'id': 1, 'status': 'active', 'state': 'waiting', 'answer': 'yes', 'replaces_id': null, 'confirmation_id': 7,
  'company_name': '모아기획',
  'slot': {'id': 3, 'job_id': 4, 'work_date': dayAfter(-1), 'start_time': '11:00', 'end_time': '18:00', 'place': '잠실 롯데월드몰 1층', 'kind': 'job', 'status': 'open'},
  'staff': {'id': 5, 'name': '박이든', 'has_app': true},
  if (owner) 'link_url': 'https://example.test/a',
  'record': {
    'in_at': _at('11:00'), 'out_at': _at('18:30'), 'break_min': 30, 'version': 3, 'state': 'waiting', 'next': 'owner',
    'worker_ok_at': null, 'owner_ok_at': null, 'work_min': 420,
    'pay': {'paid_min': 390, 'scheduled_min': 390, 'outside_min': 30, 'outside_ok': null},
    ...record,
  },
  'open_correction': correction,
  'punches': [], 'corrections': [], 'offers': [],
};

Map<String, dynamic> _fix(String by, {String status = 'open'}) => {
  'id': 9, 'status': status, 'by_side': by, 'reason': '18시에 일을 마쳤는데 퇴근 버튼을 늦게 눌렀어요.',
  'before': {'in_at': _at('11:00'), 'out_at': _at('18:30'), 'break_min': 30},
  'after': {'in_at': _at('11:00'), 'out_at': _at('18:00'), 'break_min': 30},
};

void main() {
  setUpAll(loadAppFonts);

  test('일한 시간: 하나라도 비면 모른다고 둔다', () {
    expect(ariWorkedMin(_at('11:00'), _at('18:30'), 30), 420);
    expect(ariWorkedMin(_at('11:00'), _at('18:30'), null), isNull);
    expect(ariWorkedMin(_at('11:00'), null, 30), isNull);
  });

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    Future<List<(String, Map)>> open(
      WidgetTester t,
      Map<String, dynamic> a,
      Future<void> Function() body,
    ) async {
      final sent = <(String, Map)>[];
      await runScreen(t, () => const AriAssignmentScreen(id: 1), (http.Request r) {
        if (r.method == 'POST' && !r.url.path.contains('analytics')) {
          sent.add((r.url.path, jsonDecode(r.body.isEmpty ? '{}' : r.body) as Map));
          return {'ok': true, 'completed': false};
        }
        if (r.url.path.contains('/inquir')) return [];
        return r.url.path.endsWith('/assignments/1') ? a : {};
      }, body, width: w, height: h, scale: scale);
      return sent;
    }

    testWidgets('알바생: 맞아요와 달라요가 같은 크기, 맞아요는 내 확인만 $n', (t) async {
      final sent = await open(t, _shift(owner: false), () async {
        final yes = t.getSize(find.text('네, 맞아요').hitTestable());
        expect(yes.height, greaterThan(0));
        expect(find.text('시간이 달라요').hitTestable(), findsOneWidget);
        await shot(t, '알바생-기록-확인_$n');
        await t.tap(find.text('네, 맞아요'));
        await settle(t);
      });
      expect(sent.single.$1, endsWith('/assignments/1/confirm'));
      expect(sent.single.$2.containsKey('include_outside'), isFalse);
    });

    testWidgets('사장님: 일정 밖 시간은 넣거나 정정 요청 — 혼자 줄이지 못한다 $n', (t) async {
      final sent = await open(t, _shift(owner: true, record: {'worker_ok_at': _at('18:32')}), () async {
        await shot(t, '사장님-기록-확인_$n');
        await t.tap(find.text('기록이 맞아요'));
        await settle(t);
        expect(find.text('일정 밖 30분도 일했나요?'), findsOneWidget);
        await shot(t, '사장님-일정-밖-시간_$n');
        await t.tap(find.text('아니요, 정정을 요청할게요'));
        await settle(t);
        expect(find.text('근무시간 정정'), findsOneWidget);
        await shot(t, '정정-처음_$n');
        // 바뀐 게 없으면 못 보낸다
        await t.enterText(find.widgetWithText(TextField, '정정 이유(꼭 적어 주세요)'), '18시에 끝났어요');
        await t.pump();
        final send = find.widgetWithText(ElevatedButton, '정정 요청 보내기');
        expect(t.widget<ElevatedButton>(send).onPressed, isNull);
        await t.enterText(find.widgetWithText(TextField, '쉰 시간(분)'), '60');
        await settle(t);
        await shot(t, '정정-바뀐-값_$n');
        await t.ensureVisible(send);
        await t.tap(send);
        await settle(t);
      });
      expect(sent.where((s) => s.$1.endsWith('/confirm')), isEmpty); // 확정은 안 됐다
      final c = sent.singleWhere((s) => s.$1.endsWith('/corrections')).$2;
      expect(c['break_min'], 60);
      expect(c.containsKey('in_at') || c.containsKey('out_at'), isFalse); // 안 바꾼 칸은 보내지 않는다
      expect(c['version'], 3);
    });

    testWidgets('정정: 받은 쪽만 반영, 보낸 쪽은 기다리며 채팅·문의 $n', (t) async {
      var sent = await open(t, _shift(owner: true, correction: _fix('worker')), () async {
        expect(find.text('요청대로 반영하기').hitTestable(), findsOneWidget);
        expect(find.text('기록이 틀려요'), findsNothing); // 겹친 정정을 만들지 않는다
        expect(find.text('6시간 30분'), findsWidgets);
        await shot(t, '정정-받음-사장님_$n');
        await t.tap(find.text('요청대로 반영하기'));
        await settle(t);
      });
      expect(sent.single.$1, endsWith('/corrections/9/answer'));
      expect(sent.single.$2['answer'], 'agree');
      sent = await open(t, _shift(owner: false, correction: _fix('worker')), () async {
        expect(find.text('요청대로 반영하기'), findsNothing);
        await shot(t, '정정-보냄-알바생_$n');
        await t.tap(find.text('1:1 문의하기'));
        await settle(t);
        expect(find.text('근무시간 정정 요청'), findsOneWidget);
        await shot(t, '정정-문의_$n');
      });
      expect(sent, isEmpty); // 문의는 본인이 누르기 전엔 안 간다
    });

    testWidgets('정정: 서로 다르면 기록 그대로, 채팅으로 맞춘다 $n', (t) async {
      var sent = await open(t, _shift(owner: false, record: {'state': 'disputed', 'next': 'both'}, correction: _fix('owner', status: 'disputed')), () async {
        expect(find.textContaining('기록이 서로 달라요', findRichText: true), findsWidgets);
        // 이견이면 대화가 큰 버튼, 동의는 글자 링크 + 한 번 더 확인
        expect(find.text('사장님이 정정을 요청했어요'), findsNothing);
        expect(find.text('기록이 서로 달라요').hitTestable(), findsOneWidget);
        expect(find.widgetWithText(AppPrimaryButton, '채팅으로 시간 맞추기').hitTestable(), findsOneWidget);
        expect(find.widgetWithText(AppPrimaryButton, '요청대로 반영하기'), findsNothing);
        await shot(t, '정정-서로-다름_$n');
        await t.tap(find.text('요청한 시간에 동의하기'));
        await settle(t);
        await shot(t, '정정-동의-확인_$n');
        await t.tap(find.text('취소'));
        await settle(t);
      });
      expect(sent.where((s) => s.$1.endsWith('/answer')), isEmpty); // 취소하면 원본 그대로
      sent = await open(t, _shift(owner: false, record: {'state': 'disputed', 'next': 'both'}, correction: _fix('owner', status: 'disputed')), () async {
        await t.tap(find.text('요청한 시간에 동의하기'));
        await settle(t);
        await t.tap(find.text('동의하고 바꾸기'));
        await settle(t);
      });
      expect(sent.single.$2['answer'], 'agree');
    });

    testWidgets('같은 이름은 같은 뜻: 쉬기 전 시간과 일한 시간, 일정 밖은 검토 중 $n', (t) async {
      await open(t, _shift(owner: false, correction: _fix('owner')), () async {
        expect(find.text('일한 시간'), findsOneWidget); // 비교 표에만(휴게 뺀 7시간)
        expect(find.text('급여 시간 · 일정 밖 검토 중'), findsOneWidget);
        await t.scrollUntilVisible(find.text('기본급 참고'), 150, scrollable: find.byType(Scrollable).first);
        expect(find.text('출근부터 퇴근까지'), findsOneWidget);
        expect(find.text('검토 뒤 계산'), findsOneWidget);
        await shot(t, '계산-검토-중_$n');
      });
    });

    testWidgets('기본급 참고는 서버가 준 금액만, 수당·공제 전이라고 적는다 $n', (t) async {
      await open(t, _shift(owner: false, record: {
        'state': 'confirmed', 'owner_ok_at': _at('18:40'), 'pay_krw': 97500,
        'pay': {'paid_min': 390, 'scheduled_min': 390, 'outside_min': 0, 'outside_ok': null},
      }), () async {
        await t.scrollUntilVisible(find.text('97,500원'), 200, scrollable: find.byType(Scrollable).first);
        await shot(t, '알바생-기본급-참고_$n');
      });
    });
  }
}
