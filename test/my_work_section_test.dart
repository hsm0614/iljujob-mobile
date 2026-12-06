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
    List<Map<String, dynamic>> assignments,
  ) async {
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

}
