// 여러 현장·장단기 일정(개편 6묶음): 확인할 기록이 먼저, 금액에서 빠진 사람은 이름으로, 겹치는 날은 저장 전에,
// 같은 날 두 곳이면 두 근무 모두 보인다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/presentation/ari/my_work_section.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';

import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

class _Sites extends AriBoardService {
  final data = jsonDecode(File('test/fixtures/work_tab/four_sites.json').readAsStringSync()) as Map<String, dynamic>;
  final sent = <(String, Map?)>[];
  _Sites() {
    final sites = ['잠실 팝업', '성수 쇼룸', '코엑스 행사', '물류 창고'];
    for (final where in [data['/sites'], data['/board/week']]) {
      for (final (i, s) in ((where as Map)['sites'] as List).indexed) {
        s['name'] = sites[i];
      }
    }
    // 어제가 아니라 지난 근무: 퇴근을 안 찍은 사람은 이름으로 나와야 한다
    ((data['/attendance'] as Map)['shifts'] as List).add({
      'assignment_id': 9, 'staff_id': 4, 'worker_name': '예린', 'work_ymd': '2026-12-04', 'work_min': 0,
      'in_at': '2026-12-04T00:00:00Z', 'out_at': null, 'pay_status': 'pending', 'pay_krw': null, 'state': 'needs_check',
    });
  }

  @override
  Future<BoardJson> request(String method, String path, [BoardJson? body]) async {
    if (method != 'GET') sent.add(('$method $path', body));
    if (method == 'POST' && path == '/slots') return {'slot_id': 77};
    return (data[Uri.parse(path).path] as Map?)?.cast<String, dynamic>() ?? {};
  }
}

Map<String, dynamic> _work(int id, String shop, String start, String end, Map record, {int day = 0, String term = 'day', String? place}) => {
  'id': id, 'status': 'active', 'answer': 'yes', 'company_name': shop, 'term': term,
  'slot': {'work_date': dayAfter(day), 'start_time': start, 'end_time': end, 'place': place},
  'record': record,
};

