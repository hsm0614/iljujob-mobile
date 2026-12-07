import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/my_work_section.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';
import 'package:iljujob/widget/app_ui.dart';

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
  double width = 320,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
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
  setUp(
    () => SharedPreferences.setMockInitialValues({'work_tab_intro_v1': true}),
  );
  for (final date in [7, 13]) {
    testWidgets('12/$date 첫 주와 월 인건비 기간', (tester) async {
      final api = FixtureService('one_site');
      api.data['/board/week']['people'][0]['days'][0][0]['start'] = '09:30';
      api.data['/attendance']['shifts'] = [
        {'work_ymd': '2026-12-07', 'work_min': 232, 'worker_name': '민지'},
      ];
      await small(
        tester,
        WorkTab(service: api, date: DateTime(2026, 12, date)),
      );
      await tester.tap(find.text('근무표'));
      await tester.pumpAndSettle();
      expect(
        api.requests.lastWhere((s) => s.contains('/board/week?')),
        endsWith('from=2026-12-07'),
      );
      expect(find.text('9:30–13'), findsOneWidget);
      await tester.tap(find.byTooltip('다음 주'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('인건비').first);
      await tester.pumpAndSettle();
      expect(
        api.requests,
        contains('GET /attendance?range=month&date=2026-12-01'),
      );
      expect(
        api.requests,
        contains('GET /board/pay?from=2026-12-01&to=2026-12-31&by=person'),
      );
      expect(find.text('아직 계산할 기록이 없어요'), findsOneWidget);
      expect(find.text('일한 시간 3시간 52분'), findsOneWidget);
      expect(find.text('3시간 52분 · 계산 안 됨'), findsOneWidget);
      for (final period in ['지난주', '이번 주']) {
        await tester.tap(find.text(period));
        await tester.pumpAndSettle();
        expect(
          api.requests.lastWhere((s) => s.contains('/attendance?')),
          endsWith(
            period == '지난주' ? 'week&date=2026-11-30' : 'week&date=2026-12-07',
          ),
        );
      }
    });
  }
  for (final elapsed in [0, 1, 61]) {
    testWidgets('결근 · 종료 한 시간 전부터 $elapsed분 경과', (tester) async {
      final api = FixtureService('one_site');
      final today = api.data['/board/today'];
      today['now'] = DateTime.utc(2026, 12, 7, 3, elapsed).toIso8601String();
      today['top_line']['sub'] = '시작 09:00 · 232분 지남';
      await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
      expect(
        find.widgetWithText(
          AppPrimaryButton,
          elapsed == 0 ? '대타 찾기' : '연락해 보기',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('3시간 52분 지남'), findsOneWidget);
      expect(find.textContaining('계산 안 된'), findsNothing);
      await tester.tap(find.text('출퇴근'));
      await tester.pumpAndSettle();
      final todayRow = find.widgetWithText(ListTile, '서준').first;
      expect(
        find.descendant(
          of: todayRow,
          matching: find.widgetWithText(
            OutlinedButton,
            elapsed == 0 ? '대타 찾기' : '연락해 보기',
          ),
        ),
        findsOneWidget,
      );
    });
  }
  testWidgets('종료 직전 공고 근무는 채팅을 열고 결근은 확인 후 기록한다', (tester) async {
    final api = FixtureService('one_site');
    api.data['/board/today']['now'] = '2026-12-07T03:59:00Z';
    api.data['/attendance']['todos'] = [
      {
        'kind': 'not_in',
        'assignment_id': 2,
        'confirmation_id': 15,
        'chat_room_id': 21,
      },
    ];
    Object? room;
    await small(
      tester,
      WorkTab(service: api, date: DateTime(2026, 12, 7)),
      routes: {
        '/chat-room': (context) {
          room =
              (ModalRoute.of(context)!.settings.arguments as Map)['chatRoomId'];
          return const Scaffold(body: Text('대화'));
        },
      },
    );
    await tester.tap(find.text('결근으로 남기기'));
    await tester.pumpAndSettle();
    expect(find.text('결근으로 남길까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('연락해 보기'));
    await tester.pumpAndSettle();
    expect(room, 21);
    expect(find.text('대화'), findsOneWidget);
  });
  testWidgets('근무표 인건비는 만원 단위, 미계산 건수는 표 아래', (tester) async {
    final api = FixtureService('one_site');
    api.data['/attendance']['shifts'][0]['pay_krw'] = 124000;
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Table), matching: find.text('12.4만')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(Table),
        matching: find.textContaining('계산 안 된'),
      ),
      findsNothing,
    );
    expect(find.text('계산 안 된 2건'), findsOneWidget);
    expect(find.text('빈자리'), findsNothing);
    expect(
      tester.getCenter(find.text('지난주 그대로 복사')).dy,
      tester.getCenter(find.text('근무 추가')).dy,
    );
  });
  testWidgets('먼저 볼 이유가 없는 확인 가능 기록은 띠를 숨긴다', (tester) async {
    final api = FixtureService('one_site');
    api.data['/board/week-records'] = {
      'days': [
        {'confirmable': true, 'reasons': []},
      ],
    };
    await small(tester, WorkTab(service: api, initialTab: 2));
    expect(find.textContaining('확인할 것'), findsNothing);
    expect(find.text('어제'), findsOneWidget);
  });

  testWidgets('인건비 사유를 나누고 선택한 근무에 시급만 저장한다', (tester) async {
    final api = FixtureService('one_site');
    final shifts = api.data['/attendance']['shifts'];
    shifts[0]['pay_status'] = 'no_wage';
    shifts[2].addAll({'pay_status': 'pending', 'in_at': '2026-12-07T00:00Z'});
    await small(
      tester,
      WorkTab(service: api, initialTab: 4, date: DateTime(2026, 12, 7)),
    );
    expect(find.text('민지님 시급이 없어요 · 1건'), findsOneWidget);
    expect(find.text('시급제가 아니라 시간만 · 1건'), findsOneWidget);
    expect(find.text('오늘 근무 중 · 1건'), findsOneWidget);
    await tester.tap(find.text('시급 넣기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12000');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(api.bodies['PATCH /slots/1'], {'hourly_wage': 12000});
  });

  testWidgets('지난주 확인 띠와 퇴근 누락 일수·날짜·시간', (tester) async {
    final api = FixtureService('one_site');
    final record = {
      'work_date': '2026-12-01',
      'in_at': '2026-12-01T00:00Z',
      'reasons': ['퇴근 누락'],
    };
    api.data['/board/week-records'] = {
      'people': [
        {
          'name': '민지',
          'days': [record],
          'worked_days': 0,
          'work_min': 821,
        },
      ],
    };
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('출퇴근'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인할 것 1건'));
    await tester.pumpAndSettle();
    expect(find.text('민지 · 12/1(화)'), findsOneWidget);
    expect(find.text('민지 · 1일 · 13시간 41분'), findsOneWidget);
    expect(find.textContaining('모두 맞아요'), findsNothing);
  });
  testWidgets('처음 들어오면 한 번 안내하고 사용법에서 다시 연다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tab = WorkTab(service: FixtureService('one_site'));
    final screen = Column(
      children: [const WorkTabHelpButton(), Expanded(child: tab)],
    );
    const title = '근무 칸은 우리 가게 출퇴근·근무표예요';
    await small(tester, screen);
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await small(tester, screen);
    expect(find.text(title), findsNothing);
    await tester.tap(find.text('사용법'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('사람마다 출근 방법 하나와 채용 출처를 표시한다', (tester) async {
    final api = FixtureService('one_site');
    api.data['/staff']['staff'][0].addAll({
      'worker_id': 7,
      'source': 'hire',
      'phone': '01000000001',
    });
    api.data['/assignments/2'] = {'link_url': 'https://example.test/checkin'};
    String? shared;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared = call.arguments['text'];
        return 'success';
      },
    );
    await small(tester, WorkTab(service: api));
    await tester.tap(find.text('사람'));
    await tester.pumpAndSettle();
    Finder inRow(String name, String label) => find.descendant(
      of: find.widgetWithText(ListTile, name),
      matching: find.text(label),
    );
    expect(inRow('민지', '앱으로 출근해요'), findsOneWidget);
    expect(find.textContaining('010-0000-0001'), findsOneWidget);
    expect(inRow('민지', '출근 링크'), findsNothing);
    expect(inRow('민지', '지원자에서 뽑음'), findsOneWidget);
    expect(inRow('서준', '지원자에서 뽑음'), findsNothing);
    expect(inRow('서준', '출근 링크'), findsOneWidget);
    expect(find.text('링크 보내기'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, '출근 링크').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('민지'),
      ),
      findsNothing,
    );

    expect(shared, contains('서준님'));
    expect(shared, contains('https://example.test/checkin'));
  });
  testWidgets('직원이 있어도 근무가 없으면 추가와 지난주 복사를 안내한다', (tester) async {
    final api = FixtureService('one_site');
    for (final p in api.data['/board/week']['people']) {
      p['days'] = List.generate(7, (_) => []);
    }
    api.data['/board/week']['unpublished'] = 0;
    await small(tester, WorkTab(service: api));
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    expect(find.text('이번 주 근무표가 비어 있어요'), findsOneWidget);
    expect(find.text('지난주 그대로 복사'), findsOneWidget);
    expect(find.text('빈자리'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, '근무 추가'), findsOneWidget);
    await tester.tap(find.text('근무 추가'));
    await tester.pumpAndSettle();
    expect(find.text('저장'), findsOneWidget);
  });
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
          expect(find.textContaining('계산 안 된 0건'), findsNothing);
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
    final cell = find.text('9–13').first;
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.text('12/7(월) 민지 · 9–13'), findsOneWidget);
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
    expect(find.text('근무 관리를 시작해 볼까요?'), findsOneWidget);
    expect(find.text('① 직원 1명 넣기'), findsOneWidget);
    expect(find.text('② 근무 1개 넣기'), findsOneWidget);
    expect(find.text('③ 직원에게 맞는 출근 방법 보기'), findsOneWidget);
    expect(find.text('확인할 일 없어요 · 오늘 기록은 저절로 정리돼요'), findsOneWidget);
    expect(find.text('공고로 사람 구하기'), findsOneWidget);
  });
  testWidgets('근무표 7일 · 320폭 빈칸 · 반복 요청', (tester) async {
    final api = FixtureService('one_site');
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('+'), findsNothing);
    expect(tester.takeException(), isNull);
    final empty = find.byKey(const ValueKey('empty-staff-1-1'));
    await tester.ensureVisible(empty);
    await tester.tap(empty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('매주 반복'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(api.bodies['POST /slots']?['repeat_weekdays'], [2, 3]);
  });
  testWidgets('390폭 근무표도 가로 넘침 없음', (tester) async {
    await small(
      tester,
      WorkTab(
        service: FixtureService('four_sites'),
        date: DateTime(2026, 12, 7),
      ),
      width: 390,
    );
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('지난주 복사 확인과 결과', (tester) async {
    final api = FixtureService('one_site');
    api.data['/week/copy'] = {'copied': 2, 'skipped': 1};
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('근무표'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('지난주 그대로 복사'));
    await tester.pumpAndSettle();
    expect(find.text('복사하기'), findsOneWidget);
    await tester.tap(find.text('복사하기'));
    await tester.pumpAndSettle();
    expect(api.bodies['POST /week/copy'], {'monday': '2026-12-07'});
    expect(find.textContaining('2개 복사했어요'), findsOneWidget);
  });
  testWidgets('오늘 눈금 한 번과 밤샘 26시', (tester) async {
    final api = FixtureService('one_site');
    final today = api.data['/board/today'];
    today['axis'] = {'from': '22:00', 'to': '26:00'};
    for (final p in today['sites'][0]['people']) {
      p['start'] = '22:00';
      p['end'] = '02:00';
    }
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    expect(find.text('22'), findsOneWidget);
    expect(find.text('26'), findsOneWidget);
    expect(find.textContaining(RegExp(r'지금 \d')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('출퇴근 상태 알약과 대타 · 사람 버튼', (tester) async {
    final api = FixtureService('one_site');
    api.data['/board/records']['rows'].add({
      'assignment_id': 4,
      'name': '퇴근 누락',
      'start': '09:00',
      'end': '13:00',
      'status': 'missing_out',
      'in_at': '2026-12-07T00:00:00.000Z',
      'out_at': null,
    });
    await small(tester, WorkTab(service: api, date: DateTime(2026, 12, 7)));
    await tester.tap(find.text('출퇴근'));
    await tester.pumpAndSettle();
    expect(find.text('정상'), findsWidgets);
    expect(find.text('결근'), findsWidgets);
    expect(find.text('대타 찾기'), findsWidgets);
    expect(find.text('퇴근 시간 확인'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('사람'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('다른 현장 추가'), 200);
    expect(find.widgetWithText(AppPrimaryButton, '직원 추가'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '다른 현장 추가'), findsOneWidget);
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
