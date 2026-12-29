// 지금 공개·맨 위로 올리기 결제→적용: 공고 상태로 무엇을 할지 고르는 규칙.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart' show JobApplicantGroup, pickEmptyJobId;
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_screen.dart' show canAutoApplyPendingJob;
import 'package:shared_preferences/shared_preferences.dart';

Job _job({
  String status = 'active',
  DateTime? publishAt,
  DateTime? pinnedUntil,
  DateTime? expiresAt,
}) => Job.fromJson({
  'id': 77,
  'client_id': 8,
  'title': '시험 공고',
  'pay': '12000',
  'pay_type': '시급',
  'location': '서울',
  'location_city': '서울',
  'start_date': '2026-12-20',
  'end_date': '2026-12-20',
  'start_time': '09:00',
  'end_time': '18:00',
  'status': status,
  'publish_at': publishAt?.toUtc().toIso8601String(),
  'pinned_until': pinnedUntil?.toUtc().toIso8601String(),
  'expires_at':
      (expiresAt ?? DateTime.now().add(const Duration(days: 5)))
          .toUtc()
          .toIso8601String(),
});

void main() {
  Job reservedJob() =>
      _job(publishAt: DateTime.now().add(const Duration(hours: 5)));
  Job liveJob() =>
      _job(publishAt: DateTime.now().subtract(const Duration(hours: 30)));
  Job pinnedJob() =>
      _job(pinnedUntil: DateTime.now().add(const Duration(days: 2)));
  Job closedJob() => _job(status: 'closed');

  test(
    '예약 공고 → 지금 공개',
    () => expect(pickInstantAction(reservedJob()), InstantAction.publishNow),
  );
  test(
    '공개 중·순위 5 → 맨 위로',
    () => expect(pickInstantAction(liveJob(), rank: 5), InstantAction.raise),
  );
  test(
    '공개 중·순위 모름 → 맨 위로 올리기 권하지 않음',
    () => expect(pickInstantAction(liveJob()), isNull),
  );
  test(
    '공개 중·이미 1위 → 없음',
    () => expect(pickInstantAction(liveJob(), rank: 1), isNull),
  );
  test('고정 중·마감 → 없음', () {
    expect(pickInstantAction(pinnedJob(), rank: 5), isNull);
    expect(pickInstantAction(closedJob(), rank: 5), isNull);
  });
  test('마감된 예약 공고도 → 없음', () {
    expect(
      pickInstantAction(
        _job(
          status: 'closed',
          publishAt: DateTime.now().add(const Duration(hours: 5)),
        ),
      ),
      isNull,
    );
    expect(
      pickInstantAction(
        _job(expiresAt: DateTime.now().subtract(const Duration(hours: 1))),
        rank: 5,
      ),
      isNull,
    );
  });
  test('live after purchase: 결제 전 예약이었다가 다시 읽으니 공개 중 → 맨 위로', () {
    expect(pickInstantAction(reservedJob()), InstantAction.publishNow);
    expect(pickInstantAction(liveJob(), rank: 4), InstantAction.raise);
  });
  test(
    '환급 문구는 하나',
    () => expect(kPassRefundLine, '공고가 끝날 때까지 지원·채팅이 한 번도 없으면 이용권으로 돌려 드려요'),
  );

  // ── runInstantPass: 결제→적용 행동 ──
  Future<({bool ok, List<String> calls, bool leftoverSheet, bool noPassText})>
  run(
    WidgetTester t, {
    required Job start,
    required List<Job> reads,
    required List<int> codes,
    bool buy = true,
    int? balance = 1,
    List<int?> ranks = const [5],
    bool unlimited = false,
    int? expectedOwner,
  }) async {
    final calls = <String>[];
    var r = 0, c = 0, k = 0;
    final deps = InstantPassDeps(
      fetchJob: (id) async {
        calls.add('fetch:$id');
        return reads[(r++).clamp(0, reads.length - 1)];
      },
      apply: (a, id, type, paid) async {
        calls.add('apply:${a.name}:$id:$type:$paid');
        return codes[(c++).clamp(0, codes.length - 1)];
      },
      fetchBalance: () async => balance,
      openPurchase: (_, __) async {
        calls.add('purchase');
        return buy;
      },
      confirm: (_, a, j) async => 'instant',
      fetchRank: (_) async => ranks[(k++).clamp(0, ranks.length - 1)],
      isUnlimited: () async => unlimited,
    );
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    var ok = false;
    final f = runInstantPass(
      ctx,
      start,
      source: 'test',
      rank: 5,
      expectedOwner: expectedOwner,
      deps: deps,
    ).then((v) => ok = v);
    await t.pumpAndSettle();
    final sheet =
        find.text('이용권 1장은 그대로 남아 있어요').evaluate().isNotEmpty ||
        find.text('이용권 확인이 늦어지고 있어요').evaluate().isNotEmpty;
    final noPassText =
        find
            .byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.data ?? '')
                      .replaceAll(RegExp(r'[\s\u200b\u2060\u00a0]'), '')
                      .contains('이용권이없어요'),
            )
            .evaluate()
            .isNotEmpty;
    if (sheet) {
      await t.tap(find.text('나중에 쓸게요'));
      await t.pumpAndSettle();
    }
    await f;
    return (ok: ok, calls: calls, leftoverSheet: sheet, noPassText: noPassText);
  }

  testWidgets('아리 노출 확인은 다른 사장님의 공고에는 적용하지 않는다', (t) async {
    final result = await run(t, start: liveJob(), reads: [liveJob()], codes: [200], expectedOwner: 9);
    expect(result.ok, isFalse);
    expect(result.calls, ['fetch:77']);
  });

  testWidgets('402 → 구매 → 같은 공고 다시 읽기 → 적용 정확히 한 번(결제 중 공개돼 맨 위로)', (t) async {
    final res = await run(
      t,
      start: reservedJob(),
      reads: [reservedJob(), liveJob()],
      codes: [402, 200],
    );
    expect(res.ok, isTrue);
    expect(res.calls, [
      'fetch:77',
      'apply:publishNow:77:instant:true',
      'purchase',
      'fetch:77',
      'apply:raise:77:instant:true',
    ]);
    expect(
      res.calls.where((e) => e.startsWith('apply')).length,
      2,
    ); // 첫 시도(402) + 산 뒤 한 번
  });

  testWidgets('409인데 다시 읽으니 이미 올라가 있음 → 성공', (t) async {
    final pinned = _job(
      publishAt: DateTime.now().subtract(const Duration(hours: 30)),
      pinnedUntil: DateTime.now().add(const Duration(days: 3)),
    );
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob(), pinned],
      codes: [409],
    );
    expect(res.ok, isTrue);
    expect(res.calls.contains('purchase'), isFalse);
  });

  testWidgets('통신 오류 → 결제 화면으로 가지 않는다', (t) async {
    final res = await run(t, start: liveJob(), reads: [liveJob()], codes: [0]);
    expect(res.ok, isFalse);
    expect(res.calls.contains('purchase'), isFalse);
    expect(find.text('연결이 불안정해요. 다시 시도해 주세요.'), findsOneWidget);
  });

  testWidgets('유료 예약 공고 → 이용권 없이 지금 공개', (t) async {
    final res = await run(
      t,
      start: reservedJob(),
      reads: [reservedJob()],
      codes: [200],
    );
    expect(res.ok, isTrue);
    expect(res.calls.last, 'apply:publishNow:77:instant:true');
    expect(res.calls.contains('purchase'), isFalse);
  });

  testWidgets('산 뒤 적용 실패 → 잔액 있으면 남았다고 안내, 다시 구매 화면으로 가지 않는다', (t) async {
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob()],
      codes: [402, 0],
      buy: true,
    );
    expect(res.calls.where((e) => e == 'purchase').length, 1);
    expect(res.leftoverSheet, isTrue);
    expect(res.ok, isFalse);
  });

  testWidgets('산 뒤 적용이 402 → 상태가 바뀌었다고 하지 않고 이용권 확인 안내', (t) async {
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob()],
      codes: [402, 402],
    );
    expect(res.leftoverSheet, isTrue);
    expect(res.noPassText, isFalse); // 잔액을 확인했으니 '이용권이 없어요'라고 하지 않는다
    expect(res.calls.where((e) => e == 'purchase').length, 1);
  });

  testWidgets('구매 뒤 순위를 다시 읽어 1위면 적용하지 않는다', (t) async {
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob()],
      codes: [402, 200],
      ranks: [5, 1], // 눌렀을 때 · 구매 뒤
    );
    expect(res.ok, isFalse);
    expect(res.calls.where((e) => e.startsWith('apply')).length, 1); // 첫 시도(402)만
    expect(find.text('이미 맨 위쪽에 있어요. 이용권은 그대로 있어요'), findsOneWidget);
  });

  testWidgets('무제한 구독자는 이용권이 없다는 답(402)에도 구매 화면을 열지 않는다', (t) async {
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob()],
      codes: [402],
      unlimited: true,
    );
    expect(res.ok, isFalse);
    expect(res.calls.contains('purchase'), isFalse);
  });

  test('canAutoApplyPendingJob: 마감·삭제·기한 지난 공고는 자동 지원 안 함', () {
    final now = DateTime.now();
    expect(canAutoApplyPendingJob(liveJob(), now), isTrue);
    expect(canAutoApplyPendingJob(closedJob(), now), isFalse);
    expect(canAutoApplyPendingJob(_job(status: 'deleted'), now), isFalse);
    expect(
      canAutoApplyPendingJob(_job(expiresAt: now.subtract(const Duration(hours: 1))), now),
      isFalse,
    );
  });

  test('pickEmptyJobId: 고른 공고가 목록에 없으면 null(다른 공고로 바꾸지 않는다)', () {
    final g = [
      JobApplicantGroup(jobId: 1, jobTitle: 'a', jobStatus: 'active', applicants: []),
      JobApplicantGroup(jobId: 9, jobTitle: 'b', jobStatus: 'active', applicants: []),
    ];
    expect(pickEmptyJobId(g, 1), 1);
    expect(pickEmptyJobId(g, 5), isNull);
    expect(pickEmptyJobId(g, null), 9);
  });

  test('결제 확인 중: 24시간 안전 만료', () {
    final at = DateTime(2026, 12, 15, 10);
    expect(isPendingPurchaseLive(at, at.add(const Duration(hours: 23))), isTrue);
    expect(isPendingPurchaseLive(at, at.add(const Duration(hours: 25))), isFalse);
    expect(isPendingPurchaseLive(null, at), isFalse);
  });

  test('PlanCheckout.isPending: 상품마다 따로, 화면 밖에 남는다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    PlanCheckout.pending.value = const {};
    final now = DateTime.now().toUtc();
    PlanCheckout.pending.value = {'pass': now, 'sub_fast': now};
    expect(PlanCheckout.isPending('pass'), isTrue);
    expect(PlanCheckout.isPending('sub_fast'), isTrue);
    expect(PlanCheckout.isPending('sub_many'), isFalse);
    await PlanCheckout.clearPending('pass'); // 한 상품만 푼다
    expect(PlanCheckout.isPending('pass'), isFalse);
    expect(PlanCheckout.isPending('sub_fast'), isTrue);
    await PlanCheckout.clearPending('sub_fast');
    expect(PlanCheckout.pending.value, isEmpty);
  });

  testWidgets('이용권이 있어도 순위를 새로 읽지 못하면 올리지 않는다(옛 순위로 대신하지 않음)', (t) async {
    final res = await run(
      t,
      start: liveJob(),
      reads: [liveJob()],
      codes: [200],
      ranks: [null],
    );
    expect(res.ok, isFalse);
    expect(res.calls.where((e) => e.startsWith('apply')), isEmpty);
    expect(find.text('순위를 확인하지 못했어요. 잠시 뒤 다시 눌러 주세요'), findsOneWidget);
  });
}
