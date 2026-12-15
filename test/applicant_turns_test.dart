import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

const jobs = [
  {
    'job_id': 1,
    'job_title': '오전 알바',
    'job_status': 'active',
    'applicants': [
      {
        'worker_id': 1,
        'application_id': 11,
        'worker_name': '김주차',
        'birth_year': 2000,
        'chat_room_id': 101,
        'last_sender_type': 'worker',
        'last_sent_at': '2026-01-01T00:00:00Z',
        'last_message': '주차 가능해요?',
        'ai_summary': '오전 가능',
      },
      {
        'worker_id': 2,
        'application_id': 12,
        'worker_name': '이질문',
        'chat_room_id': 102,
        'last_sender_type': 'worker',
        'last_sent_at': '2026-01-02T00:00:00Z',
        'last_message': '일찍 가도 돼요?',
      },
      {
        'worker_id': 3,
        'application_id': 13,
        'worker_name': '박지원',
        'applied_at': '2026-01-01T00:00:00Z',
      },
      {
        'worker_id': 4,
        'application_id': 14,
        'worker_name': '윤처음',
        'facts': {
          'attendance': {'total': 0, 'attended': 0},
        },
      },
      {
        'worker_id': 5,
        'application_id': 15,
        'worker_name': '정제안',
        'work_status': 'proposed',
        'proposed_at': '2026-01-01T00:00:00Z',
      },
    ],
  },
  {
    'job_id': 2,
    'job_title': '저녁 알바',
    'job_status': 'active',
    'applicants': [
      {
        'worker_id': 3,
        'application_id': 23,
        'worker_name': '박지원',
        'applied_at': '2026-01-02T00:00:00Z',
        'facts': {
          'distance_km': {'value': 1.24},
          'attendance': {'total': 3, 'attended': 3},
          'experience': {'value': '1년'},
        },
      },
    ],
  },
];

