// 알바생이 찾고 지원하고 돌아오는 길(개편 4묶음): 목록 실패, 상세의 지원·채팅, 지원 내역의 날짜와 할 일.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';
import 'package:iljujob/utils/home_job_search.dart';
import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

const _worker = {'userId': 8, 'userType': 'worker', 'accessToken': 'mock', 'job_list_scope': 'nationwide'};

Map<String, dynamic> _job(int id, String title, {int from = 15, int? to, Map<String, dynamic> more = const {}}) => {
  'id': id, 'client_id': 2, 'worker_id': 8, 'title': title, 'company': '모아기획', 'company_name': '모아기획',
  'category': '안내', 'pay': '15000', 'pay_type': '시급', 'location': '서울 송파구 잠실동',
  'start_date': dayAfter(from), 'end_date': dayAfter(to ?? from), 'start_time': '11:00', 'end_time': '18:00',
  'status': 'active', 'description': '팝업을 찾은 손님에게 입장 순서를 안내해요.',
  'created_at': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String(),
  ...more,
};

final _applied = [
  _job(1, '잠실 팝업 안내', to: 16, more: {'work_status': 'proposed', 'applied_at': '2026-12-24T03:00:00.000Z', 'client_replied': 1}),
  _job(2, '코엑스 전시 안내', from: 20, to: 21, more: {'work_status': 'accepted', 'is_confirmed': 1, 'applied_at': '2026-12-23T03:00:00.000Z'}),
  _job(3, '성수 행사 접수', from: 18, more: {'applied_at': DateTime.now().toUtc().toIso8601String()}),
];

