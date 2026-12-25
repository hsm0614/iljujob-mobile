import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

// 12-06 §7: 작은 안드로이드(폭 320·글씨 1.15배)에서 채팅 버튼 글자가 두 줄로 깨지지 않는다 ·
// 계약서 붙은 제안은 고정 카드에서 '동의하고 할게요' · [퇴근했어요] 한 번 묻기 · 4시간 미만 근무는 쉰 시간 안 묻기
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  Widget small(Widget child, {double scale = 1.15}) => MaterialApp(
    theme: AppTheme.theme,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: 320, child: child))),
      ),
    ),
  );

  /// 버튼 글자가 한 줄로 그려졌나: 줄 넘침 없음 · 높이가 한 줄
  void expectOneLine(WidgetTester t, String label) {
    final f = find.text(label);
    expect(f, findsOneWidget, reason: label);
    final p = t.renderObject<RenderParagraph>(f);
    expect(p.didExceedMaxLines, isFalse, reason: label);
    final fontSize = p.text.style?.fontSize ?? 14;
    expect(p.size.height, lessThan(p.textScaler.scale(fontSize) * 2), reason: '$label 두 줄');
  }

  WorkConfirmation wc(String status, {String? contract}) => WorkConfirmation.fromJson({
    'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
    'work_date': '2099-01-01', 'start_time': '17:00', 'end_time': '22:00', 'hourly_wage': 12000,
    'status': status, 'contract_status': contract,
  });

  ChatRoomJobPanel panel(String userType, {VoidCallback? clockOut, VoidCallback? confirm}) => ChatRoomJobPanel(
    jobSource: {'title': '홀 서빙', 'start_date': DateTime.now().toIso8601String().substring(0, 10), 'end_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00'},
    userType: userType,
    isConfirmed: true,
    isCompleted: false,
    status: 'active',
    checkedIn: clockOut != null,
    onCheckin: () {},
    onClockOut: clockOut,
    onConfirmRecord: confirm,
  );

  testWidgets('폭 320·글씨 1.15: 고정 카드(계약서)·알바생 줄·사장님 줄 버튼이 한 줄', (t) async {
    await t.pumpWidget(small(PinnedWorkCard(
      group: [wc('proposed', contract: 'client_signed')],
      userType: 'worker',
      onOpen: (_) {},
      onAccept: () {},
      onReject: () {},
    )));
    expect(t.takeException(), isNull);
    expect(find.text('할게요'), findsNothing);
    expect(find.text(keepWords('근로계약서가 함께 왔어요 · 누르면 본인인증 후 서명해요')), findsOneWidget);
    expect(find.text('총 54,000원'), findsOneWidget);
    expectOneLine(t, '동의하고 할게요');
    expectOneLine(t, '어려워요');

    await t.pumpWidget(small(PinnedWorkCard(group: [wc('proposed')], userType: 'worker', onOpen: (_) {}, onAccept: () {}, onReject: () {})));
    expect(t.takeException(), isNull);
    expect(find.textContaining('근로계약서'), findsNothing);
    expectOneLine(t, '1/1(목) 할게요');

    await t.pumpWidget(small(panel('worker')));
    expect(t.takeException(), isNull);
    expectOneLine(t, '출근 확인');

    await t.pumpWidget(small(panel('worker', clockOut: () {})));
    expect(t.takeException(), isNull);
    expectOneLine(t, '퇴근했어요');

    await t.pumpWidget(small(panel('client', confirm: () {})));
    expect(t.takeException(), isNull);
    expectOneLine(t, '근무 칸'); // 12-07: 채팅엔 근무 칸 길만
  });

  testWidgets('폭 320에서 출근 대기는 버튼을 대신하고 큰 글씨에서도 사장님 결정은 한 줄', (t) async {
    final request = {'id': 7, 'state': 'pending', 'reason': '거리 밖', 'requested_at': '2026-12-06T00:03:00Z'};
    await t.pumpWidget(small(ChatRoomJobPanel(
      jobSource: const {'title': '홀 서빙'}, userType: 'worker', isConfirmed: true,
      isCompleted: false, status: 'active', checkedIn: false, checkinRequest: CheckinRequest.fromJson(request),
    )));
    expect(find.text('출근 확인'), findsNothing);
    expect(find.text('09:03에 출근 요청했어요 · 사장님 확인을 기다려요'), findsOneWidget);
    final work = WorkConfirmation.fromJson({
      'id': 1, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
      'work_date': '2099-01-01', 'start_time': '09:00', 'end_time': '18:00',
      'status': 'accepted', 'checkin_request': request,
    });
    await t.pumpWidget(small(SingleChildScrollView(child: WorkConfirmationCard(confirm: work, userType: 'client')), scale: 1.6));
    expectOneLine(t, '출근 맞아요');
    expectOneLine(t, '거절');
    expect(t.takeException(), isNull);
  });

  testWidgets('[퇴근했어요]는 한 번 묻는다 — [아직이요]면 아무것도 안 남긴다', (t) async {
    bool? result;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showAriClockOut(context, 1),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('지금 퇴근할까요?'), findsOneWidget);
    expect(find.text('퇴근했어요'), findsOneWidget);
    await t.tap(find.text('아직이요'));
    await t.pumpAndSettle();
    expect(result, isFalse);
  });

  test('퇴근 대상 근무 시간 창: 시작 2시간 전 ~ 끝, 밤샘은 다음 날 끝까지', () {
    DateTime at(int d, int h, [int m = 0]) => DateTime.utc(2026, 12, d, h - 9, m);
    bool w(String s, String e, DateTime now) => inShiftWindow('2026-12-06', startTime: s, endTime: e, now: now);
    expect(w('09:00', '18:00', at(6, 6, 59)), isFalse);
    expect(w('09:00', '18:00', at(6, 7)), isTrue);
    expect(w('09:00', '18:00', at(6, 18)), isFalse);
    expect(w('09:00', '18:00', at(6, 18, 1)), isFalse);
    expect(w('22:00', '06:00', at(7, 2)), isTrue);
    expect(w('22:00', '06:00', at(7, 7)), isFalse);
  });

  test('쉰 시간은 4시간 이상 근무만 묻는다(밤샘 포함)', () {
    bool b(String s, String e) => ariNeedsBreak({'start_time': s, 'end_time': e});
    expect(b('09:00', '12:59'), isFalse);
    expect(b('09:00', '13:00'), isTrue);
    expect(b('23:00', '01:00'), isFalse);
    expect(b('22:00', '06:00'), isTrue);
    expect(ariNeedsBreak(const {}), isTrue);
  });

  test('AI 빠른 답장은 존댓말만 칩으로(12-06 대표 반말)', () {
    expect(['내일 9시에 와 주세요!', '감사합니다 :)', '혹시 경험 있으신가요?', '내일 올 수 있어?', '확인해볼게'].where(isPoliteKo).toList(),
        ['내일 9시에 와 주세요!', '감사합니다 :)', '혹시 경험 있으신가요?']);
  });
}
