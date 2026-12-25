import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';

class FixtureService extends AriBoardService {
  final BoardJson data = jsonDecode(
    File('test/fixtures/work_tab/one_site.json').readAsStringSync(),
  );
  final requests = <String>[];
  final bodies = <BoardJson?>[];
  BoardJson? paidBlock; // 있으면 급여 참고가 402 WORK_TAB_PAID

  @override
  Future<BoardJson> request(
    String method,
    String path, [
    BoardJson? body,
  ]) async {
    requests.add('$method $path');
    bodies.add(body);
    if (path == '/work-tab/plan')
      return {'allowed': true, 'staff_count': 4, 'limit': 3, 'free_days_left': 12, 'trial_ends_on': '2026-12-20', 'plan': null};
    if (paidBlock != null && path.startsWith('/board/pay')) throw WorkTabPaid(paidBlock!);
    if (path == '/staff/1')
      return {
        'id': 1,
        'name': '민지',
        'phone': '01012345678',
        'status': 'active',
        'health_cert_until': null,
        'memo': null,
        'schedules': [],
        'recent': [],
        'corrections': [],
        'contract': null,
      };
    if (path == '/staff?status=left')
      return {
        'staff': [
          {'id': 4, 'name': '지민', 'status': 'left', 'ended_on': '2026-12-01'},
        ],
      };
    return data[Uri.parse(path).path] ?? {};
  }
}

