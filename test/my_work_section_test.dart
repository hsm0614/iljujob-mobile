import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/ari/my_work_section.dart';

void main() {
  final today = DateTime.now().toUtc().add(const Duration(hours: 9));
  String ymd(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
  Map<String, dynamic> assignment({String? date, Map? record}) => {
    'id': 1,
    'status': 'active',
    'answer': 'yes',
    'company_name': '가게',
    'slot': {
      'work_date': date ?? ymd(today),
      'start_time': '09:00',
      'end_time': '18:00',
      'place': '동네',
    },
    'record': record ?? {'state': 'before', 'work_min': null},
  };

  Future<void> show(
    WidgetTester t,
    List<Map<String, dynamic>> assignments, {
    Future<Map<String, dynamic>> Function(DateTime)? loadMonth,
    bool calendarOnly = false,
    String view = 'clock',
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
        home: Scaffold(
          body: ListView(
            children: [
              MyWorkSection(
                assignments: assignments,
                week: const {'work_min': 70, 'waiting': 2},
                onChanged: () async {},
                loadMonth: loadMonth ?? (_) async => {'assignments': assignments},
                calendarOnly: calendarOnly,
                view: view,
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('배정이 비면 섹션을 숨긴다', (t) async {
    await show(t, []);
    expect(find.text('내 근무 기록'), findsNothing);
  });

  for (final case_ in [
    ('working', '퇴근했어요'),
    ('break', '쉰 시간 답하기'),
    ('done', '기록 보기'),
  ]) {
    testWidgets('오늘 카드 버튼 ${case_.$2}·돈 표시 없음', (t) async {
      final record = switch (case_.$1) {
        'working' => {
          'state': 'working',
          'in_at': '2026-12-06T00:00:00Z',
          'out_at': null,
        },
        'break' => {
          'state': 'waiting',
          'in_at': '2026-12-06T00:00:00Z',
          'out_at': '2026-12-06T09:00:00Z',
          'break_min': null,
        },
        _ => {
          'state': 'confirmed',
          'in_at': '2026-12-06T00:00:00Z',
          'out_at': '2026-12-06T09:00:00Z',
          'break_min': 30,
        },
      };
      await show(t, [assignment(record: record)]);
      expect(find.text(case_.$2), findsOneWidget);
      expect(find.textContaining('원'), findsNothing);
    });
  }

  testWidgets('출근 요청을 보낸 뒤엔 사장님 확인 기다림, 퇴근 뒤엔 실제 퇴근 시각', (t) async {
    await show(t, [
      assignment(record: {'state': 'before', 'in_at': null, 'out_at': null})
        ..['confirmation_id'] = 7
        ..['checkin_pending'] = true,
    ]);
    expect(find.text('사장님 확인 기다려요'), findsOneWidget);
    expect(find.text('출근했어요'), findsNothing);
    expect(find.textContaining('출근 기록이 없어요'), findsNothing);

    await show(t, [
      assignment(record: {
        'state': 'waiting',
        'in_at': '2026-12-06T00:00:00Z',
        'out_at': '2026-12-06T09:05:00Z',
        'break_min': null,
      }),
    ]);
    expect(find.text('18:05'), findsOneWidget); // 세 칸 줄 '퇴근' 아래 실제 시각
    expect(find.textContaining('퇴근 예정'), findsNothing);
  });

  testWidgets('한 현장에 답했어도 다른 현장에는 여전히 답할 수 있다', (t) async {
    final tomorrow = ymd(today.add(const Duration(days: 1)));
    await show(t, [
      assignment(date: tomorrow)
        ..['confirmation_id'] = 7
        ..['work_status'] = 'day_before_confirmed',
      assignment(date: tomorrow)
        ..['id'] = 2
        ..['company_name'] = '다른 행사장'
        ..['confirmation_id'] = 8
        ..['work_status'] = 'accepted',
    ]);
    expect(find.text('갈게요'), findsOneWidget);
    expect(find.text('못 가요'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('내일 근무: 답 전엔 할 일에 [갈게요]/[못 가요], 답한 뒤엔 못 가게 됐어요만', (t) async {
    final tomorrow = ymd(today.add(const Duration(days: 1)));
    await show(t, [
      assignment(date: tomorrow)
        ..['confirmation_id'] = 7
        ..['work_status'] = 'accepted',
    ]);
    expect(find.text('내가 할 일 1개'), findsOneWidget);
    expect(find.text('갈게요'), findsOneWidget);
    expect(find.text('못 가요'), findsOneWidget);
    await show(t, [
      assignment(date: tomorrow)
        ..['confirmation_id'] = 7
        ..['work_status'] = 'day_before_confirmed',
    ]);
    expect(find.text('갈게요'), findsNothing);
    expect(find.text('못 가게 됐어요'), findsOneWidget);
  });

  testWidgets('많이 일함: 빠진 퇴근은 할 일로, 고정·하루 나눠 보기, 밤샘은 다음 날', (t) async {
    final y1 = ymd(today.subtract(const Duration(days: 1)));
    final y2 = ymd(today.subtract(const Duration(days: 2)));
    final soon = ymd(today.add(const Duration(days: 3)));
    final rows = [
      assignment(date: y2, record: {
        'state': 'confirmed', 'in_at': '2026-12-01T01:00:00Z', 'out_at': '2026-12-01T06:00:00Z', 'work_min': 300,
      })
        ..['id'] = 1
        ..['company_name'] = '카페 온도'
        ..['term'] = 'fixed'
        ..['schedule'] = {'weekdays': '1,3,5', 'start_time': '10:00', 'end_time': '15:00', 'starts_on': '2026-11-03'},
      assignment(date: y1, record: {'state': 'needs_check', 'in_at': '2026-12-01T04:00:00Z', 'out_at': null})
        ..['id'] = 2
        ..['company_name'] = '롯데마트'
        ..['term'] = 'day',
      assignment(date: soon)
        ..['id'] = 3
        ..['company_name'] = '쿠팡 센터'
        ..['term'] = 'day'
        ..['slot'] = {'work_date': soon, 'start_time': '22:00', 'end_time': '06:00'},
    ];
    await show(t, rows, loadMonth: (_) async => {'assignments': rows});
    expect(find.text('내가 할 일 1개'), findsOneWidget);
    expect(find.text('퇴근 시간 적기'), findsOneWidget);
    await show(t, rows, loadMonth: (_) async => {'assignments': rows}, view: 'plan');
    expect(find.text('고정 근무'), findsOneWidget);
    expect(find.textContaining('매주 월·수·금 10:00–15:00'), findsOneWidget);
    expect(find.textContaining('22:00–다음 날 06:00'), findsWidgets);
    await t.tap(find.text('하루 근무'));
    await t.pumpAndSettle();
    expect(find.textContaining('매주 월·수·금'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('내 근무엔 한 주 달력 + 크게 보기, 출퇴근 카드는 세 칸 줄', (t) async {
    await show(t, [assignment()]);
    expect(find.text('사장님 확인'), findsOneWidget);
    await show(t, [assignment()], view: 'plan');
    expect(find.textContaining('크게 보기', findRichText: true), findsOneWidget);
    expect(find.byTooltip('이전 달'), findsNothing);
  });

  testWidgets('주 단위 이동 뒤 오늘로 돌아오고 월 경계에도 7일이 보인다', (t) async {
    final week = today.add(const Duration(days: 7));
    final rows = [assignment(), assignment(date: ymd(week))..['id'] = 2];
    await show(t, rows, view: 'plan');
    await t.tap(find.byTooltip('다음 주'));
    await t.pumpAndSettle();
    expect(find.byKey(ValueKey('my-work-day-${ymd(week)}')), findsOneWidget);
    expect(find.byKey(ValueKey('my-work-day-${ymd(today)}')), findsNothing);
    await t.tap(find.text('오늘'));
    await t.pumpAndSettle();
    for (var i = 1; i <= 7; i++) {
      final d = today.add(Duration(days: i - today.weekday));
      expect(find.byKey(ValueKey('my-work-day-${ymd(d)}')), findsOneWidget);
    }
  });

  testWidgets('확대 달력에서 주간 근무표의 선택 날짜와 고정 근무 조건을 그대로 쓴다', (t) async {
    final selected = today.add(const Duration(days: 7));
    final rows = [
      assignment()..['term'] = 'day',
      assignment(date: ymd(selected))..['id'] = 2..['term'] = 'fixed',
    ];
    await show(t, rows, view: 'plan');
    await t.tap(find.text('고정 근무'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('다음 주'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('크게 보기', findRichText: true));
    await t.pumpAndSettle();
    expect(find.text('${selected.year}년 ${selected.month}월'), findsOneWidget);
    expect(find.textContaining('고정 근무 일한 시간'), findsOneWidget);
    expect(find.text('09:00–18:00'), findsOneWidget);
  });

  testWidgets('달 조회 오류를 휴무로 확정하지 않고 같은 달을 다시 불러온다', (t) async {
    var calls = 0;
    await show(t, [assignment(date: ymd(today.subtract(const Duration(days: 2))))],
      view: 'plan', loadMonth: (m) async {
        if (++calls == 1) throw StateError('offline');
        return {'assignments': [assignment()..['id'] = 2]};
      });
    expect(find.text('이날은 근무가 없어요.'), findsNothing);
    await t.tap(find.text('다시 시도'));
    await t.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('09:00–18:00'), findsOneWidget);
  });

  testWidgets('달 이동은 선택한 달 전체를 다시 요청한다(근무 달력 화면)', (t) async {
    final months = <DateTime>[];
    await show(
      t,
      [assignment()],
      calendarOnly: true,
      loadMonth: (month) async {
        months.add(month);
        return {'assignments': <Map<String, dynamic>>[]};
      },
    );
    await t.tap(find.byTooltip('이전 달'));
    await t.pumpAndSettle();
    expect(months.last.month, DateTime(today.year, today.month - 1).month);
  });
}
