// 320pt 폭 · 글자 1.3배에서 핵심 부품이 넘치지 않는지(공고 카드·사장님 공고 줄·게시 시트).
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import 'package:iljujob/widget/job_list_tile.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('ko_KR');
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    for (final m in ['logEvent', 'setUserId', 'setUserProperty']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
        'dev.flutter.pigeon.firebase_analytics_platform_interface.FirebaseAnalyticsHostApi.$m',
        (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
      );
    }
  });

  void small(WidgetTester t) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }

  testWidgets('320pt·1.3배: 알바생 홈 공고 카드(긴 이름·협의·당일지급)', (t) async {
    small(t);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: ListView(children: [
          JobListTile(
            company: '아주아주긴회사이름을가진식당 평택점', location: '경기 평택시 비전동', distance: '12.4km',
            pay: '120,000원', payType: '일급', negotiablePay: false, sameDayPay: true,
            title: '주말 홀서빙 및 주방 보조 급구합니다 초보 환영', schedule: '오늘 · 09:00 ~ 18:00',
            onApply: () {}, onTap: () {},
          ),
          JobListTile(
            company: '', location: '서울', pay: '', payType: '시급', negotiablePay: true,
            title: '짧은 공고', onTap: () {},
          ),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  // 12-16: 5단계 바를 없애고 회색 칸 한 줄 + 오른쪽 버튼 하나 — 상태마다 긴 공고명·야간 시간에서도 넘치지 않는다
  testWidgets('320pt·1.3배: 사장님 공고 줄 상태별 버튼', (t) async {
    small(t);
    Widget bar({bool confirmed = false, String? open, bool workDone = false, VoidCallback? notice}) => ChatRoomJobPanel(
          jobSource: const {
            'title': '연남동 팝업스토어 음료 서빙과 행사 보조 아주 긴 공고 이름', 'pay': '120000', 'pay_type': '일급',
            'start_date': '2099-12-21', 'start_time': '22:00', 'end_time': '07:00',
          },
          userType: 'client', isConfirmed: confirmed, isCompleted: false, status: 'active',
          workConfirmationStatus: open, workDone: workDone, onCloseNotice: notice,
          onProposeWorkConfirmation: () {}, onOpenWork: () {}, onMarkCompleted: () {},
        );
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: Column(children: [
          bar(),
          bar(open: 'proposed'),
          bar(confirmed: true, open: 'accepted'),
          bar(confirmed: true, open: 'accepted', notice: () {}),
          bar(workDone: true),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('근무 제안'), findsNWidgets(2));
    expect(find.text('제안 확인'), findsOneWidget);
    // 오른쪽 버튼 [근무 보기] 1 + 버튼이 다른 것(근무 제안·마감 안내·끝난 방)일 때 아래 작은 '근무 보기' 3(12-16 출시 전 검사)
    expect(find.text('근무 보기'), findsNWidgets(4));
    expect(find.text('마감 안내'), findsOneWidget);
    expect(find.textContaining('12/21(월) 22:00~07:00(익일)'), findsWidgets);
  });

  testWidgets('320pt·1.3배: 공고 올리기 [확인하고 올리기] 시트', (t) async {
    SharedPreferences.setMockInitialValues({
      'userId': 330,
      'post_job_draft_v1': jsonEncode({
        'q': 5, 'title': '저녁 홀서빙 알바', 'category': '홀서빙', 'majorCat': '음식점·카페',
        'location': '인천 연수구 센트럴로 123', 'locationCity': '인천', 'lat': 37.39, 'lng': 126.64,
        'isShortTerm': true, 'startDate': '2099-01-10', 'endDate': '2099-01-10',
        'startTime': '18:00', 'endTime': '22:00', 'payType': '시급', 'pay': 12000,
      }),
    });
    small(t);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: const PostJobForm(isRepost: false, existingJob: null),
      ));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('이어서 작성'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('다 적었어요').last);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(t.takeException(), isNull);
      expect(find.text('어떻게 올릴까요?'), findsOneWidget);
      expect(find.text('아리가 먼저 물어봐요').hitTestable(), findsOneWidget);
      expect(find.text('지원자가 오면 2분 전화로 가능한 날짜·경험을 물어보고 결과를 알림으로 드려요'), findsOneWidget);
      await t.tap(find.byType(Switch).hitTestable().last);
      await t.pumpAndSettle();
      expect(find.text('아리 전화 꺼짐'), findsOneWidget);
      expect(find.text('지원자에게 직접 답장해 주세요'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 15));
    }, () => MockClient((r) async => http.Response(r.url.path.endsWith('/phone-interviews/me') ? '{"available":true}' : '{}', 200)));
  });
}
