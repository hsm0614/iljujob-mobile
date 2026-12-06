import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_attendance_screen.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/ari/ari_attendance_ui.dart';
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
        enabled ? {'total': shifts.length, 'on_time': 0, 'late': 0, 'not_in_yet': shifts.length, 'upcoming': 0} : null,
  };
  Future<void> show(WidgetTester t, Object Function(http.Request) respond, Future<void> Function() verify) async {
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
        (r) async =>
            http.Response(jsonEncode(respond(r)), 200, headers: {'content-type': 'application/json; charset=utf-8'}),
      ),
    );
  }

  testWidgets('하단 출퇴근에 한 건부터 빨간 숫자가 붙는다', (t) async {
    for (final count in [1, 0]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Row(children: [AriAttendanceNavItem(active: false, count: count, onTap: () {})])),
        ),
      );
      final badge = find.text('1');
      if (count == 1) {
        final box = t.widget<Container>(find.ancestor(of: badge, matching: find.byType(Container)).first);
        expect((box.decoration as BoxDecoration).color, AppColors.error);
      } else {
        expect(badge, findsNothing);
      }
    }
  });

  testWidgets('급여 안내와 넣기·빼기 선택, 닫으면 미선택', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: AriRecordCard(
            owner: true,
            a: const {
              'slot': {'work_date': '2026-12-06', 'start_time': '09:00', 'end_time': '12:00'},
              'record': {
                'pay': {'paid_min': 180, 'outside_min': 12},
              },
            },
          ),
        ),
      ),
    );
    expect(find.textContaining('사장님이 [넣기]를 누르면 급여 시간에 더해져요'), findsOneWidget);
    final result = showAriChoiceSheet(
      t.element(find.byType(AriRecordCard)),
      title: '일정 밖 12분도 넣을까요?',
      cancelLabel: '빼기',
      confirmLabel: '넣기',
    );
    await t.pumpAndSettle();
    final button = find.widgetWithText(OutlinedButton, '빼기');
    final style = OutlinedButtonTheme.of(t.element(button)).style!;
    expect(style.backgroundColor?.resolve({}), AppColors.bgCard);
    expect(style.side?.resolve({})?.color, AppColors.border);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(await result, isNull);
  });

  for (final reject in [false, true]) {
    testWidgets(reject ? '거절은 이유가 있어야 전송한다' : '승인은 해당 근무 요청만 처리하고 다시 읽는다', (t) async {
      final decisions = <Map>[];
      var reads = 0;
      final before = ariAttendanceChanges.value;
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
          expect(ariAttendanceChanges.value, before + 1);
          expect(find.text('오늘 잡힌 근무가 없어요'), findsOneWidget);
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
        expect(find.text('오늘 잡힌 근무가 없어요'), findsOneWidget);
        for (final day in ['어제', '이번 주']) {
          await t.tap(find.text(day));
          await t.pumpAndSettle();
          expect(find.text('$day 잡힌 근무가 없어요'), findsOneWidget);
        }
        expect(ranges, ['today', 'yesterday', 'week']);
      },
    );
  });

  testWidgets('확인을 마친 근무에서 실제 출퇴근 시각을 끝까지 읽는다', (t) async {
    await show(
      t,
      (_) => response(
        shifts: [
          {...shift, 'state': 'on_time', 'in_at': '2026-12-06T00:03:00Z', 'out_at': '2026-12-06T03:13:00Z'},
        ],
      ),
      () async {
        expect(find.text('모두 확인했어요'), findsOneWidget);
        expect(find.text('출퇴근'), findsNothing);
        final times = t.widget<Text>(find.text('출근 09:03 · 퇴근 12:13'));
        expect(times.maxLines, isNull);
        expect(times.style?.fontSize, greaterThan(11));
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
        expect(find.text('퇴근 시간'), findsNWidgets(2));
      },
    );
  });

  for (final peer in ['서준', '다른 계정']) {
    testWidgets('같은 휴대폰 경고 · $peer · 작은 화면에서 두 버튼이 한 줄', (t) async {
      await show(
        t,
        (r) => response(
          todos: [
            {...shift, 'kind': 'same_device', 'peer_name': peer},
            {...shift, 'kind': 'unknown'},
          ],
        ),
        () async {
          expect(find.text('같은 휴대폰'), findsOneWidget);
          final who = peer == '다른 계정' ? peer : '$peer님';
          expect(find.textContaining('같은 휴대폰으로 $who도 출근했어요', findRichText: true), findsOneWidget);
          expect(find.text('전화하기'), findsNothing);
          final chat = find.text('채팅');
          final open = find.text('근무 화면 열기');
          expect(t.widget<Text>(chat).maxLines, 1);
          expect(t.widget<Text>(open).maxLines, 1);
          expect((t.getCenter(chat).dy - t.getCenter(open).dy).abs(), lessThan(2));
        },
      );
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
