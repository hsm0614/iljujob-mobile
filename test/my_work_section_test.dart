import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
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
                loadMonth: loadMonth,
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
    ('before', '채팅에서 일정 확인'),
    ('working', '퇴근했어요'),
    ('break', '쉰 시간 답하기'),
    ('done', '기록 보기'),
  ]) {
    testWidgets('다음 근무 버튼 ${case_.$2}·돈 표시 없음', (t) async {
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
        'done' => {
          'state': 'confirmed',
          'in_at': '2026-12-06T00:00:00Z',
          'out_at': '2026-12-06T09:00:00Z',
          'break_min': 30,
        },
        _ => {'state': 'before'},
      };
      await show(t, [
        assignment(
          date:
              case_.$1 == 'before'
                  ? ymd(today.add(const Duration(days: 1)))
                  : null,
          record: record,
        ),
      ]);
      expect(find.text(case_.$2), findsOneWidget);
      expect(find.text('1시간 10분'), findsOneWidget);
      expect(find.text('2건'), findsOneWidget);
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
    expect(find.textContaining('퇴근 18:05'), findsOneWidget);
    expect(find.textContaining('퇴근 예정'), findsNothing);
  });

  testWidgets('채용 근무 내일: 답 전엔 [갈게요]/[못 가요], 답한 뒤엔 못 가게 됐어요만', (t) async {
    final tomorrow = ymd(today.add(const Duration(days: 1)));
    await show(t, [
      assignment(date: tomorrow)
        ..['confirmation_id'] = 7
        ..['work_status'] = 'accepted',
    ]);
    expect(find.text('갈게요'), findsOneWidget);
    await show(t, [
      assignment(date: tomorrow)
        ..['confirmation_id'] = 7
        ..['work_status'] = 'day_before_confirmed',
    ]);
    expect(find.text('갈게요'), findsNothing);
    expect(find.text('못 가게 됐어요'), findsOneWidget);
  });

  testWidgets('전날 응답과 달력·급여 시간만 표시한다', (t) async {
    await show(t, [
      assignment(date: ymd(today.add(const Duration(days: 1))))
        ..['answer'] = null,
    ]);
    expect(find.text('달력'), findsOneWidget);
    expect(find.text('일한 시간'), findsOneWidget);
    expect(find.textContaining(keepWords('있어요?')), findsOneWidget); // 일주이 말풍선은 keepWords(12-07)
    expect(find.text('갈게요'), findsOneWidget);
    expect(find.text('못 가요'), findsOneWidget);
    await t.tap(find.text('일한 시간'));
    await t.pumpAndSettle();
    expect(find.textContaining('일한 시간'), findsWidgets);
    expect(find.textContaining('원'), findsNothing);
    expect(find.textContaining('주휴'), findsNothing);
  });

  testWidgets('달 이동은 선택한 달 전체를 다시 요청한다', (t) async {
    final months = <DateTime>[];
    await show(
      t,
      [assignment()],
      loadMonth: (month) async {
        months.add(month);
        return {'assignments': <Map<String, dynamic>>[]};
      },
    );
    await t.tap(find.byTooltip('이전 달'));
    await t.pumpAndSettle();
    expect(months, hasLength(1));
    expect(months.single.month, DateTime(today.year, today.month - 1).month);
  });
}
