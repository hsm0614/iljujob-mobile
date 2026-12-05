import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/picker_sheets.dart';

// 2b 마지막 시험 후속(#419): 여러 날 고르기 · 하루/합계 금액 · 모두 대기면 '보낼 사람이 없어요' · 목록 '외 N일'
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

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
    expect(proposalPayText(workHours: 5.5, breakMinutes: 30, wage: 10000), '실근로 5.5시간(휴게 30분) · 총 55,000원');
    expect(
      proposalPayText(workHours: 5.5, breakMinutes: 30, wage: 10000, days: 3),
      '실근로 5.5시간(휴게 30분) · 하루 55,000원\n3일 합계 165,000원',
    );
  });

  test('마감 안내 제목: 모두 대기면 보낼 사람이 없어요', () {
    expect(ariClosingTitle(active: 0, held: 2), '보낼 사람이 없어요 (대기 2명)');
    expect(ariClosingTitle(active: 3, held: 1), '나머지 3명에게 마감 안내 보낼까요?');
    expect(ariClosingTitle(active: 1, retry: true), '보내지 못한 1명');
  });

  test('채팅 목록 근무일: 여러 날 묶음은 다가오는 첫날 외 N일', () {
    final now = DateTime(2026, 12, 5, 17);
    final group = {'work_date': '2026-12-08', 'work_dates': ['2026-12-06', '2026-12-07', '2026-12-08']};
    expect(chatWorkDayText(group, now: now), '12/6 외 2일');
    expect(chatWorkDayText({...group, 'work_dates': '2026-12-08,2026-12-06,2026-12-07'}, now: now), '12/6 외 2일');
    expect(chatWorkDayText(group, now: DateTime(2026, 12, 7, 9)), '12/7 외 1일'); // 지난 날은 빼고
    expect(chatWorkDayText(group, now: DateTime(2026, 12, 9)), '12/8'); // 모두 지나면 마지막 날
    expect(chatWorkDayText({'work_date': '2026-11-16'}, now: now), '11/16'); // 하루(서버가 날짜들을 안 줄 때)
    expect(chatWorkDayText({}, now: now), '');
  });
}
