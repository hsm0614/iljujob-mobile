// 개편 2차(#2265) 알바생 내 근무: 출퇴근·근무표·급여를 바로 오가고, 기록을 보고 돌아와도 보던 자리 그대로. 가상 예시.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/ari/my_work_section.dart' show myWorkNow;
import 'package:iljujob/presentation/ari/worker_work_tab.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

import 'support.dart';

String at(int day, String hm) => DateTime.parse('${dayAfter(day)}T$hm:00+09:00').toUtc().toIso8601String();
Map<String, dynamic> work(int id, String shop, int day, String start, String end, Map record, {bool fixed = false}) => {
  'id': id, 'status': 'active', 'answer': 'yes', 'company_name': shop, 'term': fixed ? 'fixed' : 'day',
  if (fixed) 'schedule': {'weekdays': '1,3,5', 'start_time': start, 'end_time': end, 'starts_on': '2026-11-02'},
  'slot': {'work_date': dayAfter(day), 'start_time': start, 'end_time': end, 'place': '성수역 3번 출구'}, 'record': record,
};
Map ok(int day, String a, String b, int min, [int? pay]) =>
    {'state': 'confirmed', 'in_at': at(day, a), 'out_at': at(day, b), 'break_min': 0, 'work_min': min, 'pay_krw': pay};

