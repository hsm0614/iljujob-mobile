import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/phone_interview/phone_interview.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  setUp(() {
    final controller = VisibilityDetectorController.instance;
    final old = controller.updateInterval;
    controller.updateInterval = Duration.zero;
    addTearDown(() => controller.updateInterval = old);
    SharedPreferences.setMockInitialValues({
      'userId': 8,
      'accessToken': 'test',
    });
  });
  testWidgets('동의 오류와 무응답은 지원자 거절로 표시하지 않는다', (t) async {
    for (final pair in const [
      ('consent_format', '통화 시간 차감 없음'),
      ('consent_silent', '응답을 확인하지 못했어요'),
      ('consent_end', '통화 종료'),
    ]) {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: PhoneInterviewLine({
          'call_id': 1,
          'call_status': 'failed',
          'call_reason': pair.$1,
        })),
      ));
      expect(find.textContaining(pair.$2), findsOneWidget);
      expect(find.textContaining('거절'), findsNothing);
    }
  });

  const person = {
    'worker_id': 1,
    'application_id': 11,
    'worker_name': '김하늘',
    'chat_room_id': 101,
  };
  const next = {
    'worker_id': 2,
    'application_id': 12,
    'worker_name': '윤지우',
    'chat_room_id': 102,
  };
  const third = {
    'worker_id': 3,
    'application_id': 13,
    'worker_name': '이서준',
    'chat_room_id': 103,
  };
  Future<void> run(
    WidgetTester t,
    List<Map<String, dynamic>> people,
    Future<void> Function(List<String>) check, {
    int left = 3,
    int minutes = 12,
    bool active = true,
    bool changed = false,
    int hour = 10,
  }) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final calls = <String>[];
    var reads = 0;
    await http.runWithClient(
      () async {
        await t.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: ListView(
                  children: [
                    ApplicantInterviewPanel(
                      group: JobApplicantGroup.fromJson({
                        'job_id': 42,
                        'job_title': '토요일 저녁 홀서빙',
                        'job_status': 'active',
                        'phone_interview_available': active,
                        'applicants': people,
                      }),
                      nowKst: () => DateTime.utc(2026, 12, 21, hour),
                      onRefresh: () async {
                        calls.add('refresh');
                      },
                      onChat: (a) => calls.add('chat${a.workerId}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await check(calls);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 32));
      },
      () => MockClient((r) async {
        final path = r.url.path;
        Object result = {};
        var status = 200;
        if (path.endsWith('/job/42')) {
          reads++;
          result = {
            'available': active,
            'quota': {'kind': 'trial', 'left': left, 'minutesLeft': minutes},
            'questions': [
              {'q': changed && reads > 1 ? '다른 질문' : '토요일 근무 가능하세요?'},
            ],
          };
        } else if (path.endsWith('/ai-consent')) {
          result = {'consent': true};
        } else if (path.endsWith('/billing/summary')) {
          result = {
            'ok': true,
            'forSale': {
              'subscriptions': [
                {
                  'id': 'sub-v4-many',
                  'kind': 'subscription',
                  'name': '많이 올리는 사장님',
                  'amount': 9900,
                  'plan': 'many',
                  'version': 'v4',
                  'phoneTerms': '최대 5통 · 총 20분',
                },
              ],
            },
          };
        } else if (path.endsWith('/call')) {
          calls.add(path.split('/').reversed.elementAt(1));
          if (path.contains('/102/')) status = 409;
          result = {'message': status == 200 ? '예약했어요' : '이미 요청했어요'};
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(result)),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  Future<void> tap(WidgetTester t, String title) async {
    final f = find.text(title);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('첫 지원자 질문 확인·취소에는 발신 없음, 확정 한 번만 요청', (t) async {
    await run(t, [person], (calls) async {
      await tap(t, '전화 면접 질문 확인하기');
      expect(find.text('토요일 근무 가능하세요?'), findsOneWidget);
      await tap(t, '취소');
      expect(calls, isEmpty);
      await tap(t, '전화 면접 질문 확인하기');
      await tap(t, '1명에게 전화 요청하기');
      expect(calls, ['101']);
      await tap(t, '확인');
      expect(calls, ['101', 'refresh']);
    });
  });
  testWidgets('선택한 두 방만 요청, 일부 거절은 명시', (t) async {
    await run(t, [person, next, third], (calls) async {
      await tap(t, '전화할 지원자 고르기');
      await tap(t, '김하늘');
      await tap(t, '윤지우');
      await tap(t, '2명 선택 · 질문 확인하기');
      await tap(t, '2명에게 전화 요청하기');
      expect(calls, ['101', '102']);
      expect(find.textContaining('윤지우 님 · 이미 요청했어요'), findsOneWidget);
    }, left: 2);
  });
  testWidgets('질문 바뀌면 중단', (t) async {
    await run(t, [person], (calls) async {
      await tap(t, '전화 면접 질문 확인하기');
      await tap(t, '1명에게 전화 요청하기');
      expect(calls, isEmpty);
    }, changed: true);
  });
  testWidgets('부재중·이미 예약·취소·제안·대화는 대상에서 제외', (t) async {
    await run(
      t,
      [
        {
          ...person,
          'interview': {'status': 'no_answer', 'id': 1},
        },
        {
          ...next,
          'interview': {'status': 'queued', 'id': 2},
        },
        {...third, 'work_status': 'proposed'},
        {...third, 'last_sender_type': 'client'},
        {...third, 'is_canceled': 1},
      ],
      (calls) async {
        expect(find.textContaining('전화를 받지 않았어요'), findsOneWidget);
        expect(find.textContaining('전화 면접 질문'), findsNothing);
        expect(find.text('전화할 지원자 고르기'), findsNothing);
        await tap(t, '김하늘 님과 직접 채팅');
        expect(calls, ['chat1']);
      },
    );
  });
  testWidgets('잔여 시간 소진 및 추가 대상 있을 때만 구독 제안', (t) async {
    await run(
      t,
      [
        {
          ...person,
          'interview': {'id': 1, 'status': 'done', 'line': '토요일 가능'},
        },
        next,
      ],
      (calls) async {
        expect(find.text('구독 혜택 보기'), findsOneWidget);
        await tap(t, '면접 결과 보기');
        await tap(t, '김하늘 님과 채팅하기');
        expect(calls, ['chat1']);
      },
      minutes: 0,
    );
  });
  testWidgets('추가 대상 없을 때 결과만 표시', (t) async {
    await run(
      t,
      [
        {
          ...person,
          'interview': {'id': 1, 'status': 'done', 'line': '가능'},
        },
      ],
      (calls) async {
        expect(find.text('구독 혜택 보기'), findsNothing);
        expect(find.text('면접 결과 보기'), findsOneWidget);
      },
      left: 0,
    );
  });
  testWidgets('야간 직접 채팅만 허용', (t) async {
    await run(t, [person], (calls) async {
      expect(find.text('전화 면접 질문 확인하기'), findsNothing);
      await tap(t, '김하늘 님과 직접 채팅');
      expect(calls, ['chat1']);
    }, hour: 22);
  });
}
