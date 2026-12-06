import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/ari_attendance_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/schedule_end_sheet.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('ko_KR'));
  setUp(() => SharedPreferences.setMockInitialValues({'token': 'test'}));

  final schedule = WorkSchedule.fromJson({
    'id': 7,
    'weekdays': '1,3,5',
    'start_time': '10:00',
    'end_time': '19:00',
    'next_date': '2026-12-09',
    'ends_on': null,
  });

  Widget proposal({
    String type = '시급',
    String weekdays = '월,수,금',
    String date = '2099-01-05',
  }) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder:
            (context) => ElevatedButton(
              onPressed:
                  () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder:
                        (_) => ProposeWorkConfirmationSheet(
                          jobId: 1,
                          workerId: 2,
                          jobType: 'long',
                          defaultDate: date,
                          defaultStartTime: '10:00',
                          defaultEndTime: '19:00',
                          defaultWage: 12000,
                          payType: type,
                          weekdays: weekdays,
                          onPropose: (_) {},
                        ),
                  ),
              child: const Text('시트 열기'),
            ),
      ),
    ),
  );

  testWidgets('장기 제안은 요일과 급여 형태를 보여 주고 협의는 금액을 숨긴다', (t) async {
    await t.pumpWidget(proposal(type: '월급'));
    await t.tap(find.text('시트 열기'));
    await t.pumpAndSettle();
    expect(find.text('일하는 요일'), findsOneWidget);
    expect(find.text('급여 형태'), findsOneWidget);
    expect(find.text('금액'), findsOneWidget);
    expect(find.textContaining('인건비 계산은 시급제만'), findsOneWidget);
    await t.ensureVisible(find.text('협의'));
    await t.tap(find.text('협의'));
    await t.pump();
    expect(find.text('금액'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('첫날 요일이 선택되지 않으면 보내기를 막는다', (t) async {
    await t.pumpWidget(proposal(weekdays: '월,수,금', date: '2099-01-06'));
    await t.tap(find.text('시트 열기'));
    await t.pumpAndSettle();
    expect(find.text('첫 근무일의 요일을 선택해 주세요.'), findsOneWidget);
    expect(
      t.widget<AppPrimaryButton>(find.byType(AppPrimaryButton)).onPressed,
      isNull,
    );
  });

  testWidgets('장기 제안은 계약의 schedule JSON을 보낸다', (t) async {
    Map? sent;
    await http.runWithClient(
      () async {
        await t.pumpWidget(proposal());
        await t.tap(find.text('시트 열기'));
        await t.pumpAndSettle();
        await t.tap(find.text('보내기'));
        await t.pumpAndSettle();
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/work-confirmations')
          return http.Response('{}', 404);
        if (request.method == 'POST') sent = jsonDecode(request.body) as Map;
        return http.Response('{"confirmId":9}', 201);
      }),
    );
    expect(sent?['schedule'], {
      'weekdays': [1, 3, 5],
      'pay_type': '시급',
      'pay': 12000,
    });
  });

  testWidgets('고정 카드에 요일과 다음 근무를 표시한다', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: const {'title': '매장', 'pay': 12000, 'pay_type': '시급'},
            userType: 'client',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            schedule: schedule,
          ),
        ),
      ),
    );
    expect(find.text('📅 이번 주 월·수·금 10:00~19:00 · 다음 근무 수요일'), findsOneWidget);
  });

  testWidgets('종료 메뉴는 근무표 있는 사장님에게만 보인다', (t) async {
    Future<void> show(bool isClient, WorkSchedule? value) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatRoomMoreMenu(
              isClient: isClient,
              schedule: value,
              onProfile: () {},
              onEndSchedule: () {},
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('더보기'));
      await t.pumpAndSettle();
    }

    await show(true, schedule);
    expect(find.text('그만 일하기로 했어요'), findsOneWidget);
    await t.tap(find.text('신고·차단'));
    await t.pumpAndSettle();
    await show(false, schedule);
    expect(find.text('그만 일하기로 했어요'), findsNothing);
    await t.tap(find.text('신고·차단'));
    await t.pumpAndSettle();
    await show(true, null);
    expect(find.text('그만 일하기로 했어요'), findsNothing);
  });

  test('기록 없는 근무표 배정만 하루 쉬기 허용', () {
    expect(
      canScheduleOff({'schedule_id': 7, 'in_at': null, 'out_at': null}),
      isTrue,
    );
    expect(
      canScheduleOff({'schedule_id': 7, 'in_at': '2026-12-07T01:00:00Z'}),
      isFalse,
    );
    expect(canScheduleOff({'schedule_id': null}), isFalse);
  });

  test('방 응답의 근무표를 읽고 쉬는 날·종료 요청을 보낸다', () async {
    final sent = <String, Map>{};
    await http.runWithClient(
      () async {
        final room = await WorkConfirmationService.getByRoom(12);
        expect(room.confirmations, hasLength(1));
        expect(room.schedule?.weekdays, [1, 3, 5]);
        await AriService.scheduleOff(7, '2026-12-09');
        await AriService.endSchedule(7, '2026-12-12', reason: '서로 합의');
      },
      () => MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path.startsWith('/api/work-confirmations/'))
            return http.Response('{}', 404);
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'chat_room_id': 12,
                'job_id': 2,
                'worker_id': 3,
                'client_id': 4,
                'schedule': {
                  'id': 7,
                  'weekdays': [1, 3, 5],
                  'start_time': '10:00',
                  'end_time': '19:00',
                  'next_date': '2026-12-09',
                },
              },
            ]),
            200,
          );
        }
        sent[request.url.path] = jsonDecode(request.body) as Map;
        return http.Response('{}', 200);
      }),
    );
    expect(sent['/api/ari/schedules/7/off'], {'date': '2026-12-09'});
    expect(sent['/api/ari/schedules/7/end'], {
      'last_date': '2026-12-12',
      'reason': '서로 합의',
    });
  });
}
