// 상단 고정: 알바생 목록 순서(정렬·검색·조건·기간 종료)와 사장님 안내(20km·어림한 순위). 공고·업체는 모두 가상 예시다.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/widget/job_list_tile.dart';

import 'owner_home_applicants_test.dart' show ownerReply;
import 'support.dart';

String _iso(Duration fromNow) => DateTime.now().toUtc().add(fromNow).toIso8601String();

/// 고정 공고는 일부러 가장 멀고 싸고 오래됐다 — 맨 앞에 오면 고정 덕분이다
Map<String, dynamic> _post(int id, String title, double off, int pay, int hours, {Duration? pin, bool sameDay = false}) => {
  'id': id, 'client_id': id + 50, 'title': title, 'company': '업체$id', 'category': '행사 안내', 'location': '서울 송파구 잠실동',
  'lat': 37.51 + off, 'lng': 127.1, 'pay_type': '시급', 'pay': '$pay', 'start_time': '10:00', 'end_time': '17:00',
  'created_at': _iso(Duration(hours: -hours)), 'status': 'active', 'is_same_day_pay': sameDay ? 1 : 0,
  if (pin != null) 'pinned_until': _iso(pin),
};

final _rows = [
  _post(1, '팝업 안내', .007, 13000, 5, sameDay: true),
  _post(2, '전시 안내', .011, 15000, 3),
  _post(3, '끝난 고정', .030, 12000, 90, pin: const Duration(minutes: -1), sameDay: true),
  _post(4, '고정 행사', .035, 11000, 70, pin: const Duration(days: 1)),
];

Future<void> _worker(WidgetTester t, Future<void> Function() body) => runScreen(
  t, () => const HomeMainScreen(),
  (r) {
    final p = r.url.path;
    if (p.endsWith('/worker/profile')) return {};
    if (p.endsWith('/me')) return {'success': true, 'assignments': []};
    if (p.endsWith('/job/jobs')) return _rows;
    if (p.endsWith('/bookmark/list')) return [];
    return null;
  },
  body,
  prefs: const {
    'userId': 8, 'userType': 'worker', 'accessToken': 'mock', 'worker_first_home_nearby': true, 'gender_hint_dismissed': true,
    'work_location': '{"lat":37.51,"lng":127.1,"label":"잠실동"}',
  },
  width: 320, height: 640, scale: 1.3,
);

List<String> _titles(WidgetTester t) => t.widgetList<JobListTile>(find.byType(JobListTile)).map((x) => x.title).toList();

