import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 공고 상세 첫 화면: 급여·날짜·시간·동네가 사진보다 위, 휴대폰 첫 화면 안에 보인다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('ko_KR'));
  final day = DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10);
  final job = {
    'id': 3,
    'client_id': 2,
    'title': '행사장 홀 서빙',
    'company_name': '일주 식당',
    'pay': '90000',
    'pay_type': '일급',
    'location': '서울 강남구 역삼동',
    'start_date': day,
    'end_date': day,
    'start_time': '09:00',
    'end_time': '18:00',
    'status': 'active',
    'image_urls': ['/uploads/a.jpg'],
  };
  for (final size in const [Size(320, 568), Size(390, 844)]) {
    testWidgets('상세 첫 화면 ${size.width.toInt()}×${size.height.toInt()}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'accessToken': 't', 'userId': 1, 'userType': 'worker'});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async => false,
      );
      final client = MockClient(
        (r) async => http.Response(
          jsonEncode(r.url.path == '/api/job/check-applied' ? {'applied': false} : {'items': [], 'count': 1}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await HttpOverrides.runZoned(
        () => http.runWithClient(() async {
          await t.pumpWidget(MaterialApp(theme: AppTheme.theme, home: JobDetailScreen(job: Job.fromJson(job))));
          for (var i = 0; i < 20; i++) {
            await t.pump(const Duration(milliseconds: 200));
          }
          final view = Offset.zero & size;
          Rect inView(Finder f, String what) {
            expect(f, findsWidgets, reason: what);
            final r = t.getRect(f.first);
            expect(view.contains(r.topLeft) && view.contains(r.bottomRight), isTrue, reason: '$what 첫 화면 밖 $r');
            return r;
          }
          final pay = inView(find.textContaining('90,000원'), '급여');
          inView(find.text('근무일'), '근무일');
          inView(find.text('09:00 ~ 18:00'), '시간');
          final loc = inView(find.textContaining('서울 강남구 역삼동'), '위치');
          final apply = find.byType(AppPrimaryButton);
          inView(apply, '지원 버튼');
          expect(apply.hitTestable(), findsOneWidget);
          final img = find.byType(PageView);
          expect(img, findsOneWidget);
          expect(t.getTopLeft(img).dy, greaterThanOrEqualTo(loc.bottom));
          expect(loc.top, greaterThan(pay.top));
        }, () => client),
      );
    });
  }
}
