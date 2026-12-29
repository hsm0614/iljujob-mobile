// 앱 개편(12-25) 시험 공용: 실제 글꼴·가상 응답·화면 캡처.
// 캡처: REDESIGN_SHOTS=<폴더> flutter test test/redesign
// 캡처는 Flutter 시험 렌더러가 그린 실제 앱 위젯이다(휴대폰 기기 캡처가 아니다).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

final shotDir = Platform.environment['REDESIGN_SHOTS'];

Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();
  await Firebase.initializeApp();
  await initializeDateFormatting('ko_KR');
  for (final m in ['logEvent', 'setUserId', 'setUserProperty']) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.firebase_analytics_platform_interface.FirebaseAnalyticsHostApi.$m',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  }
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/geolocator'),
    (_) async => false, // 위치 꺼짐
  );
  final noto = FontLoader('NotoSansKR');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    noto.addFont(rootBundle.load('assets/fonts/NotoSansKRStd-$w.ttf'));
  }
  await noto.load();
  for (final (f, a) in [
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ('Jalnan2TTF', 'assets/fonts/Jalnan2TTF.ttf'),
  ]) {
    await (FontLoader(f)..addFont(rootBundle.load(a))).load();
  }
}

/// 한국 날짜로 오늘부터 [n]일 뒤 'YYYY-MM-DD'
String dayAfter(int n) =>
    DateTime.now().toUtc().add(Duration(hours: 9, days: n)).toIso8601String().substring(0, 10);

typedef Reply = Object? Function(http.Request r);

http.Response jsonReply(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)), status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// 화면 하나를 [width]×[height], 글씨 [scale]배로 띄우고 [body]를 돌린다.
/// [reply]가 null을 주면 404, http.Response를 주면 그대로, 나머지는 200 JSON.
Future<void> runScreen(
  WidgetTester t,
  Widget Function() screen,
  Reply reply,
  Future<void> Function() body, {
  double width = 390,
  double height = 844,
  double scale = 1,
  Map<String, Object> prefs = const {'userId': 8, 'userType': 'client'},
  Map<String, WidgetBuilder> routes = const {},
}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = Size(width * 2, height * 2);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues(prefs);
  await http.runWithClient(
    () async {
      await t.pumpWidget(RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.theme, home: screen(), routes: routes),
      ));
      await settle(t);
      await body();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 31)); // 화면이 건 타이머 비우기
    },
    () => MockClient((r) async {
      final v = await Future<Object?>.value(reply(r)); // 늦게 오는 답도 흉내 낸다
      return v is http.Response ? v : v == null ? jsonReply({}, 404) : jsonReply(v);
    }),
  );
}

/// 끝없이 도는 움직임(아리 등)이 있어 pumpAndSettle 대신 정해진 만큼만
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> shot(WidgetTester t, String name) async {
  if (shotDir == null) return;
  await t.runAsync(() async {
    // 에셋 그림(로고)이 실제로 풀릴 때까지
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e, onError: (_, __) {});
    }
  });
  await t.pump();
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async {
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$shotDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
