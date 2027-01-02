import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/quick_resume_sheet.dart';

void main() {
  group('지원 직전 4가지 시트', () {
    Future<(BuildContext, Future<bool> Function(Map<String, dynamic>?, List<Map<String, dynamic>>))> setup(WidgetTester t) async {
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const Scaffold(); })));
      return (ctx, (p, saved) => ensureQuickResume(ctx, load: () async => p, save: (m) async => saved.add(m)));
    }

    const full = {'available_days': '토,일', 'desired_period': 'day', 'has_experience': 0, 'health_cert': 0};

    testWidgets('다 채워져 있으면 시트 없이 바로 통과', (t) async {
      final saved = <Map<String, dynamic>>[];
      final (_, run) = await setup(t);
      expect(await run(full, saved), isTrue);
      await t.pump();
      expect(find.text('내 정보 추가하기 (선택)'), findsNothing);
      expect(saved, isEmpty);
    });

    testWidgets('공고 상세에서도 비공개 이력서의 빈칸을 묻거나 저장하지 않는다', (t) async {
      final saved = <Map<String, dynamic>>[];
      final (_, run) = await setup(t);
      final result = run({'resume_consent': 0}, saved);
      await t.pumpAndSettle();
      expect(find.text('보건증'), findsNothing);
      expect(await result, isTrue);
      expect(saved, isEmpty);
    });

    testWidgets('하나라도 비면 시트, 고른 것만 저장하고 통과', (t) async {
      final saved = <Map<String, dynamic>>[];
      final (_, run) = await setup(t);
      final r = run({...full, 'health_cert': null}, saved);
      await t.pumpAndSettle();
      expect(find.text('내 정보 추가하기 (선택)'), findsOneWidget);
      expect(find.text('보건증'), findsNothing);
      await t.tap(find.text('내 정보 추가하기 (선택)'));
      await t.pumpAndSettle();
      expect(find.text('일할 수 있는 요일'), findsNothing);
      expect(find.text('비슷한 일 해 봤어요?'), findsNothing);
      expect(find.text('얼마나 일하고 싶어요?'), findsNothing);
      await t.tap(find.text('있어요'));
      await t.tap(find.text('이대로 지원하기'));
      await t.pumpAndSettle();
      expect(await r, isTrue);
      expect(saved.single, {'health_cert': 1}); // 이미 있던 값은 다시 보내지 않는다
    });

    testWidgets('작은 화면에서도 추가 정보 없이 지원 가능하고 닫으면 보내지 않는다', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final saved = <Map<String, dynamic>>[];
      final (_, run) = await setup(t);
      var r = run({}, saved);
      await t.pumpAndSettle();
      expect(find.text('일할 수 있는 요일'), findsNothing);
      expect(find.text('이대로 지원하기').hitTestable(), findsOneWidget);
      await t.tap(find.text('이대로 지원하기'));
      await t.pumpAndSettle();
      expect(await r, isTrue);
      expect(saved, isEmpty);

      r = run({}, saved);
      await t.pumpAndSettle();
      await t.tapAt(const Offset(10, 10)); // 바깥
      await t.pumpAndSettle();
      expect(await r, isFalse);
      expect(saved, isEmpty);
    });

    test('빈 칸 판정', () {
      expect(quickResumeMissing(full), isFalse);
      expect(quickResumeMissing({...full, 'available_days': ''}), isTrue);
      expect(quickResumeMissing({...full, 'desired_period': null}), isTrue);
      expect(quickResumeMissing({...full, 'desired_period': '  '}), isTrue);
    });
  });

  group('지원자 사실 한 줄', () {
    test('순서·최대 4개·빈 것 숨김', () {
      final p = applicantFactPills({
        'available': {'value': '주말 가능'},
        'experience': {'value': ''},
        'period': {'value': '1개월 이상'},
        'health_cert': {'value': '보건증 있음'},
        'attendance': {'attended': 5, 'total': 5},
      });
      expect(p.map((e) => e.label), ['주말 가능', '1개월 이상', '보건증 있음', '우리 앱 5번 근무']);
      expect(p[2].green, isTrue);
      expect(applicantFactPills({'available': {'value': 'a'}, 'experience': {'value': 'b'}, 'period': {'value': 'c'}, 'health_cert': {'value': 'd'}}).length, 4);
    });

    testWidgets('없으면 아무것도 안 그린다', (t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: ApplicantFactsLine({'attendance': {'attended': 0, 'total': 0}}))));
      expect(find.byType(Wrap), findsNothing);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: ApplicantFactsLine({'available': {'value': '주말 가능'}}))));
      expect(find.text('주말 가능'), findsOneWidget);
    });

    test('아리 카드에 일할 기간·보건증이 값 있을 때만 붙는다', () {
      final f = ariFacts({'period': {'value': '1개월 이상'}, 'health_cert': {'value': '보건증 있음'}});
      expect(f.map((e) => e.label), ['가능 날짜', '경험', '일할 기간', '보건증', '거리', '지난 출근']);
    });
  });
}
