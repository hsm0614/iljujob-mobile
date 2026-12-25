import 'dart:convert';
import 'dart:io';
import 'package:iljujob/main.dart' show MyApp;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/screens/worker_calendar_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_my_page_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/client_my_page_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('ko_KR');
    final fonts = FontLoader('NotoSansKR');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      fonts.addFont(rootBundle.load('assets/fonts/NotoSansKRStd-$w.ttf'));
    }
    await fonts.load();
    for (final pair in [
      ('Roboto', 'assets/fonts/NotoSansKRStd-Regular.ttf'),
      ('Ahem', 'assets/fonts/NotoSansKRStd-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Jalnan2TTF', 'assets/fonts/Jalnan2TTF.ttf'),
    ]) {
      await (FontLoader(pair.$1)..addFont(rootBundle.load(pair.$2))).load();
    }
  });
  final nextWeek = DateTime.now()
      .add(const Duration(days: 7))
      .toIso8601String()
      .substring(0, 10);
  final job = {
    'id': 3,
    'client_id': 2,
    'title': '행사장 홀 서빙',
    'company_name': '일주 식당',
    'pay': '90000',
    'pay_type': '일급',
    'location': '서울 강남구',
    'start_date': nextWeek,
    'end_date': nextWeek,
    'start_time': '09:00',
    'end_time': '18:00',
    'status': 'active',
  };
  final screens = <String, Widget>{
    'worker_home': const HomeMainScreen(),
    'detail': JobDetailScreen(job: Job.fromJson(job)),
    'calendar': const WorkerCalendarScreen(),
    'worker_my': WorkerMyPageScreen(onGoCalendar: () {}),
    'client_home': ClientHomeScreen(api: AiApi('https://example.invalid')),
    'applicants': const ApplicantManagementScreen(),
    'client_my': const ClientMyPageScreen(),
    'chat': ChatRoomScreen(chatRoomId: 1, jobInfo: job),
  };
  final expectedText = {
    'worker_home': '지원하기',
    'detail': '공고 상세',
    'calendar': '공고별 정산',
    'worker_my': '412,000원',
    'client_home': '공고 올리기',
    'applicants': '김일주',
    'client_my': '3개',
    'chat': '메시지 입력',
  };
  for (final screen in screens.entries) {
    testWidgets('320×640 큰 글씨 — ${screen.key}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({
        'accessToken': 't',
        'clientId': 1,
        'userId': 1,
        'userType':
            screen.key.startsWith('client') || screen.key == 'applicants'
                ? 'client'
                : 'worker',
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('flutter.baseflow.com/geolocator'),
            (call) async => false,
          );
      final client = MockClient((r) async {
        final data = switch (r.url.path) {
          '/api/job/jobs' => [job],
          '/api/job/my-jobs' => {
            'jobs': [job],
            'pagination': {'totalPages': 1, 'totalCount': 1},
          },
          '/api/applicants/by-client/1' => {
            'jobs': [
              {
                'job_id': 3,
                'job_title': '행사장 홀 서빙',
                'job_status': 'active',
                'applicants': [
                  {'worker_id': 1, 'worker_name': '김일주'},
                ],
              },
            ],
          },
          '/api/worker/settlement-summary' => {
            'completedAmount': 412000,
            'expectedAmount': 130000,
            'completedCount': 6,
          },
          '/api/pass/remain' => {'instant': 3},
          '/api/subscription/status' => {'active': false},
          '/api/worker/activity-score' => {'grade': 'A', 'total_score': 72},
          '/api/chat/messages' => [
            {'id': 1, 'sender': 'client', 'message': '내일 아홉 시에 만나요'},
          ],
          '/api/worker-sessions/month' => {
            'items': [
              {
                'id': 1,
                'source': 'manual',
                'work_date': DateTime.now().toIso8601String().substring(0, 10),
                'title': '식당 홀 서빙',
                'pay': 90000,
                'start_time': '09:00',
                'end_time': '18:00',
                'status': 'scheduled',
              },
            ],
          },
          '/api/job/check-applied' => {'applied': false},
          '/api/work-confirmation/room/1' ||
          '/api/apply/my-jobs' ||
          '/api/banners' => [],
          _ => {'items': [], 'messages': [], 'count': 1},
        };
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      await HttpOverrides.runZoned(
        () => http.runWithClient(() async {
          await t.pumpWidget(
            MaterialApp(
              theme: AppTheme.theme,
              builder: MyApp.applyTextScale,
              home: screen.value,
            ),
          );
          for (var frame = 0; frame < 20; frame++) {
            await t.pump(const Duration(milliseconds: 200));
          }
          expect(
            MediaQuery.textScalerOf(
              t.element(find.byType(screen.value.runtimeType)),
            ).scale(10),
            13,
          );
          expect(find.textContaining(expectedText[screen.key]!, findRichText: true), findsWidgets);
          final scroll = find.byType(Scrollable);
          if (scroll.evaluate().isNotEmpty) {
            await t.drag(scroll.first, const Offset(0, -360));
            await t.pump(const Duration(milliseconds: 400));
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 31));
        }, () => client),
        createHttpClient: _OfflineSockets().createHttpClient,
      );
    });
  }
}

class _OfflineSockets extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.connectionFactory =
        (uri, proxyHost, proxyPort) async =>
            throw const SocketException('offline');
    return client;
  }
}
