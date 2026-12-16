// 공고 관리 시트(#719 토스형): 320pt 폰에서 넘치지 않고, 줄마다 원래 값을 돌려주는지.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/job_actions_sheet.dart';

void main() {
  final json = <String, dynamic>{
    'id': 3045,
    'title': '행사장 부스 운영 스태프 (주말 이틀, 초보 가능, 점심 제공)',
    'pay': '130000',
    'pay_type': '일급',
    'location': '충남 천안시 서북구',
    'location_city': '천안',
    'start_date': '2026-12-05',
    'end_date': '2026-12-06',
    'start_time': '22:00',
    'end_time': '07:00',
    'status': 'active',
    'view_count': 6,
    'applicant_count': 2,
    'expires_at': DateTime.now().toUtc().add(const Duration(days: 7, hours: 1)).toIso8601String(),
  };
  final job = Job.fromJson(json);

  const values = {
    '지원자 보기': 'applicants',
    '공고 수정': 'edit',
    '단골 다시 부르기': 'regulars',
    '공고 퍼뜨리기': 'share',
    '공고 살리기': 'rescue',
    '아리 설정 (채팅 응대·전화)': 'ai-reply',
    '맞춤 인재 추천': 'recommend',
    '공고 인사이트': 'insight',
    '임금 리포트': 'wage',
    '공고 삭제': 'delete',
    '근처 알바생에게 긴급 호출': 'urgent-call',
  };

  const _inMore = {'단골 다시 부르기', '공고 살리기', '아리 설정 (채팅 응대·전화)', '맞춤 인재 추천', '공고 인사이트', '임금 리포트'};

  for (final e in values.entries) {
    testWidgets('320pt: ${e.key} → ${e.value}', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      String? got;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => got = await showModalBottomSheet<String>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => JobActionsSheet(
                  job: job,
                  reserved: false,
                  live: true,
                  publishText: '',
                  primary: ('근처 알바생에게 긴급 호출', 'urgent-call'),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('7일'), findsOneWidget);
      expect(find.text('2명'), findsOneWidget);

      // 12-14 리팩: 단골·살리기(지원자 있을 때)·AI 응대·추천·인사이트·임금은 '더 보기' 안에 있다
      if (_inMore.contains(e.key)) {
        await tester.scrollUntilVisible(find.text('더 보기'), 80, scrollable: find.byType(Scrollable).last);
        await tester.tap(find.text('더 보기'));
        await tester.pumpAndSettle();
      }
      final target = find.text(e.key);
      await tester.scrollUntilVisible(target, 80, scrollable: find.byType(Scrollable).last);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(got, e.value);
    });
  }

  testWidgets('예약 공고: 예약 뱃지, 퍼뜨리기 없음, 남은 기간 없으면 두 칸', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reservedJob = Job.fromJson({...json, 'expires_at': null});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: JobActionsSheet(job: reservedJob, reserved: true, live: true, publishText: '12월 10일 22:00', primary: null),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('예약'), findsOneWidget);
    expect(find.text('12월 10일 22:00 공개'), findsOneWidget);
    expect(find.text('공고 퍼뜨리기'), findsNothing);
    expect(find.text('남은 기간'), findsNothing);
  });
}
