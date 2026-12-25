import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/job_insight_service.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_insight_sheet.dart';

void main() {
  for (final hasJobs in [false, true]) {
    testWidgets('사장님 홈 공고 작성 한 번·홍보 입구 (기존 공고 $hasJobs)', (t) async {
      SharedPreferences.setMockInitialValues({'userId': 1});
      await http.runWithClient(
        () async {
          await t.pumpWidget(
            MaterialApp(
              home: ClientHomeScreen(api: AiApi('')),
              routes: {'/post_job': (_) => const Scaffold(body: Text('작성 첫 단계'))},
            ),
          );
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          if (!hasJobs) {
            expect(find.text('공고를 올린 다음에는'), findsOneWidget);
            expect(find.text('이렇게 진행돼요'), findsNothing);
          }
          // 12-14: 공고가 있으면 홈의 '채용 홍보 신청' 링크와 공고·광고 고르기 창이 없어졌다 — [공고 올리기]는 바로 작성, 광고는 작성 첫 화면 아래
          if (!hasJobs) expect(find.text('광고 하기'), findsOneWidget);
          expect(find.text('채용 홍보 신청'), findsNothing);
          await t.tap(find.text(hasJobs ? '공고 올리기' : '첫 공고 올리기').first);
          await t.pumpAndSettle();
          expect(find.text('작성 첫 단계'), findsOneWidget);
          expect(find.text('무엇을 올릴까요?'), findsNothing);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 15));
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/my-jobs')) {
            return http.Response(
              jsonEncode({
                'jobs': [if (hasJobs) {'id': 42, 'title': '저녁 홀서빙', 'status': 'active'}],
                'pagination': {'totalCount': hasJobs ? 1 : 0, 'totalPages': 1},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
    });
  }

  testWidgets('근무 제안이 주 버튼이고 채팅은 따로 열린다', (t) async {
    var action = '';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApplicantActions(
            onPropose: () => action = '제안',
            onChat: () => action = '채팅',
            chatLabel: '채팅',
          ),
        ),
      ),
    );
    await t.tap(find.text('채용 제안하기'));
    expect(action, '제안');
    await t.tap(find.text('채팅'));
    expect(action, '채팅');
  });

  testWidgets('지도 버튼은 화면에 지도, 음성 안내와 길게 누르면 공고 지도', (t) async {
    var opened = false;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: OwnerJobMapButton(onPressed: () => opened = true))));
    expect(find.bySemanticsLabel('공고 지도'), findsOneWidget);
    expect(find.byTooltip('공고 지도'), findsOneWidget);
    await t.tap(find.textContaining('지도')); // 아이콘이 글줄 안에 들어가(12-15 AppTextLink) 글 전체가 '지도'가 아니다
    expect(opened, isTrue);
  });

  testWidgets('목록 지원은 세 조건을 확인하고 지원 보내기로 끝난다', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    final result = showJobApplyConfirm(context, pay: '일급 9만원', when: '오늘 18시', place: '중앙동');
    await t.pumpAndSettle();
    for (final label in ['일급 9만원', '오늘 18시', '중앙동']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining('프로필'), findsNothing);
    await t.tap(find.text('지원 보내기'));
    await t.pumpAndSettle();
    expect(await result, isTrue);
  });

  testWidgets('지원 완료는 메시지로 연결하고 프로필이 비었을 때만 채우기를 보여준다', (t) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    for (final incomplete in [false, true]) {
      final result = showJobApplyDone(context, incomplete: incomplete);
      await t.pumpAndSettle();
      expect(find.text(keepWords('사장님께 전했어요!')), findsOneWidget);
      expect(find.text('급여'), findsNothing);
      expect(find.text('내 프로필 채우기'), incomplete ? findsOneWidget : findsNothing);
      await t.tap(find.text('사장님에게 메시지 보내기'));
      await t.pumpAndSettle();
      expect(await result, 'primary');
    }
  });

  testWidgets('공고 분석 요약에는 안내 문장만 표시한다', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: JobInsightSummary(messages: [InsightMessage(icon: '💡', text: '비슷한 공고보다 지원자가 많아요.')]),
        ),
      ),
    );
    expect(find.text('공고 반응과 개선할 점'), findsOneWidget);
    expect(find.text('비슷한 공고보다 지원자가 많아요.'), findsOneWidget);
    expect(find.text('💡'), findsNothing);
  });
}