/// 줄바꿈 조절용 안 보이는 글자를 빼고 찾는다
Finder _says(String s) => find.byWidgetPredicate((w) =>
    w is Text && (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll(RegExp(r'[\u200b\u2060]'), '').contains(s));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await settle(t);
  await t.tap(f.first);
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('작은 화면: 어떤 정렬이든 고정이 먼저, 기간이 끝난 고정은 제자리, 정렬 창이 그걸 알려 준다', (t) async {
    await _worker(t, () async {
      var now = '추천순';
      expect(_titles(t).first, '고정 행사');
      for (final (sort, rest) in [
        ('거리순', ['팝업 안내', '전시 안내', '끝난 고정']),
        ('급여 높은 순', ['전시 안내', '팝업 안내', '끝난 고정']),
        ('최신순', ['전시 안내', '팝업 안내', '끝난 고정']),
        ('추천순', ['팝업 안내', '전시 안내', '끝난 고정']),
      ]) {
        await _tap(t, find.text(now));
        expect(_says('맨 위 고정 공고가 있으면 먼저 보여요').hitTestable(), findsOneWidget);
        if (now == '추천순') await shot(t, 'pin-정렬-320');
        await _tap(t, find.text(sort).last);
        // 큰 글씨 작은 화면은 보이는 줄만 만들어진다 — 만들어진 만큼 순서를 본다
        final want = ['고정 행사', ...rest], got = _titles(t);
        expect(got.length, greaterThan(1), reason: sort);
        expect(got, want.take(got.length), reason: sort);
        now = sort;
      }
    });
  });

  testWidgets('조건·검색에 안 맞는 고정 공고는 나오지 않고, 맞으면 먼저 나온다', (t) async {
    await _worker(t, () async {
      await _tap(t, find.text('당일지급'));
      expect(_titles(t), ['팝업 안내', '끝난 고정']);
      await _tap(t, find.text('당일지급'));
      expect(_titles(t).first, '고정 행사');
      Future<void> search(String q, int n) async {
        await _tap(t, find.byIcon(Icons.search_rounded));
        await t.enterText(find.byType(EditableText).first, q);
        await settle(t);
        await _tap(t, find.text('공고 $n개 보기'));
      }

      await search('전시', 1);
      expect(_titles(t), ['전시 안내']);
      await search('행사', 4); // 업종 '행사 안내'
      expect(_titles(t).first, '고정 행사');
    });
  });

  for (final (rank, about) in [(5, '약 5번째'), (6, '약 6번째'), (19, '약 19번째'), (1, '맨 위쪽')]) {
    testWidgets('사장님 노출 안내(작은 화면): $about · 고정은 20km', (t) async {
      await runScreen(
        t, () => ClientHomeScreen(api: AiApi(''), onOpenApplicants: () {}, onOpenWork: () {}),
        (r) {
          final p = r.url.path;
          if (p.endsWith('/job/my-exposure')) {
            return {'items': [for (final id in [1, 2, 3]) {'jobId': id, 'rank': rank, 'total': 20, 'nearbyWorkers': 120, 'live': true}]};
          }
          if (p.endsWith('/pass/remain')) return {'instant': 0, 'urgent': 1};
          return ownerReply(r);
        },
        () async {
          await _tap(t, find.text('내 공고'));
          await _tap(t, find.byTooltip('공고 관리'));
          expect(find.text(about), findsOneWidget);
          await _tap(t, find.text('주변 공고 중 내 순위'));
          expect(_says('내 공고는 $about에 보여요'), findsOneWidget);
          expect(_says('어림한 순위'), findsOneWidget);
          expect(_says('30km 안 활동 알바생'), findsOneWidget);
          expect(_says(kPinScopeLine), findsOneWidget);
          // 한 칸짜리 구간은 '4~4번째'가 아니라 '4번째'
          expect(_says('4~4번째'), findsNothing);
          expect(_says('20~20번째'), findsNothing);
          if (rank == 5) expect(find.text('4번째'), findsOneWidget);
          if (rank == 6) expect(find.text('4~5번째'), findsOneWidget);
          if (rank == 19) expect(find.text('20번째'), findsOneWidget);
          // 닫기 글자가 버튼 안에 다 들어간다
          final close = find.text('닫기');
          expect(t.renderObject<RenderParagraph>(find.descendant(of: close, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
          expect(t.getSize(close).width, lessThan(t.getSize(find.ancestor(of: close, matching: find.byType(OutlinedButton))).width - 24));
          await shot(t, 'pin-순위-$rank-320');
        },
        width: 320, height: 640, scale: 1.3,
      );
    });
  }

  for (final reserved in [false, true]) {
    testWidgets('이용권 쓰기 전 확인 창(${reserved ? '지금 공개' : '맨 위로 올리기'}): 고정 범위를 알리고, 취소하면 쓰지 않는다', (t) async {
      var applied = 0;
      final job = Job.fromJson({
        ..._post(77, '시험 공고', 0, 12000, 30), 'location_city': '서울', 'start_date': dayAfter(3), 'end_date': dayAfter(3),
        'expires_at': _iso(const Duration(days: 3)), 'is_paid': 0, if (reserved) 'publish_at': _iso(const Duration(hours: 5)),
      });
      late BuildContext ctx;
      await runScreen(
        t, () => Scaffold(body: Builder(builder: (c) { ctx = c; return const SizedBox(); })),
        (r) => r.url.path.contains('/subscription/') ? {'active': false} : null,
        () async {
          final done = runInstantPass(ctx, job, source: 'test', rank: 5, deps: InstantPassDeps(
            fetchJob: (_) async => job, fetchRank: (_) async => 5, isUnlimited: () async => false,
            apply: (_, __, ___, ____) async { applied++; return 200; },
          ));
          await settle(t);
          expect(_says(kPinScopeLine).hitTestable(), findsOneWidget);
          await shot(t, 'pin-확인-${reserved ? '지금공개' : '올리기'}-320');
          await _tap(t, find.text('취소'));
          expect((await done, applied), (false, 0));
        },
        width: 320, height: 640, scale: 1.3,
      );
    });
  }

  testWidgets('이용권 사기 화면(작은 화면)에도 결제 전에 고정 범위가 보인다', (t) async {
    await runScreen(
      t, () => const PlanHubScreen(passOnly: true, initialPick: 'pass'),
      (r) => r.url.path.endsWith('/billing/summary')
          ? {
              'ok': true,
              'free': {'used': 0, 'limit': 3},
              'passes': {'instant': 0},
              'forSale': {'passes': [{'id': 'instant_1', 'amount': 8900}]},
            }
          : {'active': false},
      () async {
        expect(_says(kPinScopeLine).hitTestable(), findsOneWidget);
        expect(find.text('8,900원 결제하기').hitTestable(), findsOneWidget);
        await shot(t, 'pin-이용권사기-320');
      },
      width: 320, height: 640, scale: 1.3,
    );
  });
}