final _inMonth = int.parse(dayAfter(0).substring(8)) >= 8;
List<Map<String, dynamic>> rows() => [
  work(1, '모아기획 성수 쇼룸', -7, '10:00', '18:00', ok(-7, '10:00', '18:00', 480, 120000), fixed: true),
  work(2, '모아기획 성수 쇼룸', -5, '10:00', '18:00', ok(-5, '10:00', '18:00', 480), fixed: true), // 시급 확인 전
  work(3, '한빛 물류', -4, '22:00', '06:00', {'state': 'confirmed', 'in_at': at(-4, '22:00'), 'out_at': at(-3, '06:00'), 'break_min': 30, 'work_min': 450, 'pay_krw': 135000}),
  work(4, '한빛 잠실 팝업', -3, '10:00', '15:00', {'state': 'disputed', 'in_at': at(-3, '10:00'), 'out_at': at(-3, '15:00'), 'work_min': 300, 'pay_krw': 75000}),
  work(5, '한빛 잠실 팝업', -2, '10:00', '15:00', {'state': 'waiting', 'in_at': at(-2, '10:00'), 'out_at': at(-2, '15:00'), 'break_min': 0, 'work_min': 300}),
  work(6, '한빛 잠실 팝업', -1, '10:00', '18:00', {'state': 'needs_check', 'in_at': at(-1, '10:00'), 'out_at': null}),
  work(7, '모아기획 성수 쇼룸', 0, '10:00', '18:00', {'state': 'working', 'in_at': at(0, '10:00'), 'out_at': null}, fixed: true),
  work(8, '한빛 잠실 팝업', 0, '18:40', '23:59', {'state': 'before'}),
  work(9, '한빛 물류', 3, '22:00', '06:00', {'state': 'before'}),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  setUp(() => myWorkNow = () => DateTime.parse(at(0, '14:20')));
  tearDown(() => myWorkNow = DateTime.now);
  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    testWidgets('출퇴근·근무표·급여를 오가고 기록에서 돌아와도 자리가 남는다 $n', (t) async {
      final data = rows();
      await runScreen(t, () => const WorkerWorkTab(), (r) => r.url.path.endsWith('/ari/me') ? {'assignments': data, 'week': {}, 'streak': {}} : null, () async {
        await settle(t);
        final list = find.byWidgetPredicate((x) => x is Scrollable && x.axisDirection == AxisDirection.down).first;
        double y() => t.state<ScrollableState>(list).position.pixels;
        expect(find.text('퇴근했어요'), findsOneWidget);
        expect(find.textContaining('4시간 20분', findRichText: true), findsOneWidget);
        expect(find.textContaining('퇴근까지 3시간 40분'), findsOneWidget);
        await shot(t, '출퇴근_$n');
        await t.scrollUntilVisible(find.textContaining(keepWords('퇴근이 비었어요')), 120, scrollable: list);
        expect(find.text('오늘 다른 근무'), findsWidgets);
        await shot(t, '출퇴근-할-일_$n');
        final kept = y();
        expect(find.textContaining('근무 달력'), findsNothing); // 같은 근무를 달력에 또 늘어놓지 않는다

        await t.tap(find.text('근무표'));
        await settle(t);
        expect(find.text('퇴근했어요'), findsNothing);
        expect(find.textContaining('근무 달력'), findsOneWidget);
        await shot(t, '근무표_$n');
        await t.scrollUntilVisible(find.text('다가오는 근무'), 120, scrollable: list);
        await settle(t);
        expect(find.textContaining('22:00–다음 날 06:00'), findsWidgets);
        await shot(t, '근무표-아래_$n');
        expect(find.textContaining('내가 남긴 근무 기록 보기', findRichText: true, skipOffstage: false), findsOneWidget);

        await t.tap(find.text('급여'));
        await settle(t);
        await shot(t, '급여_$n');
        if (_inMonth) {
          expect(find.text('255,000원'), findsOneWidget); // 고치는 중인 75,000원과 확인 전은 더하지 않는다
          await t.scrollUntilVisible(find.textContaining(keepWords('눌러서 퇴근 시간을 적어 주세요')), 120, scrollable: list);
          for (final why in ['시급이 정해지지 않아 금액은 뺐어요', '시간을 고치는 중이에요', '사장님 확인 중이에요']) {
            expect(find.textContaining(keepWords(why)), findsOneWidget);
          }
          expect(find.text('시간 확정'), findsOneWidget);
          await settle(t);
          await shot(t, '급여-뺀-근무_$n');
          final before = y();
          await t.tap(find.textContaining(keepWords('눌러서 퇴근 시간을 적어 주세요')));
          await settle(t);
          expect(find.byType(AriAssignmentScreen), findsOneWidget);
          Navigator.of(t.element(find.byType(AriAssignmentScreen))).pop();
          await settle(t);
          expect(find.textContaining(keepWords('눌러서 퇴근 시간을 적어 주세요')), findsOneWidget);
          expect(y(), closeTo(before, 3));
        }
        await t.tap(find.text('출퇴근'));
        await settle(t);
        expect(y(), closeTo(kept, 1));
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker', 'accessToken': 'mock'});
    });

    testWidgets('같은 날 여러 현장과 근무시간 변경 확인 $n', (t) async {
      final data = rows();
      data[7]['contract_change_id'] = 41;
      await runScreen(t, () => const WorkerWorkTab(), (r) => r.url.path.endsWith('/ari/me') ? {'assignments': data} : null, () async {
        await settle(t);
        await t.tap(find.text('근무표'));
        await settle(t);
        expect(find.textContaining('서명 전엔 기존 시간대로 일해요'), findsOneWidget);
        expect(find.text('확인하기'), findsOneWidget);
        await shot(t, '시간-변경-확인_$n');
        await t.tap(find.byTooltip('다음 주'));
        await settle(t);
        expect(find.textContaining('서명 전엔 기존 시간대로 일해요'), findsNothing);
        await t.tap(find.text('오늘'));
        await settle(t);
        expect(find.textContaining('서명 전엔 기존 시간대로 일해요'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker', 'accessToken': 'mock'});
    });

    testWidgets('첫 조회 실패를 빈 일정으로 바꾸지 않고 다시 시도한다 $n', (t) async {
      var offline = true;
      await runScreen(t, () => const WorkerWorkTab(), (r) {
        if (!r.url.path.endsWith('/ari/me')) return null;
        if (offline) return jsonReply({}, 503);
        return {'assignments': rows()};
      }, () async {
        await settle(t);
        expect(find.text('근무를 불러오지 못했어요.'), findsOneWidget);
        expect(find.text('퇴근했어요'), findsNothing);
        offline = false;
        await t.tap(find.text('다시 시도'));
        await settle(t);
        expect(find.text('퇴근했어요'), findsOneWidget);
        offline = true;
        await t.tap(find.byTooltip('새로고침'));
        await settle(t);
        expect(find.textContaining('이전 근무'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker', 'accessToken': 'mock'});
    });

    testWidgets('오늘 근무가 없는 날 $n', (t) async {
      await runScreen(t, () => const WorkerWorkTab(key: ValueKey('rest')), (r) => r.url.path.endsWith('/ari/me') ? {'assignments': [rows()[8]], 'week': {}, 'streak': {}} : null, () async {
        await settle(t);
        expect(find.text('오늘은 근무가 없어요'), findsOneWidget);
        await shot(t, '출퇴근-쉬는-날_$n');
      }, width: w, height: h, scale: sc, prefs: {'userId': 3, 'userType': 'worker', 'accessToken': 'mock'});
    });
  }
}
