// 아리 첫 묶음(#419): 퇴근 먼저 흐름 단계 · KST 시각 · 30초 QR 갱신 · 320pt 기록 카드.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart';

Map<String, dynamic> _a({String answer = 'yes', Map? record}) => {
  'id': 12,
  'status': 'active',
  'answer': answer,
  'replaces_id': null,
  'company_name': '도윤카페',
  'slot': {'work_date': '2026-12-05', 'start_time': '09:00', 'end_time': '15:00'},
  'staff': {'id': 3, 'name': '도윤', 'has_app': false},
  'record': {
    'in_at': null,
    'out_at': null,
    'break_min': null,
    'version': 1,
    'state': 'before',
    'next': null,
    ...?record,
  },
  'open_correction': null,
};

// 근무 시작 09:00 KST = 00:00 UTC
final _start = DateTime.utc(2026, 12, 5);

void main() {
  group('알바생 단계(퇴근 먼저)', () {
    test('전날: 묻기만, 찍기 버튼 없음', () {
      expect(ariWorkerSteps(_a(answer: 'pending'), [], nowUtc: _start.subtract(const Duration(hours: 15))), [
        AriStep.answer,
      ]);
    });
    test('당일 출근 전: 출근과 함께 퇴근도 늘 보인다', () {
      expect(ariWorkerSteps(_a(), [], nowUtc: _start.add(const Duration(seconds: 1))), [
        AriStep.punchIn,
        AriStep.punchOut,
      ]);
    });
    test('출근을 놓치고 퇴근 → 몇 시부터 → 쉰 시간 → 확인', () {
      final a = _a(record: {'out_at': '2026-12-05T06:05:00.000Z'});
      final punches = [
        {'kind': 'out', 'side': 'worker', 'method': 'qr'},
      ];
      expect(ariWorkerSteps(a, punches, nowUtc: _start), [AriStep.askStart, AriStep.askBreak, AriStep.review]);
    });
    test('사장님이 출근을 대신 적어 두었으면 몇 시부터는 묻지 않는다', () {
      final a = _a(record: {'in_at': '2026-12-05T00:02:00.000Z', 'out_at': '2026-12-05T06:05:00.000Z', 'break_min': 0});
      final punches = [
        {'kind': 'in', 'side': 'owner', 'method': 'owner'},
        {'kind': 'out', 'side': 'worker', 'method': 'app'},
      ];
      expect(ariWorkerSteps(a, punches, nowUtc: _start), [AriStep.review]);
    });
    test('출근이 기록에 있으면(사장님이 대신 적음) 일하는 중엔 [퇴근했어요]만', () {
      final a = _a(record: {'in_at': '2026-12-05T00:02:00.000Z', 'state': 'working'});
      final punches = [
        {'kind': 'in', 'side': 'owner', 'method': 'owner'},
      ];
      expect(ariWorkerSteps(a, punches, nowUtc: _start.add(const Duration(hours: 1))), [AriStep.punchOut]);
    });
    test("갈게요 뒤 시작 전엔 [못 가게 됐어요], 대타 수락·시작 뒤엔 없음", () {
      final before = _start.subtract(const Duration(hours: 5));
      expect(ariWorkerSteps(_a(), [], nowUtc: before), [AriStep.cancel]);
      expect(ariWorkerSteps({..._a(), 'replaces_id': 7}, [], nowUtc: before), isEmpty);
      expect(ariWorkerSteps(_a(), [], nowUtc: _start.add(const Duration(minutes: 1))), [
        AriStep.punchIn,
        AriStep.punchOut,
      ]);
      expect(ariWorkerSteps(_a(), [], nowUtc: _start.subtract(const Duration(hours: 1))), [
        AriStep.cancel,
        AriStep.punchIn,
      ]);
    });
    test('사장님 정정은 알바생 퇴근 기록이 없어도 바로 답한다', () {
      expect(ariWorkerSteps({..._a(), 'open_correction': {'by_side': 'owner'}}, [], nowUtc: _start), [AriStep.review]);
    });
    test('퇴근 인정 시각이 다르면 사장님 시각과 정정 방법을 알린다', () {
      final r = {'punch': {'server_at': '2026-12-05T06:10:00Z'}, 'recognized_at': '2026-12-05T06:00:00Z'};
      expect(ariClockOutMessage(r), '사장님이 15:00 퇴근으로 적었어요. 다르면 기록이 틀려요를 눌러 주세요.');
      expect(ariClockOutMessage({...r, 'recognized_at': '2026-12-05T06:10:00Z'}), '15:10 퇴근을 남겼어요.');
    });
    test('못 가요·닫힘', () {
      expect(ariWorkerSteps(_a(answer: 'no'), [], nowUtc: _start), [AriStep.declined]);
      expect(ariWorkerSteps({..._a(), 'status': 'closed'}, [], nowUtc: _start), [AriStep.closed]);
    });
  });

  test('시각: UTC → KST, 자정 넘김 퇴근은 다음 날', () {
    expect(ariHm('2026-12-05T00:02:00.000Z'), '09:02');
    expect(ariHm(null), '—');
    const night = {'work_date': '2026-12-05', 'start_time': '22:00', 'end_time': '02:00'};
    const day = {'work_date': '2026-12-05', 'start_time': '09:00', 'end_time': '15:00'};
    expect(ariAt(night, '01:00'), '2026-12-06 01:00'); // 자정 넘김: 근무 시간대에 가장 가까운 날
    expect(ariAt(night, '21:50'), '2026-12-05 21:50');
    expect(ariAt(night, '02:30'), '2026-12-06 02:30');
    expect(ariAt(day, '15:05'), '2026-12-05 15:05');
    expect(ariAt(day, '08:55'), '2026-12-05 08:55');
    expect(ariBreak(null), '아직 답 없음');
    expect(ariBreak(0), '못 쉬었어요');
    expect(ariMinutes(333), '5시간 33분');
    expect(ariTodayYmd(DateTime.utc(2026, 12, 4, 15, 30)), '2026-12-05'); // KST 00:30
  });

  testWidgets('QR: expires_in 뒤 새 코드로 바뀐다(320pt)', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var n = 0;
    Future<Map<String, dynamic>> fetch() async => {'code': 'ari1.330.${++n}.AAAAAAAAAAAAAAAA', 'expires_in': 2};
    await t.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: AriQrView(fetch: fetch))));
    await t.pump();
    expect(find.byKey(const ValueKey('ari1.330.1.AAAAAAAAAAAAAAAA')), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(n, 2);
    expect(find.byKey(const ValueKey('ari1.330.2.AAAAAAAAAAAAAAAA')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); // 타이머 정리
  });

  testWidgets('기록 카드: 출근·퇴근·쉰 시간만(찍힌 길·확인 차례 없음), 320pt 긴 이름·정정 넘침 없음', (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = {
      ..._a(
        record: {
          'in_at': '2026-12-05T00:02:00.000Z',
          'out_at': '2026-12-05T06:05:00.000Z',
          'break_min': 30,
          'state': 'waiting',
          'next': 'worker',
          'minutes': {'agreed': 303, 'pending': 30},
        },
      ),
      'staff': {'id': 3, 'name': '아주아주긴이름을가진직원분입니다정말로길어요', 'has_app': false},
      'open_correction': {
        'id': 9,
        'status': 'open',
        'by_side': 'owner',
        'reason': '퇴근 버튼을 늦게 눌렀대요. 실제로는 14시 35분에 나갔어요.',
        'before': {'in_at': '2026-12-05T00:02:00.000Z', 'out_at': '2026-12-05T06:05:00.000Z', 'break_min': 30},
        'after': {'in_at': '2026-12-05T00:02:00.000Z', 'out_at': '2026-12-05T05:35:00.000Z', 'break_min': 30},
      },
    };
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(body: SingleChildScrollView(child: AriRecordCard(a: a, owner: true))),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.text('09:02'), findsNWidgets(3)); // KST — 카드 + 비교 표 두 칸(안 바뀜)
    expect(find.text('15:05'), findsNWidgets(2)); // 카드 + 지금 기록
    expect(find.text('30분'), findsNWidgets(3));
    expect(find.textContaining('일치'), findsNothing);
    expect(find.textContaining('적어 준 시각'), findsNothing);
    expect(find.textContaining('확인 차례'), findsNothing);
    expect(find.text('사장님이 정정을 요청했어요'), findsOneWidget);
    expect(find.text('14:35'), findsOneWidget); // 요청 내용
    expect(find.text('5시간 33분'), findsOneWidget); // 지금 일한 시간
    expect(find.text('5시간 3분'), findsOneWidget); // 요청대로면
  });

  testWidgets('기록 카드 뱃지: 배정 state(못 와요·대타 찾는 중·닫힘)가 기록 상태보다 먼저, 사장님 기록 전은 확정(12-06)', (t) async {
    for (final (state, label) in [('cant_come', '못 와요'), ('finding', '대타 찾는 중'), ('closed', '닫힘'), (null, '확정')]) {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(body: AriRecordCard(a: {..._a(), if (state != null) 'state': state}, owner: true)),
        ),
      );
      expect(find.text(label), findsOneWidget, reason: '$state');
    }
  });
}
