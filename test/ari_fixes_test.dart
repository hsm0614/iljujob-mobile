import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

// 2a 시뮬 시험 후속(#419): 위치 확인 이름 · 출근 뒤 '출근함'·[못 가요] 숨김·후기는 근무 끝난 뒤 · 오늘 근무 문구 ·
// [어려워요] 한 번 확인·사장님에겐 '거절됨' · 채팅 목록 sort_at
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final today = ymd(DateTime.now());

  WorkConfirmation wc(String status, {String? date, String? acceptedAt}) => WorkConfirmation.fromJson({
    'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
    'work_date': date ?? today, 'start_time': '17:00', 'end_time': '22:00', 'hourly_wage': 12000,
    'status': status, 'accepted_at': acceptedAt,
  });

  Widget host(Widget child, {double width = 390}) => MaterialApp(
    home: Scaffold(body: Center(child: SizedBox(width: width, child: SingleChildScrollView(child: child)))),
  );

  test('출퇴근 방식: gps = 위치 확인', () {
    expect(ariMethodLabel['gps'], '위치 확인');
  });

  group('출근 확인 뒤', () {
    test('오늘 확정 근무 + GPS 출근 → 출근함, 다른 날·제안은 아님', () {
      expect(isArrived(wc('accepted'), checkedIn: true), isTrue);
      expect(isArrived(wc('accepted')), isFalse);
      expect(isArrived(wc('accepted', date: '2099-01-01'), checkedIn: true), isFalse);
      expect(isArrived(wc('proposed'), checkedIn: true), isFalse);
      expect(isArrived(wc('checked_in')), isTrue);
    });

    testWidgets('카드: 출근함·단계 출근, [못 가요] 없음', (t) async {
      await t.pumpWidget(host(
        WorkConfirmationCard(confirm: wc('accepted'), userType: 'worker', checkedIn: true, onWorkerStatus: (_) {}),
        width: 320,
      ));
      expect(find.text('출근함'), findsOneWidget);
      expect(find.text('못 가요'), findsNothing);
      expect(find.textContaining('전날 18시'), findsNothing);
      expect(t.takeException(), isNull);
    });

    test('근무 끝: 지난 날 · 오늘 끝 시각 뒤, 밤샘은 오늘 안 끝남', () {
      final d = DateTime.now();
      DateTime at(int h) => DateTime(d.year, d.month, d.day, h);
      expect(workShiftEnded('2020-01-01', endTime: '22:00'), isTrue);
      expect(workShiftEnded(today, startTime: '17:00', endTime: '22:00', now: at(20)), isFalse);
      expect(workShiftEnded(today, startTime: '17:00', endTime: '22:00', now: at(23)), isTrue);
      expect(workShiftEnded(today, startTime: '22:00', endTime: '02:00', now: at(23)), isFalse);
    });

    testWidgets('채팅 위 줄: 출근 확인만으로는 [후기 남기기]가 없다', (t) async {
      Widget panel({String end = '23:59'}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': today, 'start_time': '00:00', 'end_time': end},
            userType: 'worker',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            checkedIn: true,
            checkinDistanceM: 0,
          ),
        ),
      );
      await t.pumpWidget(panel());
      expect(find.text('출근 확인됐어요 (0m)'), findsOneWidget);
      expect(find.text('후기 남기기'), findsNothing);
    });

    testWidgets('시범 가게 사장님: 근무 끝은 [완료 처리] 대신 [확인] 하나(12-06 §0)', (t) async {
      var opened = false;
      Widget panel({VoidCallback? confirm}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': today, 'start_time': '09:00', 'end_time': '18:00'},
            userType: 'client',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            onMarkCompleted: () {},
            onConfirmRecord: confirm,
          ),
        ),
      );
      await t.pumpWidget(panel(confirm: () => opened = true));
      expect(find.text('근무 끝났어요'), findsNothing);
      await t.tap(find.text('확인'));
      expect(opened, isTrue);
      await t.pumpWidget(panel()); // 아리 배정이 없는 가게는 [근무 끝났어요](누르면 한 번 묻는다)
      expect(find.text('근무 끝났어요'), findsOneWidget);
    });

    testWidgets('근무가 이미 끝난 방: [완료 처리] 대신 [이 사람 쓸게요](12-06 시험)', (t) async {
      var proposed = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '편의점', 'start_date': today, 'start_time': '22:00', 'end_time': '06:00'},
            userType: 'client',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            workDone: true,
            onMarkCompleted: () {},
            onProposeWorkConfirmation: () => proposed = true,
          ),
        ),
      ));
      expect(find.text('근무 끝났어요'), findsNothing);
      await t.tap(find.text('이 사람 쓸게요'));
      expect(proposed, isTrue);
    });

    testWidgets('오늘 확정 근무가 없으면(서버 NO_WORK_TODAY) [출근 확인]이 없다(12-06 §4)', (t) async {
      Widget panel({required bool noWork}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00'},
            userType: 'worker',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            noWorkToday: noWork,
            onCheckin: () {},
          ),
        ),
      );
      await t.pumpWidget(panel(noWork: false));
      expect(find.text('출근 확인'), findsOneWidget);
      await t.pumpWidget(panel(noWork: true));
      expect(find.text('출근 확인'), findsNothing);
    });
  });

  group('문구', () {
    test('오늘 근무면 전날 이야기를 하지 않는다', () {
      expect(workStatusHint(wc('accepted'), 'worker'), isNot(contains('전날')));
      expect(workStatusHint(wc('accepted'), 'client'), isNot(contains('전날')));
      expect(workStatusHint(wc('day_before_confirmed'), 'worker'), isNot(contains('3시간')));
      expect(workStatusHint(wc('accepted', date: '2099-01-01'), 'worker'), contains('전날 18시'));
      expect(acceptedReminderText(today), isNot(contains('전날')));
      expect(acceptedReminderText('2099-01-01'), contains('전날'));
    });

    testWidgets('알바생 단계 첫 칸은 제안 받음, 사장님은 제안 보냄', (t) async {
      await t.pumpWidget(host(WorkConfirmationCard(confirm: wc('proposed', date: '2099-01-01'), userType: 'worker', onAccept: () {}, onReject: () {})));
      expect(find.text('제안 받음'), findsOneWidget);
      await t.pumpWidget(host(WorkConfirmationCard(confirm: wc('proposed', date: '2099-01-01'), userType: 'client')));
      expect(find.text('제안 보냄'), findsOneWidget);
    });

    test('채팅 목록 단계는 채용 제안', () {
      final s = chatStageOf(isWorker: true, workStatus: 'proposed', workDate: '2099-01-01');
      expect(s?.label, '채용 제안 확인 필요');
    });
  });

  group('거절', () {
    testWidgets('[어려워요]는 한 번 확인', (t) async {
      bool? ok;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(onPressed: () async => ok = await confirmDeclineProposal(c), child: const Text('어려워요')),
          ),
        ),
      ));
      await t.tap(find.text('어려워요'));
      await t.pumpAndSettle();
      expect(find.text('이 제안을 거절할까요?'), findsOneWidget);
      expect(find.textContaining(keepWords('감점은 없어요')), findsOneWidget); // 시트 설명은 낱말 단위로 묶인다
      await t.tap(find.text('거절하기'));
      await t.pumpAndSettle();
      expect(ok, isTrue);
    });

    testWidgets('사장님: 수락된 적 없이 취소된 제안은 회색 거절됨', (t) async {
      final declined = wc('cancelled', date: '2099-01-01');
      expect(declined.isDeclinedProposal, isTrue);
      expect(wc('cancelled', acceptedAt: '2026-12-05T06:00:00Z').isDeclinedProposal, isFalse); // 확정 뒤 취소
      await t.pumpWidget(host(WorkConfirmationCard(confirm: declined, userType: 'client')));
      expect(find.text('거절됨'), findsOneWidget);
      expect(find.text('알바생이 이 제안을 어렵다고 했어요.'), findsOneWidget);
    });
  });

  test('채팅 목록: 제안만 있는 방(sort_at 최근)이 위로', () {
    final rooms = [
      {'id': 1, 'last_sent_at': '2026-12-05T05:00:00Z'},
      {'id': 2, 'last_sent_at': '2026-12-05T01:00:00Z', 'sort_at': '2026-12-05T06:00:00Z'},
      {'id': 3, 'last_sent_at': null},
    ]..sort(compareChatRooms);
    expect(rooms.map((r) => r['id']), [2, 1, 3]);
  });
}
