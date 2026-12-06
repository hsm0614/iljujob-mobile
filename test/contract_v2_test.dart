import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/contract_service.dart' show ContractProblems;
import 'package:iljujob/presentation/contract/contract_preview_screen.dart';
import 'package:iljujob/presentation/contract/contract_sheets.dart';

// 표준 근로계약서(12-06): 양식 바꾸기 → contract.form 이 요청에 실리고, 서버 problems 가 칸 아래에 보인다.
// 캡처: CONTRACT_CAPTURE=<저장 폴더> flutter test test/contract_v2_test.dart
final _capDir = Platform.environment['CONTRACT_CAPTURE'];

Map<String, dynamic> _resp(String form) => {
      'html': '<html>$form</html>',
      'form': form,
      'minBreakMinutes': 60,
      'fields': {
        'form': form, 'place': '서울 마포구', 'duty': '외식 · 홀 서빙', 'breakMinutes': 60, 'daysText': '',
        'weekdays': <String>[], 'weeklyHoliday': '일', 'wageUnit': '시간', 'wageAmount': 11000, 'bonus': 0,
        'extras': <Map>[], 'payDay': '근무 다음 날', 'payMethod': 'bank',
        'insurance': {'employment': true, 'accident': true, 'pension': false, 'health': false}, 'extra': '',
        'bizName': '홍대카페', 'repName': '홍길동', 'bizAddress': '서울 마포구 1', 'phone': '010-0000-0000',
      },
    };

void main() {
  setUpAll(() async {
    if (_capDir == null) return;
    Directory(_capDir!).createSync(recursive: true);
    Future<void> load(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer)));
      }
      await l.load();
    }

    await load('NotoSansKR', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/NotoSansKRStd-$w.ttf']);
    final root = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
    await load('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  final calls = <Map<String, dynamic>>[];
  Future<Map<String, dynamic>> fetch(Map<String, dynamic> c) async {
    calls.add(c);
    if (c['form'] == 'B') throw ContractProblems('근무 요일을 골라주세요.', ['근무 요일을 골라주세요.']);
    return _resp('${c['form']}');
  }

  // 버튼·칩·앱바 글자는 글꼴을 안 적어 시스템 글꼴로 나온다 — 캡처에서 네모로 나오지 않게 적는다
  ThemeData _theme() {
    final t = AppTheme.theme;
    ButtonStyle? f(ButtonStyle? s) => s?.copyWith(textStyle: WidgetStatePropertyAll((s.textStyle?.resolve({}) ?? const TextStyle()).copyWith(fontFamily: 'NotoSansKR')));
    return t.copyWith(
      elevatedButtonTheme: ElevatedButtonThemeData(style: f(t.elevatedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: f(t.textButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: f(t.outlinedButtonTheme.style)),
      chipTheme: t.chipTheme.copyWith(labelStyle: (t.chipTheme.labelStyle ?? const TextStyle()).copyWith(fontFamily: 'NotoSansKR')),
      appBarTheme: t.appBarTheme.copyWith(titleTextStyle: (t.appBarTheme.titleTextStyle ?? const TextStyle()).copyWith(fontFamily: 'NotoSansKR')),
    );
  }

  Widget app(Widget home, double w) => RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          theme: _theme(),
          debugShowCheckedModeBanner: false,
          home: MediaQuery(data: MediaQueryData(size: Size(w, 700)), child: home),
        ),
      );

  Widget screen(double w) => app(
        ContractPreviewScreen(
          initial: _resp('A'),
          fetch: fetch,
          debounce: const Duration(milliseconds: 10),
          htmlView: (h) => Container(color: Colors.white, alignment: Alignment.center, child: const Text('(서버가 만든 계약서 화면)')),
        ),
        w,
      );

  Future<void> shot(WidgetTester t, String name, double w) async {
    if (_capDir == null) return;
    await t.binding.setSurfaceSize(Size(w, 700));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final img = await b.toImage(pixelRatio: 2);
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      File('$_capDir/$name-${w.toInt()}.png').writeAsBytesSync(bytes.buffer.asUint8List());
    });
  }

  for (final w in [320.0, 390.0]) {
    testWidgets('양식 B → contract.form 요청, problems 는 칸 아래 ($w)', (t) async {
      calls.clear();
      await t.binding.setSurfaceSize(Size(w, 700));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(screen(w));
      await shot(t, '1-접힌미리보기', w);
      expect(find.text('칸 고치기'), findsOneWidget);
      expect(find.text('기간 정함 없음(고정 직원)'), findsNothing); // 접혀 있다

      await t.tap(find.text('칸 고치기'));
      await t.pumpAndSettle();
      await shot(t, '2-펼친칸', w);
      await t.tap(find.text('기간 정함 없음(고정 직원)'));
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();

      expect(calls.single['form'], 'B');
      expect(calls.single.containsKey('wageAmount'), false); // 시급은 제안 칸 값
      await t.dragUntilVisible(find.text('근무 요일을 골라주세요.'), find.byType(ListView), const Offset(0, -80));
      expect(find.text('근무 요일을 골라주세요.'), findsOneWidget); // 근무 요일 칸 아래
      await shot(t, '3-오류표시', w);

      await t.ensureVisible(find.byKey(const ValueKey('wd-월')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('wd-월')));
      await t.pumpAndSettle();
      expect(calls.last['weekdays'], ['월']);
    });
  }

  for (final w in [320.0, 390.0])
  testWidgets('알바생 주소 칸(선택): 비워도 서명으로 넘어간다 ($w)', (t) async {
    String? got = 'x';
    await t.binding.setSurfaceSize(Size(w, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(app(Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => got = await askWorkerAddress(c), child: const Text('go')))), w));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await shot(t, '4-알바생주소', w);
    await t.tap(find.text('본인인증하고 서명하기'));
    await t.pumpAndSettle();
    expect(got, '');
  });
}
