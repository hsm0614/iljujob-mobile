import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FixtureChat extends ChatRoomController {
  FixtureChat() : super(chatRoomId: 1, jobInfo: {'title': '홀서빙', 'client_company_name': '달빛식당'});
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
      expect(find.textContaining('오늘 18시 근무'), findsOneWidget);
      expect(find.byType(ChatRoomJobPanel), findsNothing);
      expect(find.byType(PinnedWorkCard), findsNothing);
      expect(
        t.getBottomLeft(find.text('내일 뵐게요')).dy,
        lessThanOrEqualTo(t.getTopLeft(find.byType(TextField)).dy),
      );
      expect(
        t.getTopLeft(find.text('내일 뵐게요')).dy,
        greaterThanOrEqualTo(t.getBottomLeft(find.textContaining('오늘 18시 근무')).dy),
      );
      expect(t.getBottomLeft(find.byType(TextField)).dy, lessThanOrEqualTo(380));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.byType(ChatRoomJobPanel), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
