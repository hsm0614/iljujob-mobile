import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/contract_service.dart' show ContractProblems;
import 'package:iljujob/presentation/contract/contract_preview_screen.dart';
import 'package:iljujob/presentation/contract/contract_sheets.dart';

// 표준 근로계약서 시안 3차(12-06): 끌어 올리는 시트(접힘·반·전체), 선택 추가 칩, 서명 시트(주소 칸 없음)
// 캡처: CONTRACT_CAPTURE=<저장 폴더> flutter test test/contract_v2_test.dart
final _capDir = Platform.environment['CONTRACT_CAPTURE'];

Map<String, dynamic> _resp(String form) => {
      'html': '<html><body>$form</body></html>',
      'form': form,
      'minBreakMinutes': 60,
      'fields': {
        'form': form, 'place': '서울 마포구', 'duty': '외식 · 홀 서빙', 'breakMinutes': 60, 'daysText': '',
        'weekdays': <String>[], 'weeklyHoliday': '일', 'wageUnit': '시간', 'wageAmount': 11000, 'bonus': 0,
        'extras': <Map>[], 'payDay': '근무 다음 날', 'payMethod': 'bank',
        'insurance': {'employment': true, 'accident': true, 'pension': false, 'health': false}, 'extra': '',
        'bizName': '홍대카페', 'repName': '홍길동',
        'workDates': ['2026-12-07', '2026-12-08'], 'startTime': '09:00', 'endTime': '18:00', 'hourlyWage': 11000, 'shortWeek': false,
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

  const h = 844.0;
  Widget app(Widget home, double w) => RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          theme: _theme(),
          debugShowCheckedModeBanner: false,
          home: MediaQuery(data: MediaQueryData(size: Size(w, h)), child: home),
        ),
      );

  Widget screen(double w, {Future<Map<String, dynamic>> Function(ImageSource)? scan}) => app(
        ContractPreviewScreen(
          initial: _resp('A'),
          fetch: fetch,
          scan: scan,
          debounce: const Duration(milliseconds: 10),
          htmlView: (_) => Container(color: Colors.white, alignment: Alignment.center, child: const Text('(서버가 만든 계약서 화면)')),
        ),
        w,
      );

  Future<void> shot(WidgetTester t, String name, double w) async {
    if (_capDir == null) return;
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final img = await b.toImage(pixelRatio: 2);
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      File('$_capDir/v3-$name-${w.toInt()}.png').writeAsBytesSync(bytes.buffer.asUint8List());
    });
  }

  // 시트 높이 = 화면 아래(앱바 56 아래부터 844)에서 손잡이 위까지
  double sheetH(WidgetTester t) => h - t.getTopLeft(find.byKey(const ValueKey('sheet-handle'))).dy;
  final handle = find.byKey(const ValueKey('sheet-handle'));
  const bodyH = h - 56;

  Future<void> open(WidgetTester t, double w) async {
    calls.clear();
    await t.binding.setSurfaceSize(Size(w, h));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(screen(w));
    await t.pumpAndSettle();
  }

  for (final w in [320.0, 390.0]) {
    testWidgets('시트 단계: 접힘 → 누르면 반 → 끌면 전체 → 튕기면 한 단계 ($w)', (t) async {
      await open(t, w);
      expect(find.textContaining('필수 8칸 채워짐', findRichText: true), findsOneWidget);
      expect(find.text('이대로 할게요'), findsOneWidget); // 접혀도 맨 아래 고정
      final collapsed = sheetH(t);
      expect(collapsed, lessThan(150));
      await shot(t, '1-접힘', w);

      await t.tap(handle); // 접힘 → 반
      await t.pumpAndSettle();
      expect(sheetH(t) + 56, closeTo(bodyH * .55 + 56, 8));
      expect(find.text('사업자등록증에서 채웠어요'), findsOneWidget);
      await shot(t, '2-반', w);

      await t.tap(handle); // 반 → 접힘
      await t.pumpAndSettle();
      expect(sheetH(t), closeTo(collapsed, 2));

      await t.drag(handle, const Offset(0, -700)); // 끌어 올리면 전체
      await t.pumpAndSettle();
      expect(sheetH(t) + 56, closeTo(bodyH * .92 + 56, 8));
      await shot(t, '3-전체', w);

      await t.fling(handle, const Offset(0, 120), 1500); // 빠르게 아래로 → 한 단계(반)
      await t.pumpAndSettle();
      expect(sheetH(t) + 56, closeTo(bodyH * .55 + 56, 8));

      await t.drag(handle, const Offset(0, 90)); // 조금 끌고 놓으면 가까운 단계(반 그대로)
      await t.pumpAndSettle();
      expect(sheetH(t) + 56, closeTo(bodyH * .55 + 56, 8));
    });

    testWidgets('선택 추가 칩: 열고 닫으면 기본값, 양식 B는 요청에 실린다, 주소·전화는 안 보낸다 ($w)', (t) async {
      await open(t, w);
      await t.tap(handle);
      await t.pumpAndSettle();
      expect(find.textContaining('근무일 시간 따로'), findsNothing); // 서버가 날짜별 시간을 못 받으면 숨긴다
      expect(find.byKey(const ValueKey('opt-bonus')), findsNothing);

      await t.dragUntilVisible(find.byKey(const ValueKey('chip-bonus')), find.byType(ListView), const Offset(0, -80));
      await t.tap(find.byKey(const ValueKey('chip-bonus')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('opt-bonus')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('f-bonus')), '100000');
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(calls.last['bonus'], 100000);

      await t.dragUntilVisible(find.byKey(const ValueKey('rm-bonus')), find.byType(ListView), const Offset(0, -80));
      await t.tap(find.byKey(const ValueKey('rm-bonus'))); // 빼기 → 기본값 0
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('opt-bonus')), findsNothing);
      expect(calls.last['bonus'], 0);

      await t.tap(find.byKey(const ValueKey('chip-formB')));
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(calls.last['form'], 'B');
      expect(find.textContaining('근무 요일을 골라주세요.', findRichText: true), findsWidgets); // 시트 제목·칸 아래
      await t.ensureVisible(find.byKey(const ValueKey('chip-formB')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chip-formB'))); // 다시 누르면 A
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpAndSettle();
      expect(calls.last['form'], 'A');

      for (final c in calls) {
        expect(c.containsKey('bizAddress'), false);
        expect(c.containsKey('phone'), false);
        expect(c.containsKey('wageAmount'), false); // 시급은 제안 칸 값
      }
    });
  }

  testWidgets('사업자등록증: 다시 찍기 → 읽어서 상호·대표자 채움, 직접 고치기는 두 칸', (t) async {
    await t.binding.setSurfaceSize(const Size(390, h));
    addTearDown(() => t.binding.setSurfaceSize(null));
    calls.clear();
    ImageSource? got;
    await t.pumpWidget(screen(390, scan: (s) async {
      got = s;
      return {'bizName': '새상호', 'repName': '김새롬', 'bizNumber': '123-45-67890'};
    }));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(find.text('홍대카페'), findsOneWidget);
    await t.tap(find.text('직접 고치기'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('f-bizName')), findsOneWidget);
    expect(find.byKey(const ValueKey('f-repName')), findsOneWidget);
    expect(find.byKey(const ValueKey('f-bizAddress')), findsNothing);
    await t.tap(find.text('접기'));
    await t.pumpAndSettle();

    await t.tap(find.text('다시 찍기'));
    await t.pumpAndSettle();
    await t.tap(find.text('사진 찍기'));
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpAndSettle();
    expect(got, ImageSource.camera);
    expect(find.text('새상호'), findsOneWidget);
    expect(find.text('123-45-67890'), findsOneWidget);
    expect(calls.last['bizName'], '새상호');
    expect(calls.last['repName'], '김새롬');
  });

  test('바뀐 줄 반짝임: 달라진 줄 번호만 잡는다', () {
    String doc(String wage) => '<body><div class="h">1. 장소 : 가</div><div class="l">- 시급 $wage</div><div class="date">12월</div></body>';
    expect(changedLines(doc('1'), doc('1')), isEmpty);
    expect(changedLines(doc('1'), doc('2')), [1]);
    final d = decorateContract(doc('2'), before: doc('1'));
    expect(d, contains('var c=[1]'));
    expect(d.indexOf('<script>'), lessThan(d.indexOf('</body>')));
  });

  for (final w in [320.0, 390.0])
    testWidgets('알바생 서명 시트: 주소 칸 없음, 끌어 내리면 닫힘 ($w)', (t) async {
      bool? got;
      await t.binding.setSurfaceSize(Size(w, h));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(app(Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => got = await askSignContract(c), child: const Text('go')))), w));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await shot(t, '4-서명시트', w);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('주소'), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);

      await t.drag(find.text('근로계약서에 서명해요'), const Offset(0, 400)); // 끌어 내리면 닫힘
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(got, false);

      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.text('본인인증하고 서명하기'));
      await t.pumpAndSettle();
      expect(got, true);
    });
}
