import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_attendance_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const shift = {
    'assignment_id': 3,
    'worker_name': '민지',
    'work_ymd': '2026-12-06',
    'start_time': '09:00',
    'end_time': '12:00',
    'state': 'pending',
  };
  const request = {
    ...shift,
    'kind': 'checkin_request',
    'confirmation_id': 4,
    'request_id': 8,
    'reason': '측정 실패',
    'requested_at': '2026-12-06T00:03:00Z',
  };
  Map response({bool enabled = true, List todos = const [], List shifts = const []}) => {
    'enabled': enabled,
    'todos': todos,
    'shifts': shifts,
    'counts':
        enabled
            ? {'total': shifts.length, 'on_time': 0, 'late': 0, 'not_in_yet': shifts.length, 'upcoming': 0}
            : null,
  };
  Future<void> show(
    WidgetTester t,
    Object Function(http.Request) respond,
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
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
                  child: child!,
                ),
            home: const Scaffold(body: AriAttendanceView()),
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

  for (final reject in [false, true]) {
    testWidgets(reject ? '거절은 이유가 있어야 전송한다' : '승인은 해당 근무 요청만 처리하고 다시 읽는다', (t) async {
      final decisions = <Map>[];
      var reads = 0;
      await show(
        t,
        (r) {
          if (r.method == 'POST') {
            expect(r.url.path, '/api/work-confirmation/4/checkin-requests/8/decision');
            decisions.add(jsonDecode(r.body) as Map);
            return {};
          }
          reads++;
          return decisions.isEmpty ? response(todos: [request], shifts: [shift]) : response();
        },
        () async {
          await t.tap(find.text(reject ? '거절' : '출근 맞아요'));
          await t.pumpAndSettle();
          if (reject) {
            final sheet = find.byType(BottomSheet);
            final button = find.descendant(of: sheet, matching: find.byType(FilledButton));
            expect(t.widget<FilledButton>(button).onPressed, isNull);
            await t.enterText(find.byType(TextField), '   ');
            await t.pump();
            expect(t.widget<FilledButton>(button).onPressed, isNull);
            expect(decisions, isEmpty);
            await t.enterText(find.byType(TextField), '시간 확인');
            await t.pump();
            await t.tap(button);
            await t.pumpAndSettle();
          }
          expect(decisions, [
            if (reject) {'decision': 'reject', 'reason': '시간 확인'} else {'decision': 'approve'},
          ]);
          expect(reads, 2);
          expect(find.text('확인할 일이 없어요'), findsOneWidget);
        },
      );
    });
  }

  testWidgets('빈 화면에서 어제·이번 주를 조회한다', (t) async {
    final ranges = <String?>[];
    await show(
      t,
      (r) {
        ranges.add(r.url.queryParameters['range']);
        return response();
      },
      () async {
        expect(find.text('근무가 없어요'), findsOneWidget);
        for (final day in ['어제', '이번 주']) {
          await t.tap(find.text(day));
          await t.pumpAndSettle();
          expect(find.text('$day 근무 0건 · 숫자는 근무 건 기준'), findsOneWidget);
        }
        expect(ranges, ['today', 'yesterday', 'week']);
      },
    );
  });

  testWidgets('비시범 가게 안내 한 줄', (t) async {
    await show(t, (r) => response(enabled: false), () async {
      expect(find.text('아리 시범 가게에서 먼저 열려요'), findsOneWidget);
      expect(find.text('근무 목록'), findsNothing);
    });
  });

  testWidgets('퇴근 누락을 누르면 해당 배정의 기존 정정 시트가 바로 열린다', (t) async {
    final reads = <String>[];
    await show(
      t,
      (r) {
        reads.add(r.url.path);
        if (r.url.path.endsWith('/attendance')) {
          return response(
            todos: [
              {...shift, 'kind': 'missing_out', 'in_at': '2026-12-06T00:03:00Z'},
            ],
          );
        }
        return {
          'id': 3,
          'status': 'active',
          'answer': 'yes',
          'missing_out': true,
          'confirmation_id': 4,
          'link_url': 'test',
          'staff': {'name': '민지'},
          'slot': {'work_date': '2026-12-06', 'start_time': '09:00', 'end_time': '12:00'},
          'record': {'state': 'needs_check', 'in_at': '2026-12-06T00:03:00Z'},
        };
      },
      () async {
        await t.tap(find.text('퇴근 시간 적기'));
        await t.pumpAndSettle();
        expect(reads.last, '/api/ari/assignments/3');
        expect(find.text('기록 고치기'), findsOneWidget);
      },
    );
  });

  for (final peer in ['서준', '다른 계정']) {
    testWidgets('같은 휴대폰 경고 · $peer · 작은 화면에서 두 버튼이 한 줄', (t) async {
      await show(t, (r) => response(todos: [
        {...shift, 'kind': 'same_device', 'peer_name': peer},
        {...shift, 'kind': 'unknown'},
      ]), () async {
        expect(find.text('같은 휴대폰'), findsOneWidget);
        final who = peer == '다른 계정' ? peer : '$peer님';
        expect(find.textContaining('같은 휴대폰으로 $who도 출근했어요', findRichText: true), findsOneWidget);
        expect(find.text('전화하기'), findsNothing);
        final chat = find.text('채팅');
        final open = find.text('근무 화면 열기');
        expect(t.widget<Text>(chat).maxLines, 1);
        expect(t.widget<Text>(open).maxLines, 1);
        expect((t.getCenter(chat).dy - t.getCenter(open).dy).abs(), lessThan(2));
      });
    });
  }

  testWidgets('320폭·글자 1.6배에서 모든 처리 버튼과 근무 상세를 연다', (t) async {
    await show(
      t,
      (r) => response(
        todos: [
          request,
          {...shift, 'kind': 'missing_out'},
          {...shift, 'kind': 'not_in'},
        ],
        shifts: [shift],
      ),
      () async {
        for (final label in ['출근 맞아요', '퇴근 시간 적기', '전화하기', '근무 목록']) {
          await t.scrollUntilVisible(find.text(label), 150, scrollable: find.byType(Scrollable).first);
          if (label != '근무 목록') {
            expect(t.widget<Text>(find.text(label)).maxLines, 1);
          }
          expect(t.takeException(), isNull);
        }
        await t.ensureVisible(find.text('확인 대기'));
        await t.tap(find.text('확인 대기'));
        await t.pumpAndSettle();
        for (final label in ['근무', '상태', '출근', '퇴근', '찍은 방법', '요청 09:03', '근무 화면 열기']) {
          expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(label)), findsOneWidget);
        }
      },
    );
  });
}
