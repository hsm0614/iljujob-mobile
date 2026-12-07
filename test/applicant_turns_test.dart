import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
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

  testWidgets('320pt·1.3배에서 사람 단위 차례, 오래 기다린 답장, 사실과 공고 선택', (t) async {
    await run(t, (sends, open, counts) async {
      expect(counts.last, 4);
      expect(find.text('4명'), findsOneWidget);
      expect(find.text('1명'), findsOneWidget);
      expect(find.text('채팅에서 답장하기'), findsNWidgets(2));
      expect(find.text('채용 제안'), findsNWidgets(2));
      expect(find.text('박지원'), findsOneWidget);
      expect(find.text('저녁 알바 · 오전 알바'), findsOneWidget);
      expect(find.text('1.2km'), findsOneWidget);
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('처음'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
      expect(find.textContaining('제안 보낸 지'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('김주차')).dy,
        lessThan(t.getTopLeft(find.text('이질문')).dy),
      );
      final offer = find.descendant(
        of: find.byKey(const ValueKey('applicant-3')),
        matching: find.text('채용 제안'),
      );
      await t.ensureVisible(offer);
      await t.tap(offer);
      await t.pumpAndSettle();
      expect(find.text('채용 제안할 공고 고르기'), findsOneWidget);
      expect(find.text('오전 알바'), findsWidgets);
      expect(find.text('저녁 알바'), findsOneWidget);
    });
  });

  testWidgets('접은 줄은 화면 재진입 뒤에도 유지되고 빠른 답은 해당 방에 한 번 보낸다', (t) async {
    await run(t, (sends, open, counts) async {
      await t.tap(find.text('접기 ▴').first);
      await t.pumpAndSettle();
      expect(find.text('김주차'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await open();
      expect(find.text('김주차'), findsNothing);
      await t.tap(find.text('펼치기 ▾'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('네, 주차돼요'));
      await t.tap(find.text('네, 주차돼요'));
      await t.pumpAndSettle();
      expect(sends, [
        {'roomId': 101, 'message': '네, 주차돼요'},
      ]);
      expect(find.text('채팅에서 답장하기'), findsOneWidget);
      expect(find.text('채용 제안'), findsNWidgets(3));
      expect(counts.last, 4);
      expect(find.text('되돌리기'), findsNothing);
    });
  });

  testWidgets('발송 실패는 카드를 남기고 다시 답할 수 있다', (t) async {
    await run(t, (sends, open, counts) async {
      await t.ensureVisible(find.text('그건 어려워요'));
      await t.tap(find.text('그건 어려워요'));
      await t.pumpAndSettle();
      expect(sends.single, {'roomId': 102, 'message': '그건 어려워요'});
      expect(find.text('채팅에서 답장하기'), findsNWidgets(2));
      expect(find.byType(SnackBar), findsOneWidget);
    }, fail: true);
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
      expect(find.text('바로 공개로 바꾸기'), findsOneWidget);
      expect(find.text('전에 일한 분께 묻기'), findsOneWidget);
    });
  });
}
