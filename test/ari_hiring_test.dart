import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';

// 아리 묶음 2b(#419): 지원자 카드(사실·확인 시점·자료 부족, 순위 없음) · 마감 안내 시트 · 여러 날 제안 묶음 카드
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  Widget host(Widget child, {double width = 390}) => MaterialApp(
    home: Scaffold(body: Center(child: SizedBox(width: width, child: SingleChildScrollView(child: child)))),
  );

  group('사실 칸', () {
    test('빈 칸은 자료 부족(값 null), 사장님 질문은 답이 있을 때만', () {
      final f = ariFacts({
        'available': {'value': '12/6 종일', 'source': 'ai_answer', 'as_of': '2026-12-05T06:20:00.000Z'},
        'experience': null,
        'owner_question': null,
        'distance_km': {'value': 2.14, 'as_of': null},
        'attendance': {'attended': 5, 'total': 5, 'as_of': '2026-11-30'},
      });
      expect(f.map((e) => e.label), ['가능 날짜', '경험', '거리', '지난 출근']);
      expect(f[0].value, '12/6 종일');
      expect(f[0].asOf, '12/5 15:20 확인'); // UTC → KST
      expect(f[1].value, isNull);
      expect(f[2].value, '2.1km');
      expect(f[2].asOf, '확인 시점 모름');
      expect(f[3].value, '5번 중 5번 왔어요');
      expect(f[3].asOf, '11/30 근무 기준');
    });

    test('출근 기록 0번은 자료 부족, 사장님 질문 답이 있으면 끼운다', () {
      final f = ariFacts({
        'attendance': {'attended': 0, 'total': 0},
        'owner_question': {'value': '주말 가능', 'as_of': '2026-12-05T00:00:00Z'},
      });
      expect(f.map((e) => e.label), ['가능 날짜', '경험', '사장님 질문', '거리', '지난 출근']);
      expect(f[2].value, '주말 가능');
      expect(f.last.value, isNull);
    });
  });

  group('지원자 카드', () {
    Map<String, dynamic> card({String status = 'waiting', String? reason}) => {
      'worker_id': 2753,
      'name': '김알바',
      'chat_room_id': 3996,
      'applied_at': '2026-12-05T06:08:12.000Z',
      'status': status,
      'ai_status': 'complete',
      'facts': {'available': {'value': '12/6 종일', 'as_of': '2026-12-05T06:20:00.000Z'}},
      'missing': ['experience'],
      'reason': reason,
    };

    testWidgets('빈 사실·이유·확인 시각은 안 보임(12-06), 순위 표시 없음, [채용 제안하기]만(대기로 두기 없음)', (t) async {
      var hired = false;
      await t.pumpWidget(host(AriApplicantCard(
        card: card(),
        onHire: () => hired = true,
        onChat: () {},
      ), width: 320));
      expect(find.text('김알바'), findsOneWidget);
      expect(find.textContaining('12/6 종일'), findsOneWidget); // 확인된 사실은 보임
      expect(find.text('경험'), findsNothing); // 빈 칸은 숨김
      expect(find.textContaining('자료 부족'), findsNothing);
      expect(find.textContaining('추천 이유'), findsNothing);
      expect(find.textContaining('15:20 확인'), findsNothing); // 사실 옆 확인 시각 없음
      expect(find.textContaining('아리 확인 끝'), findsOneWidget);
      expect(find.textContaining('위'), findsNothing); // '1위' 같은 순위 없음
      await t.tap(find.text('채용 제안하기'));
      expect(hired, isTrue);
      expect(find.text('대기로 두기'), findsNothing);
      expect(t.takeException(), isNull); // 320pt 넘침 없음
    });

    testWidgets('추천 이유는 있을 때만, 채용된 사람은 버튼 없음, 사장님이 대화 중 꼬리표 없음', (t) async {
      await t.pumpWidget(host(AriApplicantCard(card: card(reason: '지난 출근 5번 모두 왔어요'), onHire: () {})));
      expect(find.text('추천 이유 · 지난 출근 5번 모두 왔어요'), findsOneWidget);

      await t.pumpWidget(host(AriApplicantCard(card: {...card(status: 'hired'), 'ai_status': 'handed_off'}, onHire: () {})));
      expect(find.text('확정'), findsOneWidget); // 상태 꼬리표만
      expect(find.textContaining('사장님이 대화 중'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, '채용 제안하기'), findsNothing);
    });
  });

  testWidgets('마감 안내 시트: 기본 모두 체크, 사람마다 빼기', (t) async {
    await t.pumpWidget(host(AriClosingSheet(jobId: 1, data: {
      'ready': true,
      'recipients': [
        {'worker_id': 1, 'name': '김알바', 'chat_room_id': 10},
        {'worker_id': 2, 'name': '박알바', 'chat_room_id': 11},
      ],
      'draft': '이번 모집은 마감됐어요.\n— 아리',
    })));
    expect(find.text('다른 지원자 2명에게 마감 알리기'), findsOneWidget);
    expect(find.text('보내기 (2명)'), findsOneWidget);
    await t.tap(find.byType(Checkbox).first);
    await t.pump();
    expect(find.text('보내기 (1명)'), findsOneWidget);
    expect(find.text('대기로 두기'), findsNWidgets(2));
  });

  group('여러 날 제안', () {
    WorkConfirmation wc(int id, String date, {int? group, String status = 'proposed'}) => WorkConfirmation.fromJson({
      'id': id, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1,
      'work_date': date, 'start_time': '09:00', 'end_time': '15:00', 'hourly_wage': 11000,
      'status': status, 'group_id': group,
    });

    test('같은 group_id는 한 묶음(날짜순), 하루짜리는 따로', () {
      final g = groupWorkConfirmations([
        wc(5, '2099-01-01'),
        wc(7, '2099-01-09', group: 6),
        wc(6, '2099-01-07', group: 6),
        wc(8, '2099-01-08', group: 6),
      ]);
      expect(g.map((x) => x.map((c) => c.id).toList()).toList(), [
        [5],
        [6, 8, 7],
      ]);
    });

    testWidgets('알바생: 날짜마다 [할게요] + [모두 할게요], 320pt 넘침 없음', (t) async {
      final items = [wc(6, '2099-01-07', group: 6), wc(7, '2099-01-08', group: 6), wc(8, '2099-01-09', group: 6, status: 'accepted')];
      final accepted = <int>[];
      List<WorkConfirmation>? all;
      await t.pumpWidget(host(
        WorkConfirmationGroupCard(
          items: items,
          userType: 'worker',
          onAccept: (c) => accepted.add(c.id),
          onReject: (_) {},
          onAcceptAll: (open) => all = open,
          cardFor: (c, _) => const SizedBox(),
        ),
        width: 320,
      ));
      expect(find.text('근무 제안 · 3일'), findsOneWidget);
      expect(find.textContaining(') 할게요'), findsNWidgets(2)); // 확정된 날은 버튼 없음
      await t.tap(find.textContaining(') 할게요').first);
      expect(accepted, [6]);
      await t.tap(find.text('모두 할게요 (2일)'));
      expect(all?.map((c) => c.id), [6, 7]);
      expect(t.takeException(), isNull);
    });

    testWidgets('사장님: 답 버튼 없이 날짜별 상태', (t) async {
      await t.pumpWidget(host(WorkConfirmationGroupCard(
        items: [wc(6, '2099-01-07', group: 6), wc(7, '2099-01-08', group: 6)],
        userType: 'client',
        cardFor: (c, _) => const SizedBox(),
      )));
      expect(find.text('할게요'), findsNothing);
      expect(find.textContaining('모두 할게요'), findsNothing);
      expect(find.text('알바생이 날짜마다 답해요. 날짜를 누르면 자세히 볼 수 있어요.'), findsOneWidget);
    });
  });

  test('7일 안 반복 취소는 사실 칸 맨 앞에 — 목록 카드에서도 보이게', () {
    final f = ariFacts({'cancels': {'value': 3}, 'attendance': {'attended': 2, 'total': 2}});
    expect((f.first.label, f.first.value), ('지원 취소', '최근 7일 3번 취소했어요'));
    expect(ariFacts({}).any((x) => x.label == '지원 취소'), isFalse);
  });
}
