import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('퇴근 누락은 시간을 정한 뒤에 확인을 요청한다', (t) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'id': 1,
            'status': 'active',
            'answer': 'yes',
            'missing_out': true,
            'confirmation_id': 7,
            'slot': {'work_date': '2026-12-06', 'start_time': '22:00', 'end_time': '02:00'},
            'record': {'state': 'needs_check', 'in_at': '2026-12-06T13:00:00Z'},
          }),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: AriAssignmentScreen(id: 1)));
      await t.pumpAndSettle();
      expect(find.byType(AlbailjuAppBar), findsOneWidget);
      expect(find.text('퇴근 시간이 비었어요'), findsOneWidget);
      await t.tap(find.text('퇴근 시간 적기'));
      await t.pumpAndSettle();
      expect(find.text('퇴근 시간'), findsNWidgets(2));
      expect(t.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '확인 요청')).onPressed, isNull);
      await t.tap(find.text('비어 있어요'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('로 적기'));
      await t.pumpAndSettle();
      expect(t.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '확인 요청')).onPressed, isNotNull);
    }, () => client);
  });
  testWidgets('알바생 근무 조회 실패 뒤 다시 불러온다', (t) async {
    var reads = 0;
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: Scaffold(body: AriWorkerLine())));
        await t.pumpAndSettle();
        await t.tap(find.text('다시 불러오기'));
        await t.pumpAndSettle();
        expect(reads, 2);
        expect(find.text('다시 불러오기'), findsNothing);
      },
      () => MockClient((_) async => ++reads == 1 ? http.Response('{}', 503) : http.Response('{"assignments":[]}', 200)),
    );
  });

  const line = {
    'text': '지원자 2명 왔어요',
    'button': '보기',
    'action': {'type': 'applicants'},
  };
  Future<void> showHome(WidgetTester t, Map<String, dynamic> response, {VoidCallback? onOpen}) async {
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(
      () async {
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder:
                  (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
                    child: Scaffold(
                      body: SizedBox(width: 320, child: AriFirstLine(key: UniqueKey(), onOpenApplicants: onOpen)),
                    ),
                  ),
            ),
          ),
        );
        await t.pumpAndSettle();
      },
      () => MockClient(
        (request) async =>
            http.Response(jsonEncode(response), 200, headers: {'content-type': 'application/json; charset=utf-8'}),
      ),
    );
  }

  testWidgets('폭 320, 글자 1.6배에서 항목 단위로 줄을 바꾸고 기존 동작을 유지한다', (t) async {
    var opened = false;
    await showHome(t, {
      'line': line,
      'counts': {
        'total': 6,
        'on_time': 3,
        'late': 1,
        'not_in_yet': 1,
        'upcoming': 1,
        'missing_out': 2,
        'pending_checkin': 1,
      },
    }, onOpen: () => opened = true);
    for (final label in ['오늘 근무 6', '출근 3', '지각 1', '미출근 1', '예정 1', '퇴근 누락 2', '출근 요청 대기 1']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(t.getTopLeft(find.text('미출근 1')).dy, greaterThan(t.getTopLeft(find.text('오늘 근무 6')).dy));
    await t.tap(find.text('보기'));
    expect(opened, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('옛 응답과 오늘 0건은 기존 한 줄만 표시한다', (t) async {
    for (final extra in [
      <String, dynamic>{},
      {
        'counts': {'total': 0},
      },
    ]) {
      await showHome(t, {'line': line, ...extra});
      expect(find.text('지원자 2명 왔어요'), findsOneWidget);
      expect(find.textContaining('오늘 근무'), findsNothing);
      expect(find.textContaining('퇴근 누락'), findsNothing);
    }
    await showHome(t, {'line': null, 'counts': null});
    expect(find.text('아리'), findsNothing);
  });
}
