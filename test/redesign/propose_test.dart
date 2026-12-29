// 근무 제안(개편 3묶음): 날짜 하나씩 고르기 → 보낼 조건 확인 → 보내기
import 'dart:convert';
import 'package:iljujob/data/models/job.dart' show PostingDays;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:intl/intl.dart';

import 'support.dart';

String ko(String d) => DateFormat('M월 d일(E)', 'ko_KR').format(DateTime.parse(d));

void main() {
  setUpAll(loadAppFonts);
  final d1 = dayAfter(22), d2 = dayAfter(23), d3 = dayAfter(24);

  Future<void> open(WidgetTester t, Future<void> Function() body, {
    String? end, PostingDays? posted, Map<String, String> taken = const {}, String pay = '시급', int wage = 14000,
    double w = 390, double h = 844, double scale = 1, Reply? reply, VoidCallback? done,
  }) => runScreen(t, () => Builder(builder: (c) => Scaffold(
    body: TextButton(
      onPressed: () => showModalBottomSheet<void>(
        context: c, isScrollControlled: true, useSafeArea: true,
        builder: (_) => ProposeWorkConfirmationSheet(
          chatRoomId: 1, jobId: 7, workerId: 5, workerName: '윤하늘', jobLocation: '잠실역 2번 출구 앞 안내대',
          defaultWage: wage, payType: pay, defaultDate: d1, defaultEndDate: end, takenDates: taken, postingDays: posted,
          defaultStartTime: '18:40', defaultEndTime: '21:40', onPropose: (_) => done?.call(),
        ),
      ),
      child: const Text('열기'),
    ),
  )), reply ?? (_) => {}, () async {
    await t.tap(find.text('열기'));
    await settle(t);
    await body();
  }, width: w, height: h, scale: scale);

  AppPrimaryButton main_(WidgetTester t) => t.widget(find.byType(AppPrimaryButton).last);

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    testWidgets('여러 날 공고 ${w.toInt()}: 고른 날만, 확인한 뒤 보낸다', (t) async {
      Map<String, dynamic>? sent;
      var ok = 0, tries = 0;
      await open(t, () async {
        // 공고 날짜는 지원자가 된다고 한 날이 아니다 — 미리 고르지 않는다
        expect(main_(t).onPressed, isNull);
        expect(find.text('확정'), findsOneWidget); // 이미 잡힌 날은 다시 못 고른다
        await shot(t, '제안-날짜고르기-${w.toInt()}');
        await t.tap(find.text(ko(d1)));
        await t.tap(find.text(ko(d2)));
        await settle(t);
        await t.tap(find.text(ko(d1)));
        await settle(t);
        await t.tap(find.text('보낼 조건 확인'));
        await settle(t);
        expect(sent, isNull);
        expect(find.textContaining('윤하늘님에게 보낼까요'), findsOneWidget);
        expect(find.text(ko(d2)), findsOneWidget);
        expect(find.textContaining(ko(d3)), findsNothing);
        await shot(t, '제안-조건확인-${w.toInt()}');
        await t.tap(find.text('1일 제안 보내기'));
        await settle(t);
        // 실패하면 보냈다고 하지 않고, 고른 것도 남는다
        expect(ok, 0);
        expect(find.textContaining('다시'), findsWidgets);
        await t.tap(find.text('1일 제안 보내기'));
        await settle(t);
        expect(ok, 1);
        expect(sent!['workDate'], d2);
        expect(sent!.containsKey('workDates'), isFalse);
        expect(sent!['hourlyWage'], 14000);
      }, end: d3, taken: {d3: '확정'}, w: w, h: h, scale: scale, done: () => ok++, reply: (r) {
        if (r.url.path != '/api/work-confirmation') return {};
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return tries++ == 0 ? jsonReply({}, 500) : jsonReply({'confirmId': 1}, 201);
      });
    });
  }

  testWidgets('떨어진 날짜 공고는 두 날만 제안할 수 있고 처음엔 선택하지 않는다', (t) async {
    final posted = PostingDays.fromJson({
      'posting_dates': [d1, d3],
      'attendance_rule': 'any',
    });
    Map<String, dynamic>? sent;
    await open(t, () async {
      expect(main_(t).onPressed, isNull);
      expect(find.text(ko(d2)), findsNothing);
      expect(find.text('공고에 없는 날 고르기'), findsNothing);
      expect(find.textContaining(keepWords('하루만도 가능')), findsOneWidget);
      await t.tap(find.text(ko(d1)));
      await t.tap(find.text(ko(d3)));
      await settle(t);
      await shot(t, '제안-떨어진근무일');
      await t.tap(find.text('보낼 조건 확인'));
      await settle(t);
      expect(sent, isNull);
      await t.tap(find.text('2일 제안 보내기'));
      await settle(t);
      expect(sent!['workDates'], [d1, d3]);
    }, end: d3, posted: posted, reply: (r) {
      if (r.url.path != '/api/work-confirmation') return {};
      sent = jsonDecode(r.body) as Map<String, dynamic>;
      return jsonReply({'confirmId': 1}, 201);
    });
  });

  testWidgets('이틀 함께, 조건 수정하기로 돌아가도 고른 날이 남는다', (t) async {
    Map<String, dynamic>? sent;
    await open(t, () async {
      await t.tap(find.text(ko(d1)));
      await t.tap(find.text(ko(d2)));
      await settle(t);
      await t.tap(find.text('보낼 조건 확인'));
      await settle(t);
      expect(find.textContaining('2일 합계 84,000원'), findsOneWidget);
      await shot(t, '제안-조건확인-이틀-390');
      await t.tap(find.text('조건 수정하기'));
      await settle(t);
      expect(t.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).map((c) => c.value), [true, true, false]);
      await t.tap(find.text('보낼 조건 확인'));
      await settle(t);
      await t.tap(find.text('2일 제안 보내기'));
      await settle(t);
      expect(sent!['workDates'], [d1, d2]);
    }, end: d3, reply: (r) {
      if (r.url.path != '/api/work-confirmation') return {};
      sent = jsonDecode(r.body) as Map<String, dynamic>;
      return jsonReply({'confirmId': 1}, 201);
    });
  });

  testWidgets('하루 공고는 그날이 골라져 있다', (t) async {
    await open(t, () async {
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text(ko(d1)), findsOneWidget);
      expect(main_(t).onPressed, isNotNull);
      await shot(t, '제안-하루-390');
    }, end: d1);
  });
}
