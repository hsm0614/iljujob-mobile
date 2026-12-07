import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';
import 'package:iljujob/presentation/chat/schedule_end_sheet.dart';

class FakeBoard extends AriBoardService {
  final calls = <String>[];
  BoardJson? confirmBody;
  @override
  Future<BoardJson> request(String method, String path, [BoardJson? body]) async {
    calls.add('$method $path');
    if (path.startsWith('/board/week-records')) return {
      'people': [
        {'staff_id': 1, 'name': '민지', 'worked_days': 2, 'work_min': 420, 'days': [
          {'id': 11, 'name': '민지', 'work_date': '2026-11-30', 'start_time': '09:00',
            'end_time': '17:00', 'rec_version': 3, 'confirmable': true, 'reasons': []},
          {'id': 12, 'name': '민지', 'work_date': '2026-12-01', 'start_time': '09:00',
            'end_time': '17:00', 'rec_version': 4, 'confirmable': false,
            'reasons': ['퇴근 누락'], 'overdue': true},
        ]},
      ],
    };
    if (path == '/records/confirm') {
      confirmBody = body;
      return {'confirmed': [{'id': 11, 'rec_version': 4}], 'skipped': []};
    }
    return {};
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));
  testWidgets('지난주 확인은 확인 가능한 기록만 보내고 남은 건수를 알린다', (tester) async {
    final api = FakeBoard();
    await tester.pumpWidget(MaterialApp(home: WeekRecordsScreen(service: api, monday: '2026-11-30')));
    await tester.pumpAndSettle();
    expect(find.text('먼저 볼 것'), findsOneWidget);
    expect(find.textContaining('확인 기한 지남'), findsOneWidget);
    await tester.tap(find.text('나머지 1건 모두 맞아요'));
    await tester.pumpAndSettle();
    expect(api.confirmBody, {'items': [{'id': 11, 'rec_version': 3}]});
    expect(find.textContaining('1건 확인했어요 · 1건은 위에서 봐 주세요'), findsOneWidget);
  });

  testWidgets('그만두기 메뉴는 알바생에게만, 요청 중에는 숨긴다', (tester) async {
    final schedule = WorkSchedule(id: 5, weekdays: const [1], startTime: '09:00', endTime: '18:00');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatRoomMoreMenu(
      isClient: false, schedule: schedule, onQuit: () {}))));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('그만둘게요'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatRoomMoreMenu(
      isClient: false,
      schedule: WorkSchedule(id: 5, weekdays: const [1], startTime: '09:00', endTime: '18:00',
        quit: const {'status': 'notice', 'last_date': '2026-12-11'}), onQuit: () {}))));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('그만둘게요'), findsNothing);
  });

  testWidgets('그만두기 시트는 마지막 근무일과 이유를 전한다', (tester) async {
    String? date, reason;
    final schedule = WorkSchedule(id: 5, weekdays: const [1, 5],
      startTime: '09:00', endTime: '18:00');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ScheduleQuitSheet(
      schedule: schedule, onSend: (d, r) async { date = d; reason = r; }))));
    expect(find.textContaining(keepWords('확인해야')), findsOneWidget);
    expect(find.textContaining('자동'), findsNothing);
    await tester.enterText(find.byType(TextField), '개인 사정');
    await tester.tap(find.text('요청 보내기'));
    await tester.pumpAndSettle();
    expect(date, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    expect(reason, '개인 사정');
  });

  testWidgets('사장님 카드의 알겠어요는 확인 뒤 agree를 보낸다', (tester) async {
    String? answer;
    final schedule = WorkSchedule(id: 5, weekdays: const [1],
      startTime: '09:00', endTime: '18:00',
      quit: const {'status': 'notice', 'last_date': '2026-12-11', 'reason': '이사'});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ScheduleQuitCard(
      schedule: schedule, isClient: true, workerName: '민지', onCancel: () async {},
      onAnswer: (a) async { answer = a; }))));
    expect(find.textContaining('이사'), findsOneWidget);
    await tester.tap(find.text('알겠어요').first);
    await tester.pumpAndSettle();
    expect(find.textContaining(keepWords('지워져요')), findsOneWidget);
    await tester.tap(find.text('알겠어요').last);
    await tester.pumpAndSettle();
    expect(answer, 'agree');
  });

  testWidgets('기록 받기 시트는 기간·묶음과 안내를 보여 준다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RecordExportSheet(service: FakeBoard()))));
    expect(find.text('출퇴근·기본급 참고 기록'), findsOneWidget);
    expect(find.text('지난달'), findsOneWidget);
    expect(find.text('현장별'), findsOneWidget);
    expect(find.textContaining(keepWords('임금명세서가')), findsOneWidget);
  });

  test('CSV 요청 경로는 기간과 묶음을 보낸다', () {
    expect(FakeBoard().exportPath('2026-11-01', '2026-11-30', 'site'),
      '/board/export?from=2026-11-01&to=2026-11-30&by=site');
  });
}