void main() {
  test('빈 화면 버튼 말: 예약·공개 중·쓸 일 없음·공고 없음', () {
    expect(emptyButtonLabel(noJobs: false, action: InstantAction.publishNow), '지금 공개');
    expect(emptyButtonLabel(noJobs: false, action: InstantAction.raise), '맨 위로 올리기');
    expect(emptyButtonLabel(noJobs: false, action: null), isNull);
    expect(emptyButtonLabel(noJobs: true), '공고 올리기');
    // 읽는 중·실패(null)는 '공고 없음'이 아니다 → 버튼 없음
    expect(emptyButtonLabel(noJobs: null), isNull);
    expect(emptyButtonLabel(noJobs: null, action: InstantAction.raise), isNull);
    expect(emptyBody(noJobs: false, action: InstantAction.publishNow), contains('지금 공개'));
    expect(emptyBody(noJobs: false, action: InstantAction.raise), contains('맨 위로'));
    expect(emptyBody(noJobs: false, action: null), isNot(contains('공개하면')));
    expect(emptyBody(noJobs: true), contains('공고를 올리면'));
  });

  test('빈 화면 대상 공고: 고른 공고 > 모집 중·지원 0명 중 가장 최근', () {
    JobApplicantGroup g(int id, String st, {int n = 0}) => JobApplicantGroup(
      jobId: id,
      jobTitle: 't$id',
      jobStatus: st,
      applicants: [],
    );
    final groups = [g(3, 'active'), g(7, 'closed'), g(5, 'active')];
    expect(pickEmptyJobId(groups, null), 5);
    expect(pickEmptyJobId(groups, 3), 3);
    expect(pickEmptyJobId([g(7, 'closed')], null), isNull);
  });

  Future<void> run(
    WidgetTester t,
    Future<void> Function(
      List<Map> sends,
      Future<void> Function() open,
      List<int> counts,
    )
    test, {
    bool fail = false,
  }) async {
    SharedPreferences.setMockInitialValues({'userId': 8});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    final sends = <Map>[], counts = <int>[];
    await http.runWithClient(
      () async {
        Future<void> open() async {
          await t.pumpWidget(
            MaterialApp(
              theme: AppTheme.theme,
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(1.3)),
                    child: child!,
                  ),
              home: ApplicantManagementScreen(onTurnCount: counts.add),
            ),
          );
          await t.pumpAndSettle();
        }

        await open();
        await test(sends, open, counts);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 31));
        expect(t.takeException(), isNull);
      },
      () => MockClient((r) async {
        Object result = {};
        if (r.url.path == '/api/applicants/by-client/8') {
          result = {'jobs': jobs};
        }
        if (r.url.path == '/api/job/my-jobs') {
          result = {
            'jobs': [
              {'id': 9, 'title': '새 공고', 'status': 'active'},
            ],
            'pagination': {'totalPages': 1},
          };
        }
        if (r.url.path == '/api/chat/send') {
          sends.add(jsonDecode(r.body));
          if (fail) return http.Response('{}', 503);
        }
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  // 12-08 대표 승인 시안: 탭 셋 + 한 사람 한 줄(빠른 답장·접기·큰 숫자 칸 없앰)
  Finder rich(String text) => find.text(text, findRichText: true);

  testWidgets('320pt·1.3배: 탭 셋, 오래 기다린 답장이 먼저, 뽑을 사람 한 줄 사실과 [제안]', (t) async {
    await run(t, (sends, open, counts) async {
      expect(counts.last, 4);
      expect(rich('답장할 사람 2'), findsOneWidget);
      expect(rich('뽑을 사람 2'), findsOneWidget);
      expect(rich('제안 보낸 사람 1'), findsOneWidget);
      expect(find.text('채팅에서 답장하기'), findsNothing);
      expect(find.text('주차 가능해요?'), findsOneWidget);
      expect(
        t.getTopLeft(find.textContaining('김주차', findRichText: true)).dy,
        lessThan(t.getTopLeft(find.textContaining('이질문', findRichText: true)).dy),
      );
      await t.tap(rich('뽑을 사람 2'));
      await t.pumpAndSettle();
      expect(find.text('저녁 알바 외 1개'), findsOneWidget);
      // 12-12: 목록 줄엔 사실 알약, 거리·지난 출근 글줄은 줄을 눌러 여는 시트로 옮겨 갔다
      await t.tap(find.byKey(const ValueKey('applicant-3')));
      await t.pumpAndSettle();
      expect(find.text('1.2km · 지난 출근 3/3'), findsOneWidget);
      await t.tapAt(const Offset(160, 10)); // 시트 닫기
      await t.pumpAndSettle();
      expect(find.text('1년'), findsWidgets); // 경력은 사실 알약으로(12-12)
      final offer = find.descendant(
        of: find.byKey(const ValueKey('applicant-3')),
        matching: find.text('제안'),
      );
      await t.tap(offer);
      await t.pumpAndSettle();
      expect(find.text('채용 제안할 공고 고르기'), findsOneWidget);
      expect(find.text('오전 알바'), findsWidgets);
      expect(find.text('저녁 알바'), findsOneWidget);
    });
  });

  testWidgets('뽑을 사람 줄을 누르면 시트에서 제안·채팅, 제안 보낸 사람은 시간 칩', (t) async {
    await run(t, (sends, open, counts) async {
      await t.ensureVisible(rich('제안 보낸 사람 1')); // 320pt·1.3배면 탭 줄이 옆으로 넘친다
      await t.pumpAndSettle();
      await t.tap(rich('제안 보낸 사람 1'));
      await t.pumpAndSettle();
      expect(find.textContaining('정제안', findRichText: true), findsOneWidget);
      expect(find.textContaining('제안 '), findsWidgets);
      await t.tap(rich('뽑을 사람 2'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('윤처음', findRichText: true));
      await t.pumpAndSettle();
      expect(find.text('첫 근무'), findsOneWidget);
      expect(find.text('채용 제안하기'), findsOneWidget);
      expect(find.text('채팅 보기'), findsOneWidget);
      expect(sends, isEmpty);
    });
  });

  testWidgets('공고를 고르면 그 공고만 보이고 공고별 도구와 빈 공고를 열 수 있다', (t) async {
    await run(t, (sends, open, counts) async {
      await t.tap(find.text('모든 공고'));
      await t.pumpAndSettle();
      final all = find.widgetWithText(ListTile, '모든 공고');
      expect(
        find.descendant(of: all, matching: find.text('5명')),
        findsOneWidget,
      );
      final job = find.widgetWithText(ListTile, '저녁 알바');
      expect(
        find.descendant(of: job, matching: find.text('1명')),
        findsOneWidget,
      );
      await t.tap(job);
      await t.pumpAndSettle();
      expect(find.text('김주차'), findsNothing);
      expect(find.text('박지원'), findsOneWidget);
      expect(counts.last, 4);
      await t.tap(find.widgetWithText(TextButton, '저녁 알바'));
      await t.pumpAndSettle();
      expect(find.text('이 공고 지원자에게 한 번에 메시지'), findsOneWidget);
      expect(find.text('이 공고 조회·지원 숫자'), findsOneWidget);
      expect(find.text('아리 정리 보기'), findsNothing);
      final emptyJob = find.widgetWithText(ListTile, '새 공고');
      await t.ensureVisible(emptyJob);
      await t.tap(emptyJob);
      await t.pumpAndSettle();
      expect(find.text('이 공고엔 아직 지원자가 없어요'), findsOneWidget);
      expect(find.text('바로 공개로 바꾸기'), findsNothing); // 옛 문구는 없어졌다
      expect(find.text('전에 일한 분께 묻기'), findsOneWidget);
    });
  });
}
