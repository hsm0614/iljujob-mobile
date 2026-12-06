import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_attendance_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  final day =
      '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final shift = {
    'assignment_id': 3,
    'worker_name': '민지',
    'work_ymd': day,
    'start_time': '09:00',
    'end_time': '12:00',
    'state': 'late',
    'in_at': '${day}T00:12:00Z',
    'out_at': null,
    'late_min': 12,
  };
  Map response({
    String range = 'today',
    List<Map> shifts = const [],
    List<Map> todos = const [],
    Map? totals,
    bool allConfirmed = false,
  }) => {
    'enabled': true,
    'window': {
      'range': range,
      'first': day,
      'last': day,
      'prev_date': day,
      'next_date': day,
    },
    'counts': {
      'total': shifts.length,
      'on_time': 0,
      'late': shifts.where((s) => s['state'] == 'late').length,
      'not_in_yet': shifts.where((s) => s['state'] == 'not_in').length,
    },
    'shifts': shifts,
    'todos': todos,
    'top': todos.firstOrNull,
    'all_confirmed': allConfirmed,
    'totals': totals ?? {'work_min': 0, 'pay_krw': 0, 'pay_missing': 0},
  };
  Future<void> show(
    WidgetTester t,
    Map Function(http.Request) respond,
    Future<void> Function() verify,
  ) async {
    SharedPreferences.setMockInitialValues({'token': 'test'});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await http.runWithClient(
      () async {
        await t.pumpWidget(
          MaterialApp(
            home: const Scaffold(body: AriAttendanceView()),
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(1.3)),
                  child: child!,
                ),
          ),
        );
        await t.pumpAndSettle();
        await verify();
        expect(t.takeException(), isNull);
      },
      () => MockClient(
        (r) async => http.Response(
          jsonEncode(respond(r)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
  }

  testWidgets('숫자 칸은 근무를 거르고 다시 누르면 푼다, 320pt 큰 글씨도 넘치지 않는다', (t) async {
    await show(
      t,
      (_) => response(
        shifts: [
          shift,
          {
            ...shift,
            'assignment_id': 4,
            'worker_name': '하늘',
            'state': 'not_in',
          },
        ],
      ),
      () async {
        expect(find.text('근무'), findsOneWidget);
        expect(find.text('2명'), findsOneWidget);
        await t.tap(find.text('지각'));
        await t.pump();
        expect(find.text('1명'), findsOneWidget);
        await t.tap(find.text('지각'));
        await t.pump();
        expect(find.text('2명'), findsOneWidget);
        await t.tap(find.text('확인할 일').first);
        await t.pump();
        expect(find.text('근무'), findsNothing);
      },
    );
  });

  for (final entry in [
    ('checkin_request', '위치 없이 출근 요청했어요', '보기'),
    ('correction', '고친 기록을 확인해 주세요', '보기'),
    ('disputed', '출퇴근 기록에 이견이 있어요', '보기'),
    ('same_device', '같은 휴대폰에서 다른 계정도 출근했어요', '보기'),
    ('missing_out', '퇴근 기록이 비었어요', '퇴근 시간 확인'),
    ('not_in', '시작 시간이 지났는데 아직 안 왔어요', '채팅'),
  ]) {
    testWidgets('아리 한 줄 ${entry.$1}', (t) async {
      await show(
        t,
        (_) => response(
          todos: [
            {...shift, 'kind': entry.$1},
          ],
        ),
        () async {
          expect(find.textContaining(entry.$2), findsWidgets);
          expect(find.text(entry.$3), findsWidgets);
        },
      );
    });
  }

  testWidgets('확정된 날 아리 한 줄과 주간 합계의 제외 문구', (t) async {
    await show(
      t,
      (r) => response(
        range: r.url.queryParameters['range'] ?? 'today',
        allConfirmed: true,
        totals: {'work_min': 130, 'pay_krw': 255600, 'pay_missing': 1},
      ),
      () async {
        expect(find.text('이날 근무는 모두 확인됐어요'), findsOneWidget);
        await t.tap(find.text('이번 주'));
        await t.pumpAndSettle();
        expect(find.text('2시간 10분'), findsOneWidget);
        expect(find.text('255,600원'), findsOneWidget);
        expect(find.textContaining('시급이 없거나 확인 전인 근무 1건'), findsOneWidget);
      },
    );
  });

  testWidgets('빈 목록에서도 오늘에서 주·달로 바꾼다', (t) async {
    final ranges = <String?>[];
    await show(
      t,
      (r) {
        ranges.add(r.url.queryParameters['range']);
        return response(range: r.url.queryParameters['range'] ?? 'today');
      },
      () async {
        expect(find.text('이날 잡힌 근무가 없어요'), findsOneWidget);
        await t.tap(find.text('이번 주'));
        await t.pumpAndSettle();
        await t.tap(find.text('이번 달'));
        await t.pumpAndSettle();
        expect(ranges, ['today', 'week', 'month']);
      },
    );
  });
}
