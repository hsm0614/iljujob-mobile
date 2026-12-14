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

  test('아리 꼬리표: 확정 → 출근함 → 끝남, 찍힌 길(앱 확인 없음)은 안 보임(12-06 대표)', () {
    expect([for (final s in ['before', 'working', 'waiting', 'confirmed']) ariStateLabel[s]], ['확정', '출근함', '끝남', '끝남']);
  });

  group('출근 확인 뒤', () {
    test('확정 근무 안내는 다가오는 첫날과 시간을 쓴다', () {
      final first = wc('accepted', date: '2099-12-07');
      final later = wc('accepted', date: '2099-12-09');
      expect(nextAcceptedWork([later, first], now: DateTime(2099, 12, 6))?.workDate, '2099-12-07');
      expect(upcomingWorkLine(first), contains('12월 7일'));
      expect(upcomingWorkLine(first), contains('17:00 · 도착하면 여기서 [출근 확인]'));
      expect(nextAcceptedWork([later, first], now: DateTime(2099, 12, 9))?.workDate, '2099-12-09');
      expect(nextAcceptedWork([first], now: DateTime(2099, 12, 7))?.workDate, '2099-12-07');
    });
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
      DateTime at(int h) => DateTime.utc(d.year, d.month, d.day, h - 9);
      expect(workShiftEnded('2026-12-06', startTime: '22:00', endTime: '06:00', now: DateTime.parse('2026-12-07T05:59:59+09:00')), isFalse);
      expect(workShiftEnded('2026-12-06', startTime: '22:00', endTime: '06:00', now: DateTime.parse('2026-12-07T06:00:00+09:00')), isTrue);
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
          ),
        ),
      );
      await t.pumpWidget(panel());
      expect(find.text('출근했어요'), findsOneWidget);
      expect(find.text('후기 남기기'), findsNothing);
    });

    testWidgets('시범 가게 알바생: 출근 뒤 [퇴근했어요] 하나, 아닌 가게는 그대로(12-06 대표)', (t) async {
      var out = false;
      Widget panel({VoidCallback? clockOut, bool done = false}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': today, 'start_time': '00:00', 'end_time': '23:59'},
            userType: 'worker',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            checkedIn: true,
            workConfirmationStatus: 'checked_in',
            onClockOut: clockOut,
            clockedOut: done,
          ),
        ),
      );
      await t.pumpWidget(panel(clockOut: () => out = true));
      expect(find.text('출근했어요 · 끝나면 눌러 주세요'), findsOneWidget);
      await t.tap(find.text('퇴근했어요'));
      expect(out, isTrue);
      await t.pumpWidget(panel());
      expect(find.text('퇴근했어요'), findsNothing);
      expect(find.text('출근했어요'), findsOneWidget);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ChatRoomJobPanel(
        jobSource: {'title': '홀', 'start_date': today, 'start_time': '00:00', 'end_time': '23:59'},
        userType: 'worker', isConfirmed: true, isCompleted: false, status: 'active', checkedIn: true,
        workConfirmationStatus: 'checked_in', onClockOut: () {}, onGoMyWork: () {},
      )))); // 근무 칸이 있으면 퇴근도 '내 근무'에서(12-07 대표)
      expect(find.text('퇴근했어요'), findsNothing);
      expect(find.text('내 근무'), findsOneWidget);
      await t.pumpWidget(panel(done: true)); // 퇴근 뒤엔 '출근했어요'로 남지 않는다(12-07 07e)
      expect(find.text('퇴근했어요 · 사장님이 확인하면 끝나요'), findsOneWidget);
      expect(find.text('시간 미정'), findsNothing);
    });

    testWidgets('알바생 말: 근무 제안이 왔어요 · 확정됐어요', (t) async {
      Widget panel({bool confirmed = false, String? wc}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: const {'title': '홀', 'start_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00', 'weekdays': '월'},
            userType: 'worker',
            isConfirmed: confirmed,
            isCompleted: false,
            status: 'active',
            workConfirmationStatus: wc,
          ),
        ),
      );
      await t.pumpWidget(panel(wc: 'proposed'));
      expect(find.text('근무 제안이 왔어요 · 아래 카드에서 답해 주세요'), findsOneWidget);
      await t.pumpWidget(panel(confirmed: true, wc: 'accepted'));
      expect(find.text('확정됐어요 · 근무일에 알림이 가요'), findsOneWidget);
    });

    testWidgets('시범 가게 사장님: 채팅엔 [근무 칸] 하나 — 출퇴근 확인·완료는 근무 칸에서(12-07 대표)', (t) async {
      var opened = false;
      Widget panel({VoidCallback? confirm, WorkConfirmation? open}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': today, 'start_time': '09:00', 'end_time': '18:00'},
            userType: 'client',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            onMarkCompleted: () {},
            onConfirmRecord: confirm,
            openWork: open,
            workConfirmationStatus: open?.status,
          ),
        ),
      );
      await t.pumpWidget(panel(confirm: () => opened = true));
      expect(find.text('근무 끝났어요'), findsNothing);
      expect(find.text('확인'), findsNothing);
      await t.tap(find.text('근무 칸'));
      expect(opened, isTrue);
      await t.pumpWidget(panel(confirm: () {}, open: wc('checked_in', date: '2020-01-01')));
      expect(find.text(keepWords('출근했어요 · 출퇴근은 근무 칸에서 확인해요')), findsOneWidget);
      await t.pumpWidget(panel()); // 아리 배정이 없는 가게는 서버를 열기 전까지 [근무 끝났어요] 그대로
      expect(find.text('근무 끝났어요'), findsOneWidget);
    });

    testWidgets('사장님 줄: 대화 수락 대기·오래 답 없는 제안·누르면 근무 시트', (t) async {
      var opened = false;
      Widget panel({String status = 'active', WorkConfirmation? open, VoidCallback? onOpen}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: const {'title': '홀', 'start_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00'},
            userType: 'client',
            isConfirmed: false,
            isCompleted: false,
            status: status,
            workConfirmationStatus: open?.status,
            openWork: open,
            onOpenWork: onOpen,
          ),
        ),
      );
      await t.pumpWidget(panel(status: 'pending'));
      expect(find.text(keepWords('알바생이 대화를 수락하면 바로 채팅할 수 있어요')), findsOneWidget);
      WorkConfirmation proposed(String at) => WorkConfirmation.fromJson({
        'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
        'work_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00', 'hourly_wage': 12000,
        'status': 'proposed', 'proposed_at': at,
      });
      final now = DateTime.now().toUtc();
      String iso(DateTime d) => d.toIso8601String();
      await t.pumpWidget(panel(open: proposed(iso(now.subtract(const Duration(hours: 1)))), onOpen: () => opened = true));
      expect(find.text(keepWords('알바생 수락을 기다리고 있어요')), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);
      await t.tap(find.text(keepWords('알바생 수락을 기다리고 있어요')));
      expect(opened, isTrue);
      await t.pumpWidget(panel(open: proposed(iso(now.subtract(const Duration(hours: 30))))));
      expect(find.text(keepWords('알바생이 아직 답하지 않았어요')), findsOneWidget);
    });

    testWidgets('근무가 이미 끝난 방: [완료 처리] 대신 [채용 제안하기](12-06 시험)', (t) async {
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
      await t.tap(find.text('채용 제안하기'));
      expect(proposed, isTrue);
    });

    testWidgets('서버가 출근을 막으면(can_checkin=false) [출근 확인] 없이 이유 한 줄(12-06 §4·§7-7)', (t) async {
      Widget panel({String? block}) => MaterialApp(
        home: Scaffold(
          body: ChatRoomJobPanel(
            jobSource: {'title': '홀', 'start_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00'},
            userType: 'worker',
            isConfirmed: true,
            isCompleted: false,
            status: 'active',
            checkinBlock: block,
            onCheckin: () {},
          ),
        ),
      );
      await t.pumpWidget(panel());
      expect(find.text('출근 확인'), findsOneWidget);
      for (final (reason, line) in const [
        ('NO_WORK_TODAY', '오늘 근무가 없어요'),
        ('TOO_EARLY', '근무 2시간 전부터 출근할 수 있어요'),
        ('ENDED', '근무 시간이 지났어요'),
        ('SOMETHING_NEW', '지금은 출근할 수 없어요'),
      ]) {
        await t.pumpWidget(panel(block: reason));
        expect(find.text('출근 확인'), findsNothing);
        expect(find.text(line), findsOneWidget);
      }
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
      final eve = DateTime(2099, 1, 1, 19);
      expect(workStatusHint(wc('accepted', date: '2099-01-02'), 'worker', now: eve), isNot(contains('전날')));
      expect(acceptedReminderText('2099-01-02', now: eve), isNot(contains('전날')));
      expect(workStatusHint(wc('accepted', date: '2099-01-02'), 'worker', now: DateTime(2099, 1, 1, 10)), contains('전날 18시'));
    });

    testWidgets('알바생 제안 카드: 총 금액·[할게요]만, 단계·조건 확인·매장 묻기 없음. 사장님은 단계 그대로(12-06 대표)', (t) async {
      await t.pumpWidget(host(WorkConfirmationCard(confirm: wc('proposed', date: '2099-01-01'), userType: 'worker', onAccept: () {}, onReject: () {}), width: 320));
      expect(find.text('근무 제안'), findsOneWidget);
      expect(find.text('답해 주세요'), findsOneWidget);
      expect(find.text('총 54,000원'), findsOneWidget); // 17~22시 12,000원 - 휴게 30분
      expect(find.text('시급 12,000원'), findsOneWidget);
      expect(find.text('할게요'), findsOneWidget);
      expect(find.text('제안 받음'), findsNothing);
      expect(find.text('조건 확인'), findsNothing);
      expect(find.text('매장에 물어보기'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(host(WorkConfirmationCard(confirm: wc('proposed', date: '2099-01-01'), userType: 'client')));
      expect(find.text('제안 보냄'), findsOneWidget);
    });

    test('알바생 말 넷: 답해 주세요 → 확정 → 출근함 → 끝남', () {
      String? s(String w) => chatStageOf(isWorker: true, workStatus: w, workDate: '2099-01-01')?.label;
      expect([s('proposed'), s('day_of_confirmed'), s('checked_in'), s('completed')], ['답해 주세요', '확정', '출근함', '끝남']);
      expect([for (final w in ['proposed', 'accepted', 'checked_in', 'completed']) workPlainLabel(wc(w), worker: true)],
          ['답해 주세요', '확정', '출근함', '끝남']);
      expect(workStatusHint(wc('checked_in'), 'worker'), '출근했어요.');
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
