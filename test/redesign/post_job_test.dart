// 공고 작성(개편 4묶음): 일할 날을 골라서, 인원을 같은 자리에서 정하고, 올리기 전에 확인한다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_parts.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

import 'support.dart';

Map<String, Object> _draft({int q = 3, String? start, String? end}) => {
  'userId': 8,
  'userType': 'client',
  'accessToken': 'mock',
  'post_job_draft_v1': jsonEncode({
    'q': q, 'title': '팝업 방문객 안내', 'category': '안내', 'majorCat': '행사·이벤트',
    'location': '서울 송파구 올림픽로 300', 'locationCity': '서울 송파구', 'lat': 37.51, 'lng': 127.1,
    'isShortTerm': true, 'startDate': start, 'endDate': end,
    'startTime': '11:00', 'endTime': '18:00', 'payType': '시급', 'pay': 15000, 'headcount': 2, 'rule': 'all',
  }),
};

Object? _withPass(http.Request r) => switch (r.url.path) {
  final p when p.endsWith('/pass/remain') => {'instant': 3, 'instant7': 0, 'urgent': 0},
  final p when p.contains('available-workers') || p.contains('workers/count') => {'count': 1},
  _ => _reply(r),
};

Object? _reply(http.Request r) {
  final p = r.url.path;
  if (p.endsWith('/job/posting-dates')) return {'postingDates': true};
  if (p.endsWith('/billing/summary')) return {'ok': true, 'free': {'used': 0, 'limit': 3}};
  if (p.contains('/client/profile')) return {'company_name': '모아기획', 'manager_name': '담당', 'phone': ''};
  if (p.contains('nearby-workers')) return {'count': 40, 'few': false};
  return {};
}

Future<void> _open(WidgetTester t) async {
  await t.tap(find.text('이어서 작성'));
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);

  test('반복 기간의 첫날과 끝날을 넘기지 않고 그 기간의 근무일만 센다', () {
    DateTime d(int n) => DateTime(2027, 1, n);
    final days = repeatDates(d(1), 2, ['일', '금']);
    expect(days, [d(1), d(3), d(8), d(10)]);
    expect(busiestWeek(days), 2);
    expect(repeatDates(d(2), 1, ['금']), [d(8)]);
    expect(repeatDates(d(2), 1, []), isEmpty);
    expect(busiestWeek([]), 0);
  });

  // 월말을 걸칠 수 있는 연속 이틀
  final d1 = DateTime.parse(dayAfter(15)), d2 = DateTime.parse(dayAfter(16));
  final days = '${shortDay(d1)}, ${shortDay(d2)}';

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    testWidgets('며칠을 고르고 인원을 정한다 ${w.toInt()}', (t) async {
      await runScreen(t, () => const PostJobForm(isRepost: false, existingJob: null), _reply, () async {
        await _open(t);
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsOneWidget);
        await shot(t, '날짜-처음_${w.toInt()}');
        for (final d in [dayAfter(15), dayAfter(16)]) {
          if (find.byKey(ValueKey('day-$d')).evaluate().isEmpty) {
            await t.ensureVisible(find.byTooltip('다음 달'));
            await t.tap(find.byTooltip('다음 달'));
            await t.pumpAndSettle();
          }
          await t.ensureVisible(find.byKey(ValueKey('day-$d')));
          await t.tap(find.byKey(ValueKey('day-$d')));
          await t.pumpAndSettle();
        }
        expect(find.text(days), findsOneWidget);
        await shot(t, '날짜-이틀_${w.toInt()}');
        await t.ensureVisible(find.byTooltip('한 명 늘리기'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('한 명 늘리기'));
        await t.pumpAndSettle();
        expect(find.text('3명', findRichText: true), findsOneWidget);
        await shot(t, '인원과-시간_${w.toInt()}');
      }, width: w, height: h, scale: scale, prefs: _draft());
    });

    testWidgets('올리기 전에 날짜와 인원을 확인한다 ${w.toInt()}', (t) async {
      await runScreen(t, () => const PostJobForm(isRepost: false, existingJob: null), _reply, () async {
        await _open(t);
                await t.tap(find.text('공개 방법 선택하기').last);
        await settle(t);
        expect(find.textContaining(keepWords(days)), findsOneWidget);
        expect(find.textContaining(keepWords('11:00 ~ 18:00 · 시급 15,000원')), findsOneWidget);
        await shot(t, '올리기-전_${w.toInt()}');
      }, width: w, height: h, scale: scale, prefs: _draft(q: 5, start: dayAfter(15), end: dayAfter(16)));
    });

    testWidgets('이용권이 있으면 고른 방법과 쓸 이용권이 첫 화면에 보이고 무료로 바꾸면 함께 바뀐다 ${w.toInt()}', (t) async {
      await runScreen(t, () => const PostJobForm(isRepost: false, existingJob: null), _withPass, () async {
        await _open(t);
        await t.tap(find.text('공개 방법 선택하기').last);
        await settle(t);
        bool seen(Finder f) => t.getRect(f).bottom <= t.getRect(find.text('3장 중 1장 사용')).top;
        expect(find.text('3장 중 1장 사용'), findsOneWidget);
        expect(find.text('이용권 1장으로 바로 공개'), findsOneWidget);
        expect(seen(find.text('이용권 3장')), isTrue); // 골라진 줄이 버튼 영역 위, 첫 화면 안
        expect(t.getTopLeft(find.text('이용권 3장')).dy, lessThan(t.getTopLeft(find.text('무료')).dy));
        await shot(t, '공개-이용권_${w.toInt()}');
        await t.ensureVisible(find.text('무료'));
        await t.pumpAndSettle();
        await t.tap(find.text('무료'));
        await settle(t);
        expect(find.text('무료'), findsOneWidget);
        expect(find.text('무료 공개 예약하기'), findsOneWidget);
        expect(find.text('3장 중 1장 사용'), findsNothing);
        await shot(t, '공개-무료로-바꿈_${w.toInt()}');
      }, width: w, height: h, scale: scale, prefs: _draft(q: 5, start: dayAfter(15), end: dayAfter(16)));
    });
  }
}
