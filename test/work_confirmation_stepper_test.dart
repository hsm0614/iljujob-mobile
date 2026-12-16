import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart' show AppPressScale;

// 근무 카드(묶음 2a): 제안 보냄 → 답 기다림 → 확정 → 출근 → 완료, 지난 제안은 회색·버튼 없음
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  WorkConfirmation wc(String status, {String workDate = '2099-01-02', bool expired = false, String? contract}) =>
      WorkConfirmation.fromJson({
        'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
        'work_date': workDate, 'start_time': '09:00', 'end_time': '18:00', 'hourly_wage': 10320,
        'status': status, 'expired': expired, 'contract_status': contract,
      });

  Widget host(WorkConfirmation c, {String userType = 'client', double width = 390}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: WorkConfirmationCard(confirm: c, userType: userType, onAccept: () {}, onReject: () {}),
          ),
        ),
      ),
    ),
  );

  // 버튼 누름 효과(AppPressScale)의 AnimatedScale은 단계 체크가 아니다
  int checks(WidgetTester t) => find.byType(AnimatedScale).evaluate()
      .where((e) => (e.widget as AnimatedScale).scale == 1 && e.findAncestorWidgetOfExactType<AppPressScale>() == null)
      .length;

  test('상태 → 단계', () {
    expect(wc('proposed').progressStep, 1); // 제안 보냄 끝, 수락 대기 중
    for (final s in ['accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed']) {
      expect(wc(s).progressStep, 2, reason: s);
    }
    expect(wc('checked_in').progressStep, 3);
    expect(wc('completed').progressStep, 4);
    expect(wc('cancelled').progressStep, -1);
  });

  test('만료: 서버 expired 또는 지난 근무일의 제안만', () {
    expect(wc('proposed', expired: true).isExpiredProposal, isTrue);
    expect(wc('proposed', workDate: '2020-01-01').isExpiredProposal, isTrue);
    expect(wc('proposed').isExpiredProposal, isFalse);
    expect(wc('accepted', expired: true).isExpiredProposal, isFalse); // 확정된 근무는 만료로 안 본다
    expect(wc('proposed', expired: true).progressStep, -1);
  });

  testWidgets('제안 → 수락: 체크가 하나 늘어난다', (t) async {
    await t.pumpWidget(host(wc('proposed')));
    await t.pumpAndSettle();
    expect(checks(t), 1);

    await t.pumpWidget(host(wc('accepted')));
    await t.pump(const Duration(milliseconds: 60)); // (12-14 움직임 280ms로 줄어 200→60) 차오르는 중엔 아직 안 늘었다
    expect(checks(t), 1);
    await t.pumpAndSettle();
    expect(checks(t), 2);
    final label = t.widgetList<Text>(find.text('확정')).firstWhere((w) => w.style?.fontWeight == FontWeight.w700 && w.style?.color == const Color(0xff191f28));
    expect(label.style?.fontWeight, FontWeight.w700);
    final dots = t.widgetList<AnimatedContainer>(find.byType(AnimatedContainer));
    expect(dots.where((w) => w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == label.style?.color), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testWidgets('알바생 제안 카드: [어려워요]/[할게요], 감점 없음 안내 (320pt)', (t) async {
    await t.pumpWidget(host(wc('proposed'), userType: 'worker', width: 320));
    await t.pumpAndSettle();
    expect(find.text('어려워요'), findsOneWidget);
    expect(find.text('할게요'), findsOneWidget);
    expect(find.textContaining('감점은 없어요'), findsOneWidget);
    expect(find.textContaining('매너 −3점·활동 −15점'), findsOneWidget); // 감점 안내는 [할게요] 아래(12-06 대표)
    expect(t.takeException(), isNull);
  });

  testWidgets('계약서가 붙은 제안은 [동의하고 할게요]', (t) async {
    await t.pumpWidget(host(wc('proposed', contract: 'client_signed'), userType: 'worker', width: 320));
    await t.pumpAndSettle();
    expect(find.text('동의하고 할게요'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('지난 제안: 회색 "지난 제안", 버튼·단계 없음', (t) async {
    await t.pumpWidget(host(wc('proposed', expired: true), userType: 'worker'));
    await t.pumpAndSettle();
    expect(find.text('지난 제안'), findsOneWidget);
    expect(find.text('할게요'), findsNothing);
    expect(find.text('답 기다림'), findsNothing);
  });
}
