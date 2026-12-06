import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/my_work_section.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';

class FixtureService extends AriBoardService {
  final BoardJson data;
  final requests = <String>[];
  final bodies = <String, BoardJson?>{};
  FixtureService(String fixture)
    : data = jsonDecode(
        File('test/fixtures/work_tab/$fixture.json').readAsStringSync(),
      );
  @override
  Future<BoardJson> request(
    String method,
    String path, [
    BoardJson? body,
  ]) async {
    requests.add('$method $path');
    bodies['$method $path'] = body;
    if (path == '/week/publish') {
      data['/board/week']['unpublished'] = 0;
      return {'published': 1};
    }
    return data[Uri.parse(path).path] ?? {};
  }
}

Future<void> small(
  WidgetTester tester,
  Widget child, {
  Map<String, WidgetBuilder> routes = const {},
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      routes: routes,
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final fixture in ['one_site', 'four_sites']) {
    testWidgets('$fixture 사장님 화면과 보내기 · 320pt 글씨 1.3배', (tester) async {
      final api = FixtureService(fixture);
      await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
      expect(
        find.text(api.data['/board/today']['top_line']['text']),
        findsOneWidget,
      );
      for (final tab in ['근무표', '출퇴근', '사람', '인건비']) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (tab == '근무표') {
          if (fixture == 'four_sites') {
            await tester.tap(find.text('사람별'));
            await tester.pumpAndSettle();
          }
          expect(find.textContaining('주 ', findRichText: true), findsWidgets);
          await tester.tap(find.text('근무표 보내기'));
          await tester.pumpAndSettle();
          expect(api.requests, contains('POST /week/publish'));
          expect(find.text('근무표 보내기'), findsNothing);
        }
        if (tab == '인건비') {
          expect(find.text('20,000원'), findsWidgets);
          expect(find.textContaining('180,000'), findsNothing);
          if (fixture == 'four_sites') {
            await tester.tap(find.text('현장별'));
            await tester.pumpAndSettle();
            expect(find.text('20,000원'), findsWidgets);
          }
        }
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('빈자리 물어보기와 공고 작성 조건', (tester) async {
    final api = FixtureService('four_sites');
    BoardJson? draft;
    await small(
      tester,
      WorkTab(service: api, date: DateTime(2026, 12, 7)),
      routes: {
        '/post_job': (context) {
          draft =
              (ModalRoute.of(context)!.settings.arguments
                  as BoardJson)['workSlot'];
          return const Scaffold(body: Text('공고 작성'));
        },
      },
    );
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    Future<void> open() async {
      final vacancy = find.textContaining('채우기').first;
      await tester.ensureVisible(vacancy);
      await tester.tap(vacancy);
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('체크한 분께 물어보기'));
    await tester.pumpAndSettle();
    expect(api.bodies['POST /slots/3/ask'], {
      'staff_ids': [1],
    });
    await open();
    await tester.ensureVisible(find.text('바로 공개'));
    await tester.tap(find.text('바로 공개'));
    await tester.ensureVisible(find.text('이 조건으로 공고 올리기'));
    await tester.tap(find.text('이 조건으로 공고 올리기'));
    await tester.pumpAndSettle();
    expect(draft?['date'], '2026-12-07');
    expect(draft?['start'], '09:00');
    expect(draft?['site']['id'], 3);
    expect(draft?['choice'], 'instant');
    expect(tester.takeException(), isNull);
  });
  testWidgets('대타 후보와 시간 변경·삭제 요청', (tester) async {
    final api = FixtureService('one_site');
    api.data['/assignments/2/candidates'] = {
      'candidates': [
        {'staff_id': null, 'worker_id': 9, 'source': 'past', 'name': '일해 본 사람'},
      ],
    };
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('대타 찾기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('일해 본 사람'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('체크한 분께 물어보기'));
    await tester.pumpAndSettle();
    expect(api.bodies['POST /assignments/2/replace'], {
      'worker_ids': [9],
      'staff_ids': [],
    });
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    final cell = find.text('09:00–13:00');
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    await tester.tap(find.text('시간 바꾸기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(api.bodies['PATCH /slots/1']?['end_time'], '13:00');
    await tester.tap(cell);
    await tester.pumpAndSettle();
    await tester.tap(find.text('빼기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('빼기'));
    await tester.pumpAndSettle();
    expect(api.requests, contains('DELETE /slots/1'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('옛 서버의 빈 응답', (tester) async {
    final api = FixtureService('one_site');
    api.data.clear();
    await small(tester, WorkTab(service: api));
    expect(find.text('아직 오늘 근무가 없어요.'), findsOneWidget);
  });
  testWidgets('알바생 현장과 확인된 월 기록 · 320pt 글씨 1.3배', (tester) async {
    final assignments = boardRows(
      jsonDecode(File('test/fixtures/work_tab/worker.json').readAsStringSync()),
    );
    for (final a in assignments) {
      a['slot']['work_date'] = ariTodayYmd();
    }
    await small(
      tester,
      ListView(
        children: [
          MyWorkSection(
            assignments: assignments,
            week: const {},
            onChanged: () async {},
          ),
        ],
      ),
    );
    expect(find.text('길찾기'), findsOneWidget);
    expect(find.text('퇴근했어요'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('이번 달 기본급 참고'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('20,000원'), findsOneWidget);
    expect(find.textContaining('계산 안 된 1건'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