Future<void> pumpOwner(
  WidgetTester tester,
  FixtureService service, {
  int initialTab = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
      home: Scaffold(
        body: WorkTab(
          service: service,
          date: DateTime(2026, 12, 7),
          initialTab: initialTab,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));
  setUp(
    () => SharedPreferences.setMockInitialValues({'work_tab_intro_v1': true}),
  );

  testWidgets('근무표: 네 칸과 월 달력, 날짜 시트', (tester) async {
    final service = FixtureService();
    await pumpOwner(tester, service);
    for (final tab in ['근무표', '출퇴근', '급여', '직원']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.text('근무'), findsOneWidget); // 지원자 칸과 같은 앱바 제목(12-07)
    expect(find.byKey(const ValueKey('work-day-2026-12-07')), findsOneWidget);
    expect(
      service.requests.where((s) => s.contains('/board/week?')).length,
      greaterThanOrEqualTo(6),
    );
    await tester.tap(find.byKey(const ValueKey('work-day-2026-12-07')));
    await tester.pumpAndSettle();
    expect(find.text('12월 7일 월'), findsOneWidget);
    expect(find.textContaining('기본급 참고'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('출퇴근: 네 상태와 기록 없음 안내', (tester) async {
    await pumpOwner(tester, FixtureService(), initialTab: 2);
    expect(find.text('출근 전 1'), findsOneWidget);
    expect(find.text('일하는 중 1'), findsOneWidget);
    expect(find.text('퇴근 0'), findsOneWidget);
    expect(find.text('기록 없음 1'), findsOneWidget);
    expect(find.text('기록 없음'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('출퇴근: 지난 근무자(done·left)는 이름을 흐리게', (tester) async {
    final service = FixtureService();
    final rows = (service.data['/board/records'] as Map)['rows'] as List;
    (rows.first as Map)['staff_status'] = 'done';
    await pumpOwner(tester, service, initialTab: 2);
    expect(find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.45), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('출퇴근: 알바생 출근 요청은 맨 위에서 바로 [출근 맞아요]', (tester) async {
    final service = FixtureService();
    (service.data['/board/records'] as Map)['checkin_requests'] = [
      {'id': 9, 'confirmation_id': 77, 'assignment_id': 1, 'name': '민지', 'reason': '거리 밖', 'start': '09:00', 'requested_at': '2026-12-07T00:05:00Z'},
    ];
    await pumpOwner(tester, service, initialTab: 2);
    expect(find.text('민지님이 출근 확인을 요청했어요'), findsWidgets);
    expect(find.text('출근 맞아요'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('급여: 확인된 시급 기본급만 표시', (tester) async {
    await pumpOwner(tester, FixtureService(), initialTab: 4);
    expect(find.textContaining('기본급 참고 ·'), findsOneWidget);
    expect(find.textContaining('계산에서 빠진'), findsWidgets);
    expect(find.textContaining('시급제 아님'), findsWidgets);
    expect(find.textContaining('주휴'), findsNothing);
    expect(find.textContaining('명세서'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('급여: 주휴수당은 후보만 보여 주고 [명세서에 넣기]를 눌러야 서버로', (tester) async {
    final service = FixtureService();
    (service.data['/board/pay']['people'] as List).first['juhu'] = {
      'state': 'candidate', 'amount': 42800, 'how': '주 20시간 ÷ 40 × 8시간 × 10,700원', 'reason': '12/1~12/7 약속한 날 모두 출근', 'weeks': [],
    };
    await pumpOwner(tester, service, initialTab: 4);
    expect(find.textContaining('주휴수당 42,800원 더할 수 있어요'), findsOneWidget);
    expect(service.requests.where((r) => r.contains('/pay-statements/juhu')), isEmpty);
    await tester.tap(find.textContaining('주휴수당 42,800원'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('명세서에 넣기'));
    await tester.pumpAndSettle();
    expect(service.requests, contains('POST /pay-statements/juhu'));
    expect(service.bodies[service.requests.indexOf('POST /pay-statements/juhu')]!['staff_id'], 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('직원: 상태 전환과 사람 상세', (tester) async {
    final service = FixtureService();
    await pumpOwner(tester, service, initialTab: 3);
    expect(find.text('근무 중 3'), findsOneWidget);
    await tester.tap(find.text('민지').first);
    await tester.pumpAndSettle();
    expect(find.text('보건증 만료일'), findsOneWidget);
    expect(find.text('문서함'), findsOneWidget);
    expect(find.text('준비 중'), findsOneWidget);
    expect(service.requests, contains('GET /staff/1'));
    await tester.tap(find.text('메모'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '다음 달 연락');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(service.requests, contains('PATCH /staff/1'));
    expect(service.bodies[service.requests.indexOf('PATCH /staff/1')], {
      'memo': '다음 달 연락',
    });
    await tester.tap(find.text('지난 근무자'));
    await tester.pumpAndSettle();
    expect(service.requests, contains('GET /staff?status=left'));
    expect(find.text('지민'), findsOneWidget);
    expect(find.text('다시 부르기'), findsOneWidget);
    // 그만둔(left) 사람은 근무 넣기 전에 근무 중으로 되돌린다
    await tester.tap(find.text('다시 부르기'));
    await tester.pumpAndSettle();
    expect(service.bodies[service.requests.indexOf('PATCH /staff/4')], {'status': 'active'});
    // 저장 안 하고 닫으면 다시 그만둠으로
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(service.bodies[service.requests.lastIndexOf('PATCH /staff/4')], {'status': 'left'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('근무 칸 가격: 홈 무료 기간 D-N', (tester) async {
    final service = FixtureService();
    await pumpOwner(tester, service);
    expect(find.textContaining('무료 기간 D-12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('근무 칸 가격: 급여 참고가 막히면 탭은 열고 구독 안내', (tester) async {
    final service = FixtureService();
    service.paidBlock = {
      'code': 'WORK_TAB_PAID',
      'reason': 'staff',
      'message': '지금 근무 중인 분이 4명이에요. 3명까지는 무료, 4명부터는 월 9,900원 구독에 들어 있어요.',
    };
    await pumpOwner(tester, service, initialTab: 4);
    expect(find.text('급여 참고는 구독에 들어 있어요'), findsOneWidget);
    expect(find.textContaining('4명부터는 월 9,900원'), findsOneWidget);
    await tester.tap(find.text('구독 보기'));
    await tester.pumpAndSettle();
    expect(find.text('근무 관리 구독이 필요해요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('복사 본문과 달 조회 경로', () async {
    final service = FixtureService();
    await service.copySlots('2026-11-01', '2026-12-01', 'month');
    expect(service.requests.last, 'POST /slots/copy');
    expect(service.bodies.last, {
      'source_from': '2026-11-01',
      'target_from': '2026-12-01',
      'unit': 'month',
    });
    await service.updateStaff(4, {
      'status': 'left',
      'ended_on': '2026-12-07',
      'rehire': 'maybe',
    });
    expect(service.requests.last, 'PATCH /staff/4');
    expect(service.bodies.last, {
      'status': 'left',
      'ended_on': '2026-12-07',
      'rehire': 'maybe',
    });
    await service.update(9, {'kind': '주방'});
    expect(service.requests.last, 'PATCH /slots/9');
    expect(service.bodies.last, {'kind': '주방'});
    expect(
      AriService.meRangePath(DateTime(2026, 12)),
      '/me?from=2026-12-01&to=2026-12-31',
    );
  });

  test('고쳐 달래요 카드는 바뀌는 시각을 보여 준다', () {
    expect(
      correctionChanges({
        'before': {'in_at': '2026-12-07T12:00:00Z', 'out_at': '2026-12-07T13:29:00Z', 'break_min': 0},
        'after': {'in_at': '2026-12-07T12:00:00Z', 'out_at': '2026-12-07T13:35:00Z', 'break_min': 0},
      }),
      '퇴근 22:29 → 22:35',
    );
  });
}