void main() {
  setUpAll(loadAppFonts);

  testWidgets('작은 폰 큰 글씨: 두 번째 급여까지 보이고, 희망 업종 이유는 추천순에만', (t) async {
    await runScreen(t, () => const HomeMainScreen(), (r) {
      if (r.url.path.endsWith('/job/jobs')) {
        return [
          _job(1, '베이커리 포장과 진열', from: 5, more: {'category': '카페', 'lat': 37.52, 'lng': 127.1}),
          _job(2, '잠실 팝업 안내', from: 5, more: {'is_same_day_pay': 1, 'pay': '16000', 'lat': 37.525, 'lng': 127.1}),
          _job(3, '코엑스 전시 안내', from: 5, more: {'lat': 37.53, 'lng': 127.1}),
        ];
      }
      if (r.url.path.endsWith('/worker/profile')) return {'desired_work': '카페·바리스타'};
      if (r.url.path.endsWith('/me')) return {'success': true, 'assignments': []};
      return null;
    }, () async {
      expect(find.text('희망 업종 · 카페'), findsOneWidget);
      expect(find.text('첫 지원 가능'), findsNothing);
      // 앱에서는 아래 61이 하단 탭 자리
      expect(t.getBottomLeft(find.textContaining('16,000', findRichText: true)).dy, lessThan(640 - 61));
      await shot(t, '찾기-두-건_320');
      await t.tap(find.text('추천순'));
      await settle(t);
      await t.tap(find.textContaining('급여 높은 순', findRichText: true));
      await settle(t);
      expect(find.text(keepWords('베이커리 포장과 진열'), skipOffstage: false), findsOneWidget);
      expect(find.text('희망 업종 · 카페', skipOffstage: false), findsNothing);
    }, width: 320, height: 640, scale: 1.3, prefs: {
      'userId': 8, 'userType': 'worker', 'accessToken': 'mock', 'gender_hint_dismissed': true,
      'work_location': '{"lat":37.51,"lng":127.1,"label":"잠실동"}',
    });
  });

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('공고 목록 $n', (t) async {
      await runScreen(t, () => const HomeMainScreen(), (r) {
        if (r.url.path.endsWith('/job/jobs')) return [_job(1, '잠실 팝업 안내', from: 5, to: 6), _job(2, '성수 행사 접수', from: 5), _job(3, '코엑스 전시 안내', from: 12)];
        return null;
      }, () async {
        await settle(t);
        expect(find.text(keepWords('코엑스 전시 안내')), findsOneWidget);
        await shot(t, '찾기-목록_$n');
        await t.tap(find.text('근무일'));
        await settle(t);
        final day = find.text(DayFilter.date(DateTime.parse(dayAfter(5))).label);
        expect(find.descendant(of: find.ancestor(of: day, matching: find.byType(AppSheetTile)), matching: find.text('2개')),
            findsOneWidget); // 이틀 공고의 첫날 + 하루 공고
        await shot(t, '찾기-근무일_$n');
        await t.tap(day);
        await settle(t);
        expect(find.text(keepWords('코엑스 전시 안내')), findsNothing);
        await shot(t, '찾기-근무일-고름_$n');
      }, width: w, height: h, scale: scale, prefs: _worker);
    });

    testWidgets('목록을 못 불러오면 공고가 없다고 하지 않는다 $n', (t) async {
      var fail = true;
      await runScreen(t, () => const HomeMainScreen(), (r) {
        if (r.url.path.endsWith('/job/jobs')) return fail ? jsonReply({}, 500) : [_job(1, '잠실 팝업 안내')];
        return null;
      }, () async {
        await settle(t);
        expect(find.text('공고를 불러오지 못했어요'), findsOneWidget);
        expect(find.textContaining('아직 공고가 없어요'), findsNothing);
        await shot(t, '찾기-실패_$n');
        fail = false;
        await t.ensureVisible(find.text('다시 불러오기').last);
        await t.tap(find.text('다시 불러오기').last);
        await settle(t);
        expect(find.text(keepWords('잠실 팝업 안내')), findsWidgets);
      }, width: w, height: h, scale: scale, prefs: _worker);
    });

    testWidgets('여러 날 필수 공고는 보내기 전에 날짜를 확인하고 닫아도 지원하지 않는다 $n', (t) async {
      final job = Job.fromJson(_job(8, '행사 방문객 접수', to: 29, more: {
        'posting_dates': [dayAfter(15), dayAfter(22), dayAfter(29)],
        'attendance_rule': 'all',
      }));
      var sent = false;
      await runScreen(t, () => JobDetailScreen(job: job), (r) {
        if (r.url.path.endsWith('check-applied')) return {'applied': false};
        if (r.method == 'POST' && r.url.path.contains('apply')) sent = true;
        return null;
      }, () async {
        await settle(t);
        await t.tap(find.text('지원하기'));
        await settle(t);
        expect(find.text('지원 전 확인'), findsOneWidget);
        final dates = job.postingDays!.days.map((d) => '${d.month}/${d.day}(${'월화수목금토일'[d.weekday-1]})').join(', ');
        expect(find.descendant(
          of: find.byType(AppSheetFrame),
          matching: find.byWidgetPredicate((w) =>
            w is Text && w.data?.replaceAll('\u2060', '').replaceAll('\u00a0', ' ') == '$dates\n모든 날 근무 필수'),
        ), findsOneWidget);
        expect(find.text('지원 보내기').hitTestable(), findsOneWidget);
        await shot(t, '지원-세날모두필수-$n');
        await t.tap(find.byTooltip('보내지 않고 닫기'));
        await settle(t);
        expect(sent, isFalse);
        expect(find.text('지원하기'), findsOneWidget);
      }, width: w, height: h, scale: scale, prefs: _worker);
    });

    testWidgets('상세: 지원 전엔 지원하기, 지원한 뒤엔 채팅 열기 $n', (t) async {
      for (final applied in [false, true]) {
        await runScreen(t, () => JobDetailScreen(key: ValueKey(applied), job: Job.fromJson(_job(1, '잠실 팝업 안내', to: 16))), (r) {
          if (r.url.path.endsWith('check-applied')) return {'applied': applied};
          return null;
        }, () async {
          await settle(t);
          expect(find.text('지원하기'), applied ? findsNothing : findsOneWidget);
          expect(find.text('채팅 열기'), applied ? findsOneWidget : findsNothing);
          await shot(t, '상세-${applied ? '지원한-뒤' : '지원-전'}_$n');
        }, width: w, height: h, scale: scale, prefs: _worker);
      }
    });

    testWidgets('지원 내역: 답할 제안이 먼저, 여러 날은 확정이라 하지 않는다 $n', (t) async {
      await runScreen(t, () => MyAppliedJobsScreen(onGoHome: () {}), (r) {
        if (r.url.path.endsWith('/applications/my-jobs')) return _applied;
        if (r.url.path.endsWith('/bookmark/list')) return [];
        return null;
      }, () async {
        await settle(t);
        expect(find.textContaining(keepWords('확정한 날은')), findsOneWidget);
        await shot(t, '지원-내역_$n');
        await t.scrollUntilVisible(find.text('날짜별 확인'), 200, scrollable: find.byType(Scrollable).last);
        expect(find.text('확정'), findsNothing);
        await shot(t, '지원-내역-아래_$n');
      }, width: w, height: h, scale: scale, prefs: _worker);
    });

    testWidgets('지원 내역을 못 불러오면 없다고 하지 않는다 $n', (t) async {
      await runScreen(t, () => MyAppliedJobsScreen(onGoHome: () {}), (r) => jsonReply({}, 500), () async {
        await settle(t);
        expect(find.text('지원 내역을 못 불러왔어요'), findsOneWidget);
        expect(find.text('아직 지원한 알바가 없어요'), findsNothing);
        await shot(t, '지원-내역-실패_$n');
      }, width: w, height: h, scale: scale, prefs: _worker);
    });
  }
}
