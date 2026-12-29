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
    bool interviews = false,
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
          result = {
            'jobs': interviews
                ? [
                    for (final job in jobs)
                      {
                        ...job,
                        'phone_interview_available': true,
                        'applicants': [
                          for (final a in job['applicants'] as List)
                            {...a as Map, 'chat_room_id': a['application_id']},
                        ],
                      },
                  ]
                : jobs,
          };
        } else if (r.url.path.contains('/job/') && interviews) {
          result = {
            'available': true,
            'quota': {'kind': 'trial', 'left': 3, 'minutesLeft': 12},
          };
        } else if (interviews && r.method == 'POST' && r.url.path.contains('interview')) {
          sends.add({'unexpected': r.url.path});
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

  testWidgets('320pt·1.3배: 전화 면접 공고를 바꿔도 발신하지 않는다', (t) async {
    await run(t, (sends, open, counts) async {
      final selector = find.text('전화 면접 공고 선택 · 2건');
      expect(selector, findsOneWidget);
      final before = t.widget<ApplicantInterviewPanel>(find.byType(ApplicantInterviewPanel)).group.jobId;
      await t.tap(selector);
      await t.pumpAndSettle();
      final other = jobs.firstWhere((g) => g['job_id'] != before)['job_id'];
      await t.tap(find.textContaining('공고 $other').last);
      await t.pumpAndSettle();
      expect(t.widget<ApplicantInterviewPanel>(find.byType(ApplicantInterviewPanel)).group.jobId, other);
      expect(sends, isEmpty);
    }, interviews: true);
  });

  // 12-25 시안: 한 줄 = 지원 한 건, 보기는 [공고]와 [상태] 두 버튼으로 고른다
  Finder row(int id) => find.byKey(ValueKey('application-$id'));

  testWidgets('320pt·1.3배: 두 공고에 지원한 사람은 두 줄, 오래 기다린 답장이 먼저', (t) async {
    await run(t, (sends, open, counts) async {
      expect(counts.last, 5); // 제안 전 지원 5건(배지와 화면이 같은 수)
      expect(find.text('새 지원 5건'), findsOneWidget);
      await t.tap(find.text('답장을 기다리는 지원 2건'));
      await t.pumpAndSettle();
      expect(find.text('주차 가능해요?'), findsOneWidget);
      expect(t.getTopLeft(row(11)).dy, lessThan(t.getTopLeft(row(12)).dy));
      await t.tap(find.textContaining('나중에 볼게요', findRichText: true).first);
      await t.pumpAndSettle();
      expect(find.text('답장 필요 1건'), findsOneWidget);
      expect(row(11), findsNothing);
      await t.scrollUntilVisible(find.text('접어 둔 1건'), 200, scrollable: find.byType(Scrollable).last);
      expect(sends, isEmpty);
    });
  });

  testWidgets('지원 줄을 누르면 그 공고의 사실과 채용 제안·채팅', (t) async {
    await run(t, (sends, open, counts) async {
      await t.scrollUntilVisible(row(23), 200, scrollable: find.byType(Scrollable).last);
      await t.tap(find.descendant(of: row(23), matching: find.textContaining('박지원', findRichText: true)));
      await t.pumpAndSettle();
      expect(find.text('1.2km · 지난 출근 3/3'), findsOneWidget);
      expect(find.text('저녁 알바'), findsOneWidget);
      expect(find.text('채용 제안하기'), findsOneWidget);
      expect(find.text('채팅 보기'), findsOneWidget);
    });
  });

  testWidgets('공고를 고르면 그 공고만 보이고 공고별 도구와 빈 공고를 열 수 있다', (t) async {
    await run(t, (sends, open, counts) async {
      await t.tap(find.text('전체 공고'));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.widgetWithText(ListTile, '전체 공고'), matching: find.text('지원 6건')), findsOneWidget);
      final job = find.widgetWithText(ListTile, '저녁 알바');
      expect(find.descendant(of: job, matching: find.text('지원 1건')), findsOneWidget);
      await t.tap(job);
      await t.pumpAndSettle();
      expect(find.text('새 지원 1건'), findsOneWidget);
      expect(row(23), findsOneWidget);
      expect(row(11), findsNothing);
      expect(counts.last, 5);
      await t.tap(find.text('저녁 알바').first);
      await t.pumpAndSettle();
      expect(find.text('이 공고 지원자에게 한 번에 메시지'), findsOneWidget);
      expect(find.text('이 공고 조회·지원 숫자'), findsOneWidget);
      expect(find.text('아리 정리 보기'), findsNothing);
      final emptyJob = find.widgetWithText(ListTile, '새 공고');
      await t.ensureVisible(emptyJob);
      await t.tap(emptyJob);
      await t.pumpAndSettle();
      expect(find.text('이 공고엔 아직 지원자가 없어요'), findsOneWidget);
      expect(find.text('전에 일한 분께 묻기'), findsOneWidget);
    });
  });
}
