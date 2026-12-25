import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/chat_room_helpers.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FixtureChat extends ChatRoomController {
  FixtureChat([Map<String, dynamic>? info]) : super(chatRoomId: 1, jobInfo: info ?? {'title': '홀서빙', 'client_company_name': '달빛식당'});
  @override
  Future<void> init() async {}
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));
  for (final role in ['worker', 'client']) {
    testWidgets('320pt $role 첨부 버튼 선택지', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final chat = FixtureChat()
        ..userType = role
        ..isLoading = false
        ..isLoadingJobInfo = false
        ..status = 'active';
      addTearDown(chat.dispose);
      await t.pumpWidget(MaterialApp(home: ChangeNotifierProvider<ChatRoomController>.value(
        value: chat, child: ChatRoomView(jobInfo: chat.jobInfo),
      )));
      await t.pumpAndSettle();
      expect(find.byTooltip('첨부하기'), findsOneWidget);
      // 12-16: 사장님은 입력칸 아래 판(바텀시트 아님), 알바생은 바로 사진첩이라 여기서 누르지 않는다
      if (role == 'client') {
        await t.tap(find.byTooltip('첨부하기'));
        await t.pumpAndSettle();
        expect(find.text('사진'), findsOneWidget);
        expect(find.text('내 번호'), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
  for (final role in ['worker', 'client']) {
    testWidgets('320×640 $role 채팅에서 키보드 260 위에 마지막 메시지와 입력창이 함께 보인다', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final chat =
          FixtureChat()
            ..userType = role
            ..isLoading = false
            ..isLoadingJobInfo = false
            ..messages = [
              {'id': 1, 'sender': 'client', 'message': '내일 뵐게요'},
            ]
            ..workConfirmations = [
              WorkConfirmation.fromJson({
                'id': 1,
                'job_id': 1,
                'worker_id': 1,
                'client_id': 1,
                'chat_room_id': 1,
                'status': 'accepted',
                'start_time': '18:00',
                'end_time': '22:00',
                'work_date': DateTime.now().toIso8601String().split('T').first,
              }),
            ];
      addTearDown(chat.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<ChatRoomController>.value(
            value: chat,
            child: ChatRoomView(jobInfo: chat.jobInfo),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(ChatRoomJobPanel), findsOneWidget);
      await t.tap(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      // 사장님은 쓰는 중에도 공고 줄(버튼 포함)을 둔다(12-16), 알바생은 한 줄 요약
      final top = role == 'client' ? find.byType(ChatRoomJobPanel) : find.textContaining('오늘 18시 근무');
      expect(top, findsOneWidget);
      expect(find.byType(ChatRoomJobPanel), role == 'client' ? findsOneWidget : findsNothing);
      expect(find.byType(PinnedWorkCard), findsNothing);
      expect(
        t.getBottomLeft(find.text('내일 뵐게요')).dy,
        lessThanOrEqualTo(t.getTopLeft(find.byType(TextField)).dy),
      );
      expect(
        t.getTopLeft(find.text('내일 뵐게요')).dy,
        greaterThanOrEqualTo(t.getBottomLeft(top).dy),
      );
      expect(t.getBottomLeft(find.byType(TextField)).dy, lessThanOrEqualTo(380));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.byType(ChatRoomJobPanel), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('알바생 말이 가능하다고 들리나(제안 권유)', () {
    for (final yes in ['네, 가능합니다. 9시까지 바로 가면 될까요?', '네', '넵!', '할게요', '내일 갈게요', '좋아요', '괜찮아요', '네 가능해요', '넵 갈게요', '좋아요!', '네 가능해요! 혹시 주차 되나요?']) {
      expect(looksLikeYes(yes), isTrue, reason: yes);
    }
    for (final no in ['불가능해요', '그날은 안 돼요', '어려울 것 같아요', '못 가요', '주말도 가능한가요?', '주차는 어디에 하면 될까요?', '하네요', '',
        '오늘은 가능하지 않아요', '네, 취소할게요', '안 될 것 같아요', '안될 것 같아요', '괜찮지 않아요', '그날은 못 와요',
        '안 갈게요', '안갈게요', '저는 안 할게요', '시급 인상 가능해요?', '네?', '주말도 괜찮을까요?']) {
      expect(looksLikeYes(no), isFalse, reason: no);
    }
  });

  group('사장님 입력창 위 제안 권유(12-16)', () {
    Future<FixtureChat> open(WidgetTester t, {String last = '네, 가능합니다. 9시까지 바로 가면 될까요?', List<WorkConfirmation> work = const []}) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final chat = FixtureChat({'title': '홀서빙', 'user_name': '정하늘'})
        ..userType = 'client'
        ..isLoading = false
        ..isLoadingJobInfo = false
        ..status = 'active'
        ..messages = [
          {'id': 1, 'sender': 'client', 'message': '내일 9시부터 가능하세요?'},
          {'id': 2, 'sender': 'worker', 'message': last},
        ]
        ..workConfirmations = work;
      addTearDown(chat.dispose);
      await t.pumpWidget(MaterialApp(home: ChangeNotifierProvider<ChatRoomController>.value(
        value: chat, child: ChatRoomView(jobInfo: chat.jobInfo),
      )));
      await t.pumpAndSettle();
      return chat;
    }

    testWidgets('가능하다는 말에 한 줄 → [나중에]면 이 방에서 다시 안 뜬다', (t) async {
      SharedPreferences.setMockInitialValues({});
      await open(t);
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsOneWidget);
      expect(find.text('제안하기'), findsOneWidget);
      expect(find.text('근무 제안'), findsOneWidget); // 공고 줄 버튼도 그대로
      expect(t.takeException(), isNull);
      await t.tap(find.text('나중에'));
      await t.pumpAndSettle();
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool('propose_nudge_off_1'), isTrue);
      await t.pumpWidget(const SizedBox());
      await open(t); // 다시 들어와도
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing);
    });

    testWidgets('키보드를 열어도 공고 줄 [근무 제안]은 남고, 권유 한 줄만 숨는다', (t) async {
      SharedPreferences.setMockInitialValues({});
      await open(t);
      await t.tap(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      expect(find.text('근무 제안'), findsOneWidget);
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing);
      expect(t.getBottomLeft(find.text('근무 제안')).dy, lessThan(t.getTopLeft(find.byType(TextField)).dy));
      expect(t.takeException(), isNull);
    });

    testWidgets('가능하다는 말이 아니거나 제안이 이미 있으면 안 뜬다', (t) async {
      SharedPreferences.setMockInitialValues({});
      await open(t, last: '주차는 어디에 하면 될까요?');
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await open(t, work: [
        WorkConfirmation.fromJson({
          'id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1, 'chat_room_id': 1, 'status': 'proposed',
          'start_time': '09:00', 'end_time': '18:00', 'work_date': '2099-01-01',
        }),
      ]);
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing);
      expect(find.text('제안 보냄'), findsOneWidget); // 앱바 칩
      expect(find.text('제안 확인'), findsOneWidget); // 공고 줄 버튼
      expect(t.takeException(), isNull);
    });
  });

  for (final width in [320.0, 340.0, 360.0]) {
    testWidgets('${width.toInt()}pt·1.3배 사장님 + 판: 수락 뒤 계약서 줄이 맨 위, 도구 이름이 넘치지 않는다', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final chat = FixtureChat({'title': '홀서빙', 'user_name': '정하늘'})
        ..userType = 'client'
        ..isLoading = false
        ..isLoadingJobInfo = false
        ..status = 'active'
        ..isConfirmed = true
        ..messages = [
          {'id': 1, 'sender': 'worker', 'message': '할게요'},
        ]
        ..workConfirmations = [
          WorkConfirmation.fromJson({
            'id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1, 'chat_room_id': 1, 'status': 'accepted',
            'start_time': '09:00', 'end_time': '18:00', 'work_date': '2099-01-01',
          }),
        ];
      addTearDown(chat.dispose);
      await t.pumpWidget(MaterialApp(home: ChangeNotifierProvider<ChatRoomController>.value(
        value: chat, child: ChatRoomView(jobInfo: chat.jobInfo),
      )));
      await t.pumpAndSettle();
      expect(find.text('근무 확정'), findsOneWidget); // 앱바 상태 칩
      expect(find.text('정하늘 님이 가능하다고 했어요'), findsNothing); // 확정 뒤엔 권유 없음
      // ＋를 열기 전에도 입력창 위 한 줄로 계약서(12-16 사용성 검사)
      expect(find.text('정하늘 님이 1/1(목) 근무를 수락했어요'), findsOneWidget);
      expect(find.text('계약서 보내기'), findsOneWidget);
      if (width == 320) {
        await t.tap(find.text('나중에'));
        await t.pumpAndSettle();
        expect(find.text('정하늘 님이 1/1(목) 근무를 수락했어요'), findsNothing);
        expect((await SharedPreferences.getInstance()).getBool('contract_nudge_off_1'), isTrue);
        await t.pump(const Duration(seconds: 5)); // 안내 스낵바가 ＋ 버튼을 덮지 않게
        await t.pumpAndSettle();
      }
      await t.tap(find.byTooltip('첨부하기'));
      await t.pumpAndSettle();
      expect(find.text('계약서 보내기'), findsOneWidget);
      expect(find.text('정하늘 님이 1/1(목) 근무를 수락했어요'), findsOneWidget);
      expect(find.text('다른 날 제안'), findsOneWidget);
      expect(t.getTopLeft(find.text('계약서 보내기')).dy, lessThan(t.getTopLeft(find.text('사진')).dy));
      expect(t.takeException(), isNull);
    });
  }
}
