import 'dart:convert';
import 'dart:io';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';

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
  Future<void> showHome(
    WidgetTester t,
    Map<String, dynamic> response, {
    VoidCallback? onOpen,
    ValueChanged<int>? onWork,
    Map board = const {},
    List days = const [],
  }) async {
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
                      body: SizedBox(
                        width: 320,
                        child: AriFirstLine(key: UniqueKey(), onOpenApplicants: onOpen, onOpenWork: onWork),
                      ),
                    ),
                  ),
            ),
          ),
        );
        await t.pumpAndSettle();
      },
      () => MockClient(
        (request) async => http.Response(
          jsonEncode(switch (request.url.path.split('/').last) {
            'today' => {'counts': board},
            'week-records' => {'days': days},
            _ => response,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
  }

  testWidgets('폭 320, 글자 1.6배에서 항목 단위로 줄을 바꾸고 기존 동작을 유지한다', (t) async {
    var opened = false;
    await showHome(
      t,
      {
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
      },
      board: {'work': 3, 'late': 1, 'no': 2, 'plan': 4},
      onOpen: () => opened = true,
    );
    for (final label in ['근무 중 3', '지각 1', '결근 2', '출근 전 4']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('오늘 근무 6'), findsNothing);
    await t.tap(find.text('보기'));
    expect(opened, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('홈 확인과 근무 목록은 각각 출퇴근과 오늘을 연다', (t) async {
    int? tab;
    await showHome(
      t,
      {
        'line': {
          'text': '끝난 근무 4건 확인해 주세요',
          'button': '확인',
          'action': {'type': 'confirm_end'},
        },
      },
      days: [
        {
          'reasons': ['누락', '시급'],
        },
        {'reasons': []},
      ],
      onWork: (i) => tab = i,
    );
    expect(find.text('확인할 것 1건'), findsOneWidget);
    await t.tap(find.text('확인'));
    expect(tab, 2);
    await t.tap(find.text('근무 목록'));
    expect(tab, 0);
  });

  testWidgets('홈과 근무의 상태별 숫자와 먼저 볼 기록 수가 같다', (t) async {
    final fixture = jsonDecode(File('test/fixtures/work_tab/one_site.json').readAsStringSync()) as Map;
    final counts = {'work': 2, 'late': 1, 'no': 3, 'plan': 4};
    fixture['/board/today']['counts'] = counts;
    fixture['/home-line'] = {
      'line': line,
      'counts': {'total': 99},
    };
    fixture['/board/week-records'] = {
      'days': [
        {
          'reasons': ['퇴근 누락'],
        },
        {
          'reasons': ['출근 없음'],
        },
        {'reasons': []},
      ],
    };
    SharedPreferences.setMockInitialValues({'work_tab_intro_v1': true});
    await http.runWithClient(
      () async {
        await t.pumpWidget(const MaterialApp(home: Scaffold(body: AriFirstLine())));
        await t.pumpAndSettle();
        final labels = {'근무 중': 2, '지각': 1, '결근': 3, '출근 전': 4};
        for (final e in labels.entries) {
          expect(find.text('${e.key} ${e.value}'), findsOneWidget);
        }
        expect(find.text('확인할 것 2건'), findsOneWidget);
        await t.pumpWidget(MaterialApp(home: Scaffold(body: WorkTab(date: DateTime(2026, 12, 7)))));
        await t.pumpAndSettle();
        for (final e in labels.entries) {
          final column = t
              .widgetList<Column>(find.ancestor(of: find.text(e.key), matching: find.byType(Column)))
              .firstWhere((c) => c.children.whereType<Text>().any((w) => w.data == e.key));
          expect(column.children.whereType<Text>().first.data, '${e.value}');
        }
        await t.tap(find.text('출퇴근'));
        await t.pumpAndSettle();
        expect(find.text('확인할 것 2건'), findsOneWidget);
      },
      () => MockClient(
        (r) async =>
            http.Response.bytes(utf8.encode(jsonEncode(fixture[r.url.path.replaceFirst('/api/ari', '')] ?? {})), 200),
      ),
    );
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