void main() {
  setUpAll(loadAppFonts);

  test('겹침: 맞닿으면 아니고 밤샘은 다음 날까지', () {
    expect(hmOverlap('10:00', '18:00', '18:00', '21:00'), isFalse);
    expect(hmOverlap('10:00', '19:00', '18:40', '21:40'), isTrue);
    expect(hmOverlap('22:00', '06:00', '23:00', '01:00'), isTrue);
    // 월 22~화 06 ↔ 화 05~09
    expect(hmOverlap('05:00', '09:00', '22:00', '06:00', dayOffset: -1), isTrue);
    expect(hmOverlap('22:00', '06:00', '05:00', '09:00', dayOffset: 1), isTrue);
    expect(hmOverlap('06:00', '09:00', '22:00', '06:00', dayOffset: -1), isFalse);
    expect(hmOverlap('09:00', '18:00', '09:00', '18:00', dayOffset: 1), isFalse);
  });
  test('두 근무 사이 시간', () {
    Map s(String a, String b) => {'work_date': '2027-01-16', 'start_time': a, 'end_time': b};
    expect(shiftGap(s('10:00', '18:00'), s('18:40', '21:40')), 40);
    expect(shiftGap(s('11:00', '19:00'), s('18:40', '21:40')), -20);
    expect(shiftGap(s('18:40', '21:40'), s('10:00', '18:00')), isNull);
  });

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    Future<_Sites> owner(WidgetTester t, int tab, Future<void> Function() body) async {
      final api = _Sites();
      await runScreen(t, () => Scaffold(body: WorkTab(service: api, date: DateTime(2026, 12, 7), initialTab: tab)), (_) => {}, body,
          width: w, height: h, scale: scale, prefs: {'userId': 8, 'userType': 'client', 'work_tab_intro_v1': true});
      return api;
    }

    testWidgets('사장님 출퇴근: 기록 없는 사람이 먼저, 현장 이름과 함께 $n', (t) async {
      await owner(t, 2, () async {
        await shot(t, '사장님-출퇴근_$n');
        final check = find.textContaining('확인할 기록 1건').first;
        await t.scrollUntilVisible(check, 100, scrollable: find.byType(Scrollable).last);
        expect(find.textContaining('성수 쇼룸 · 10:00', skipOffstage: false), findsWidgets);
      });
    });

    testWidgets('사장님 근무표: 오늘 기록 확인이 빈자리보다 먼저 $n', (t) async {
      await owner(t, 0, () async {
        await shot(t, '사장님-근무표_$n');
        final a = t.getTopLeft(find.byKey(const ValueKey('work-missing-strip'))).dx;
        expect(a, lessThan(t.getTopLeft(find.byKey(const ValueKey('work-vacant-strip'))).dx));
      });
    });

    testWidgets('사장님 급여: 전체 현장이라고 적고, 빠진 사람은 이름과 날짜로 $n', (t) async {
      await owner(t, 4, () async {
        expect(find.textContaining('전체 현장 4곳'), findsOneWidget);
        await shot(t, '사장님-급여_$n');
        await t.scrollUntilVisible(find.textContaining('예린 · 12/4'), 200, scrollable: find.byType(Scrollable).last);
        expect(find.text('퇴근 기록 없음'), findsWidgets);
        await shot(t, '사장님-급여-빠진-기록_$n');
      });
    });

    testWidgets('사장님 근무 넣기: 겹치는 날을 저장 전에 알리고 그날만 뺀다 $n', (t) async {
      final api = await owner(t, 0, () async {
        await t.tap(find.byIcon(Icons.add_rounded));
        await settle(t);
        await t.tap(find.text('근무 넣기'));
        await settle(t);
        await t.tap(find.text('1일 넣기'));
        await settle(t);
        expect(find.text('12월 7일에 근무가 겹쳐요'), findsOneWidget);
        expect(find.textContaining(keepWords('잠실 팝업 09:00–13:00')), findsOneWidget);
        await shot(t, '사장님-시간-겹침_$n');
        await t.tap(find.text('시간 다시 고르기'));
        await settle(t);
        // 8일을 더 고르면 겹치는 7일만 빼고 넣을 수 있다
        await t.drag(find.byType(ListView).last, const Offset(0, -250));
        await settle(t);
        await t.tap(find.text('날짜'));
        await settle(t);
        await t.tap(find.text('8').last);
        await t.tap(find.text('OK'));
        await settle(t);
        await t.tap(find.text('2일 넣기'));
        await settle(t);
        await shot(t, '사장님-겹치는-날-빼기_$n');
        await t.tap(find.text('겹치는 날 빼고 1일 넣기'));
        await settle(t);
      });
      final posts = api.sent.where((s) => s.$1 == 'POST /slots').toList();
      expect(posts.single.$2!['work_date'], '2026-12-08');
    });

    testWidgets('전날 밤샘이 새 근무 아침까지 이어지면 겹침으로 알리고, 매주 반복은 고정 근무 $n', (t) async {
      final api = _Sites();
      final days = (((api.data['/board/week'] as Map)['people'] as List).first as Map)['days'] as List;
      final slot = Map<String, dynamic>.from((days[0] as List).first as Map);
      days[0] = [];
      days[6] = [{...slot, 'start': '22:00', 'end': '10:00', 'schedule_id': 5}]; // 시험 응답은 어느 주를 물어도 같다
      Future<void> at(int tab, Future<void> Function() body) =>
          runScreen(t, () => Scaffold(body: WorkTab(service: api, date: DateTime(2026, 12, 7), initialTab: tab)), (_) => {}, body,
              width: w, height: h, scale: scale, prefs: {'userId': 8, 'userType': 'client', 'work_tab_intro_v1': true});
      await at(0, () async {
        await t.tap(find.byIcon(Icons.add_rounded));
        await settle(t);
        await t.tap(find.text('근무 넣기').last);
        await settle(t);
        await t.tap(find.text('민지').last);
        await settle(t);
        await t.tap(find.text('1일 넣기'));
        await settle(t);
        expect(find.text('12월 7일에 근무가 겹쳐요'), findsOneWidget);
        expect(find.textContaining(keepWords('12월 6일 잠실 팝업 22:00–10:00')), findsOneWidget);
        await shot(t, '사장님-전날-밤샘-겹침_$n');
      });
      expect(api.sent.where((s) => s.$1 == 'POST /slots'), isEmpty);
      await at(3, () async {
        expect(find.text('이번 주 고정 근무 1'), findsOneWidget);
        await shot(t, '사장님-직원-고정-근무_$n');
      });
    });

    testWidgets('알바생: 앞 근무 중에도 오늘 다른 현장이 보이고, 퇴근하면 다음 현장 카드로 $n', (t) async {
      final done = {'state': 'waiting', 'in_at': '${dayAfter(0)}T00:00:00Z', 'out_at': '${dayAfter(0)}T01:00:00Z', 'break_min': 0, 'work_min': 60};
      final working = {'state': 'working', 'in_at': '${dayAfter(0)}T00:00:00Z', 'out_at': null};
      Future<void> show(Map first, Future<void> Function() body) {
        final rows = [
          _work(1, '모아기획 성수 쇼룸', '00:01', '12:00', first, term: 'fixed', place: '성수역 3번 출구'),
          _work(2, '한빛 잠실 팝업', '12:40', '23:59', {'state': 'before'}, place: '잠실역 2번 출구'),
        ];
        return runScreen(t, () => Scaffold(body: SafeArea(child: ListView(children: [
          MyWorkSection(assignments: rows, week: const {}, onChanged: () async {}, loadMonth: (_) async => {'assignments': rows}),
        ]))), (r) => r.url.path.contains('chat') ? {'id': 55, 'chat_room_id': 55} : {}, body,
            width: w, height: h, scale: scale, prefs: {'userId': 3, 'userType': 'worker'});
      }

      await show(working, () async {
        expect(find.text('퇴근했어요'), findsOneWidget);
        await t.scrollUntilVisible(find.text('늦을 것 같아요'), 150, scrollable: find.byType(Scrollable).first);
        expect(find.textContaining('앞 근무 끝나고 40분 뒤'), findsOneWidget);
        await shot(t, '알바생-두-현장-근무중_$n');
      });
      await show(done, () async {
        expect(find.textContaining('한빛 잠실 팝업'), findsWidgets);
        expect(find.text('오늘 다른 근무'), findsNothing); // 끝난 앞 근무는 다시 카드로 안 나온다
        await shot(t, '알바생-두-현장-퇴근-뒤_$n');
      });
    });

    testWidgets('알바생: 가게별 시간과 아직 안 더한 근무 $n', (t) async {
      if (int.parse(dayAfter(0).substring(8)) < 3) return; // 월초엔 지난 근무가 지난달이라 표가 비어 확인하지 않는다
      final rows = [
        _work(1, '모아기획 성수 쇼룸', '10:00', '18:00', {'state': 'confirmed', 'in_at': '${dayAfter(-2)}T01:00:00Z', 'out_at': '${dayAfter(-2)}T09:00:00Z', 'break_min': 30, 'work_min': 450, 'pay_krw': 105000}, day: -2, term: 'fixed'),
        _work(2, '한빛 잠실 팝업', '14:00', '18:00', {'state': 'needs_check', 'in_at': '${dayAfter(-1)}T05:00:00Z', 'out_at': null}, day: -1),
      ];
      await runScreen(t, () => Scaffold(body: SafeArea(child: ListView(children: [
        MyWorkSection(assignments: rows, week: const {}, onChanged: () async {}, loadMonth: (_) async => {'assignments': rows}, view: 'pay'),
      ]))), (_) => {}, () async {
        expect(find.text('105,000원'), findsOneWidget);
        expect(find.text('아직 더하지 않은 1건'), findsOneWidget);
        await shot(t, '알바생-가게별_$n');
      }, width: w, height: h, scale: scale, prefs: {'userId': 3, 'userType': 'worker'});
    });

    testWidgets('어제 퇴근 누락 + 오늘 두 현장: 오늘 퇴근 버튼과 다음 현장이 남는다 $n', (t) async {
      String at(int day, String hm) => DateTime.parse('${dayAfter(day)}T$hm:00+09:00').toUtc().toIso8601String();
      final rows = [
        _work(1, '한빛 잠실 팝업', '10:00', '18:00', {'state': 'needs_check', 'in_at': at(-1, '10:00')}, day: -1),
        _work(2, '모아기획 성수 쇼룸', '00:00', '18:00', {'state': 'working', 'in_at': at(0, '00:00')}, term: 'fixed'),
        _work(3, '한빛 잠실 팝업', '18:40', '22:40', {'state': 'before'}),
      ];
      await runScreen(t, () => Scaffold(body: ListView(children: [
        MyWorkSection(assignments: rows, week: const {}, onChanged: () async {}, loadMonth: (_) async => {'assignments': rows}),
      ])), (_) => {}, () async {
        expect(find.text('퇴근했어요'), findsOneWidget);
        await shot(t, '알바생-어제-누락과-두-현장_$n');
        await t.scrollUntilVisible(find.text('오늘 다른 근무'), 100, scrollable: find.byType(Scrollable).first);
        await t.scrollUntilVisible(find.textContaining(keepWords('퇴근이 비었어요')), 100, scrollable: find.byType(Scrollable).first);
        await shot(t, '알바생-어제-누락-할-일_$n');
      }, width: w, height: h, scale: scale, prefs: {'userId': 77, 'userType': 'worker'});
    });
  }

}
