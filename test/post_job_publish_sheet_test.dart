// [확인하고 올리기] 시트가 그려지는지 — 12-07 디버그판에서 회색 줄 자리표시(AppSkeletonList)가
// 높이 무한 오류를 내 시트가 통째로 비었다.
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
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';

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

  testWidgets('마지막 단계에서 [확인하고 올리기] 시트가 그려진다', (t) async {
    SharedPreferences.setMockInitialValues({
      'userId': 330,
      'post_job_draft_v1': jsonEncode({
        'q': 5, 'title': '저녁 홀서빙 알바', 'category': '홀서빙', 'majorCat': '음식점·카페',
        'location': '인천 연수구 센트럴로 123', 'locationCity': '인천', 'lat': 37.39, 'lng': 126.64,
        'isShortTerm': true, 'startDate': '2099-01-10', 'endDate': '2099-01-10',
        'startTime': '18:00', 'endTime': '22:00', 'payType': '시급', 'pay': 12000,
      }),
    });
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = const Size(1080, 2340); // 폭 360
    addTearDown(t.view.resetPhysicalSize);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 780), textScaler: TextScaler.linear(1.3)),
          child: const PostJobForm(isRepost: false, existingJob: null),
        ),
      ));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('이어서 작성'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      await t.tap(find.text('확인하고 올리기').last);
      await t.pump(); // 첫 프레임: 이용권 불러오는 중(회색 줄)
      expect(t.takeException(), isNull);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(t.takeException(), isNull);
      expect(find.text('어떻게 올릴까요?'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 15));
    }, () => MockClient((r) async => http.Response('{}', 200)));
  });
}
