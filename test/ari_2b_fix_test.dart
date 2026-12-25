import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/picker_sheets.dart';

// 2b 마지막 시험 후속(#419): 여러 날 고르기 · 하루/합계 금액 · 모두 대기면 '보낼 사람이 없어요' · 목록 '외 N일'
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  test('확인해 주세요 — 최근 7일 답장 대기와 미처리 아리 예약·완료만', () {
    final now = DateTime.utc(2026, 12, 18, 12);
    Map room(String at, {bool replied = false, String last = 'worker'}) =>
        {'job_id': 3308, 'sort_at': at, 'client_replied': replied ? 1 : 0, 'last_sender_type': last};
    expect(chatAwaitingReply(room('2026-12-17T10:03:13.000Z'), now: now), isTrue);
    expect(chatAwaitingReply(room('2026-12-01T10:00:00.000Z'), now: now), isFalse);
    expect(chatAwaitingReply(room('2026-12-17T10:08:54.000Z', replied: true, last: 'client'), now: now), isFalse);
    expect(chatAwaitingReply({...room('2026-12-17T10:03:13.000Z'), 'job_id': 0}, now: now), isFalse);
    final answered = room('2026-12-11T12:00:00Z', replied: true, last: 'bot');
    for (final status in ['queued', 'done']) {
      final ari = {...answered, 'ari_status': status, 'ari_owner_action_at': null};
      expect(chatAwaitingReply(ari, now: now), isTrue);
      for (final change in [
        {'ari_owner_action_at': '2026-12-11T12:01:00Z'},
        {'sort_at': '2026-12-11T11:59:59Z'},
        {'sort_at': null},
        {'job_id': 0},
        {'application_status': 'cancelled'},
        {'application_status': 'completed'},
      ]) {
        expect(chatAwaitingReply({...ari, ...change}, now: now), isFalse, reason: '$change');
      }
    }
    for (final status in ['chat', 'skipped', 'calling', null]) {
      expect(chatAwaitingReply({...answered, 'ari_status': status}, now: now), isFalse);
    }
    expect(chatAwaitingReply({...answered, 'ari_status': 'done', 'ari_owner_action_at': '2026-12-11T12:01:00Z', 'last_sender_type': 'worker'}, now: now), isTrue);
  });

  testWidgets('함께 제안할 날: 누르면 넣고 빼기, 고른 날이 바뀌지 않음, 최대 일수', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    List<DateTime>? got;
    Future<void> open({int max = 14}) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => got = await pickDatesSheet(
              ctx,
              firstDate: DateTime(2030, 1, 1),
              lastDate: DateTime(2030, 1, 31),
              initial: [DateTime(2030, 1, 7)],
              max: max,
            ),
            child: const Text('열기'),
          ),
        ),
      ));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.text('8'));
    await tester.tap(find.text('9'));
    await tester.pump();
    await tester.tap(find.text('7')); // 다시 누르면 뺀다
    await tester.pump();
    await tester.tap(find.text('선택 완료'));
    await tester.pumpAndSettle();
    expect(got, [DateTime(2030, 1, 8), DateTime(2030, 1, 9)]);

    await open(max: 2);
    await tester.tap(find.text('8'));
    await tester.tap(find.text('9')); // 최대 2일 — 안 들어감
    await tester.pump();
    await tester.tap(find.text('선택 완료'));
    await tester.pumpAndSettle();
    expect(got, [DateTime(2030, 1, 7), DateTime(2030, 1, 8)]);
  });

  test('제안 금액: 하루면 총, 여러 날이면 하루 + 합계 줄', () {
    expect(proposalPayText(workHours: 5.5, breakMinutes: 30, wage: 10000), '쉬는 시간 30분 빼고 5.5시간 · 총 55,000원');
    expect(
      proposalPayText(workHours: 5.5, breakMinutes: 30, wage: 10000, days: 3),
      '쉬는 시간 30분 빼고 5.5시간 · 하루 55,000원\n3일 합계 165,000원',
    );
  });

  test('알바생 제안 총액(workTotalPayText): 시급은 휴게 빼고, 2만 원 이상은 일급 그대로, 밤샘', () {
    WorkConfirmation c(int wage, String s, String e) => WorkConfirmation.fromJson({
      'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1, 'work_date': '2099-01-03',
      'start_time': s, 'end_time': e, 'hourly_wage': wage, 'status': 'proposed',
    });
    expect(workTotalPayText(c(12000, '17:00:00', '22:00:00')), '총 54,000원');
    expect(workTotalPayText(c(10000, '22:00', '06:00')), '총 75,000원');
    expect(workTotalPayText(c(70000, '14:30', '18:30')), '총 70,000원');
    expect(workTotalPayText(c(0, '09:00', '18:00')), isNull);
  });

  test('마감 안내 제목: 모두 대기면 보낼 사람이 없어요', () {
    expect(ariClosingTitle(active: 0, held: 2), '보낼 사람이 없어요 (대기 2명)');
    expect(ariClosingTitle(active: 3, held: 1), '다른 지원자 3명에게 마감 알리기');
    expect(ariClosingTitle(active: 1, retry: true), '보내지 못한 1명');
  });

  test('채팅 목록 근무일: 여러 날 묶음은 다가오는 첫날 외 N일', () {
    final now = DateTime(2026, 12, 5, 17);
    final group = {'work_date': '2026-12-08', 'work_dates': ['2026-12-06', '2026-12-07', '2026-12-08']};
    expect(chatWorkDayText(group, now: now), '12/6 외 2일');
    expect(chatWorkDayText({...group, 'work_dates': '2026-12-08,2026-12-06,2026-12-07'}, now: now), '12/6 외 2일');
    expect(chatWorkDayText(group, now: DateTime(2026, 12, 7, 9)), '12/7·12/8'); // 지난 날은 빼고, 이틀이면 둘 다
    expect(chatWorkDayText(group, now: DateTime(2026, 12, 9)), '12/8'); // 모두 지나면 마지막 날
    expect(chatWorkDayText({'work_date': '2026-11-16'}, now: now), '11/16'); // 하루(서버가 날짜들을 안 줄 때)
    expect(chatWorkDayText({}, now: now), '');
  });

  test('여러 날 근무: 첫날 출근 기록이 둘째 날 카드를 도착 전에 출근함으로 만들지 않는다', () {
    final now = DateTime(2026, 12, 7, 8); // 둘째 날 아침, 아직 도착 전
    final day2 = WorkConfirmation.fromJson({
      'id': 2, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1, 'group_id': 7,
      'work_date': '2026-12-07', 'start_time': '09:00', 'end_time': '15:00', 'hourly_wage': 10320,
      'status': 'accepted',
    });
    const old = {'message': 'CHECKIN_STATUS', 'status': 'success'};
    final yesterdayOnly = {...old, 'checked_in_today': false, 'checkin_date': '2026-12-06'};
    final today = {...old, 'checked_in_today': true, 'checkin_date': '2026-12-07'};
    expect(isArrived(day2, checkedIn: checkedInFromStatus(yesterdayOnly), now: now), isFalse);
    expect(isArrived(day2, checkedIn: checkedInFromStatus(today), now: now), isTrue);
    expect(checkedInFromStatus(old), isTrue); // 필드 없는 옛 응답은 예전대로
    expect(checkedInFromStatus({'message': 'CHECKIN_STATUS', 'status': 'none'}), isFalse);
  });
}
