import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/presentation/phone_interview/phone_interview.dart';
import 'package:iljujob/presentation/phone_interview/phone_interview_status.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _shots = String.fromEnvironment('ARI_SHOTS');
const _at = '2026-12-18T10:05:00.000Z';
const _queued = {'status': 'queued', 'scheduled_at': _at};
const _done = {
  'status': 'done',
  'verdict': '일부 가능',
  'summary': '월수금 가능 · 운전 가능 · 경험 있음 · 다음 주 월요일부터',
  'answers': [
    {'label': '날짜', 'answer': '월수금 가능'},
    {'label': '경험', 'answer': '서빙 1년'},
  ],
};

class _Room extends ChatRoomController {
  _Room()
    : super(
        chatRoomId: 7,
        jobInfo: {
          'id': 2,
          'title': '남한강 CC 락커 미화',
          'user_name': '김도윤',
          'pay': '110000',
          'pay_type': '일급',
          'start_date': '2099-12-21',
          'start_time': '09:00',
          'end_time': '18:00',
        },
      );

  @override
  Future<void> init() async {} // 소켓이나 실서버에 연결하지 않는다.
}

http.Response _json(Object value, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(value)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('ko_KR');
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    if (_shots.isEmpty) return;
    for (final family in [
      'NotoSansKR',
      'Roboto',
      'MaterialIcons',
      'Jalnan2TTF',
    ]) {
      final loader = FontLoader(family);
      final paths = switch (family) {
        'Jalnan2TTF' => ['assets/fonts/Jalnan2TTF.ttf'],
        'MaterialIcons' => [
          'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
        ],
        _ => [
          for (final w in [
            'Regular',
            'Medium',
            'SemiBold',
            'Bold',
            'ExtraBold',
          ])
            'assets/fonts/NotoSansKRStd-$w.ttf',
        ],
      };
      for (final path in paths) {
        loader.addFont(
          Future.value(ByteData.view(File(path).readAsBytesSync().buffer)),
        );
      }
      await loader.load();
    }
  });

  void setup(WidgetTester t, {bool client = true}) {
    SharedPreferences.setMockInitialValues({
      'accessToken': 'test',
      'userId': 3,
      'userType': client ? 'client' : 'worker',
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize =
        _shots.isEmpty ? const Size(320, 640) : const Size(390, 844);
    t.platformDispatcher.textScaleFactorTestValue = _shots.isEmpty ? 1.3 : 1.0;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/firebase_messaging'),
      (call) async => {'authorizationStatus': 1},
    );
    for (final method in ['logEvent', 'logScreenView']) {
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.firebase_analytics_platform_interface.FirebaseAnalyticsHostApi.$method',
        (_) async =>
            const StandardMessageCodec().encodeMessage(<Object?>[null]),
      );
    }
  }

  Widget app(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.theme,
    home: child,
  );

  Future<void> shot(WidgetTester t, String name) async {
    if (_shots.isEmpty) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(Uri.file('$_shots/$name.png')),
    );
  }

  Future<void> room(WidgetTester t) async {
    setup(t);
    final c =
        _Room()
          ..userType = 'client'
          ..roomWorkerId = 4
          ..isLoading = false
          ..isLoadingJobInfo = false
          ..aiActive = true
          ..status = 'active'
          ..messages = [
            {'id': 1, 'sender': 'worker', 'message': '안녕하세요, 지원했습니다!'},
          ];
    addTearDown(c.dispose);
    await t.pumpWidget(
      app(
        ChangeNotifierProvider<ChatRoomController>.value(
          value: c,
          child: ChatRoomView(jobInfo: c.jobInfo),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  test('시각은 한국 기준 두 자리로 표시한다', () {
    expect(ariCallClock(_at), '19:05');
    expect(ariCallClock('2026-12-18T16:07:00Z'), '01:07');
    expect(ariCallClock(null), isNull);
  });

  for (final client in [true, false]) {
    testWidgets('목록과 화면 기록 역할이 일치한다 · client=$client', (t) async {
      setup(t, client: client);
      final now = DateTime.now().toUtc();
      final screens = <String>[];
      final rooms = [
        for (final (i, state) in ['done', 'queued', null, 'chat'].indexed)
          {
            'id': i + 1,
            'job_id': 2,
            'job_title': i < 2 ? '남한강 CC' : '오크밸리 서빙',
            'user_name': ['정하늘', '김도윤', '박민호', '이수진'][i],
            'client_company_name': '스마일피플',
            'client_replied': 1,
            'last_sender_type':
                i == 1
                    ? 'worker'
                    : i == 2
                    ? 'client'
                    : 'bot',
            'last_sent_at':
                now.subtract(Duration(minutes: i + 1)).toIso8601String(),
            'last_message':
                [
                  '사장님께 이렇게 전했어요 — 월수금 가능',
                  '안녕하세요 지원했습니다',
                  '네 내일 뵙겠습니다',
                  '통화가 안 돼서 채팅으로 질문을 남겼어요',
                ][i],
            'unread_count_client': i < 2 ? 1 : 0,
            'ari_status': state,
            'ari_at': _at,
            'ari_verdict': '일부 가능',
          },
      ];
      await http.runWithClient(
        () async {
          await t.pumpWidget(app(ChatListScreen(isClient: client)));
          await t.pumpAndSettle();
          expect(screens, [client ? 'client_chat_list' : 'worker_chat_list']);
          for (final text in [
            '아리 면접 끝 · 일부 가능',
            '아리 19:05 전화 예정',
          ]) {
            expect(
              find.text(text, findRichText: true),
              client ? findsOneWidget : findsNothing,
            );
          }
          expect(find.text('답할 일 2'), client ? findsOneWidget : findsNothing);
          if (client) await shot(t, 'owner-list');
          await t.drag(find.byType(ListView).last, const Offset(0, -400));
          await t.pumpAndSettle();
          expect(
            find.text('아리 · 채팅으로 물어보는 중'),
            client ? findsOneWidget : findsNothing,
          );
          await t.pumpWidget(const SizedBox());
        },
        () => MockClient((r) async {
          if (r.url.path.endsWith('/screen-view')) {
            screens.add(jsonDecode(r.body)['screen_name']);
          }
          return _json(r.url.path.endsWith('/chat/list') ? rooms : {});
        }),
      );
    });
  }

  for (final conflict in [false, true]) {
    testWidgets('직접 채팅은 예약 취소 성공 때만 입력칸을 연다 · 충돌=$conflict', (t) async {
      var deletes = 0;
      await http.runWithClient(
        () async {
          await room(t);
          expect(find.text('19:05에 아리가 전화해요'), findsOneWidget);
          expect(find.text('가능한 날짜·운전·경험·시작일을 물어볼게요'), findsOneWidget);
          expect(find.text('아리가 전화로 물어볼까요?'), findsNothing);
          if (!conflict) await shot(t, 'owner-queued');
          await t.tap(find.text('직접 채팅할게요'));
          await t.pumpAndSettle();
          expect(deletes, 1);
          expect(
            t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
            !conflict,
          );
          expect(
            find.textContaining('아리 전화를 취소했어요'),
            conflict ? findsNothing : findsOneWidget,
          );
          if (conflict) {
            expect(find.textContaining('통화하고 있어요'), findsOneWidget);
          } else {
            t.view.viewInsets = const FakeViewPadding(bottom: 260);
            await t.pumpAndSettle();
            expect(find.byType(TextField).hitTestable(), findsOneWidget);
          }
          await t.pumpWidget(const SizedBox());
        },
        () => MockClient((r) async {
          if (r.url.path != '/api/phone-interviews/room/7') return _json({});
          if (r.method == 'DELETE') {
            deletes++;
            return _json({
              'message': conflict ? '취소할 전화 예약이 없어요.' : '전화 예약을 취소했어요.',
            }, conflict ? 409 : 200);
          }
          return _json({
            'available': true,
            'interview': deletes == 0 ? _queued : {'status': 'calling'},
          });
        }),
      );
    });
  }

  testWidgets('면접 완료 띠에서 답 자세히와 기존 근무 제안 시트를 연다', (t) async {
    await http.runWithClient(
      () async {
        await room(t);
        expect(find.text('아리 면접 끝 · 일부 가능'), findsOneWidget);
        expect(find.text('근무 제안'), findsOneWidget);
        expect(find.text('제안하기'), findsNothing);
        await shot(t, 'owner-done');
        await t.tap(find.text('답 자세히'));
        await t.pumpAndSettle();
        expect(find.textContaining('서빙 1년'), findsOneWidget);
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        await t.tap(find.text('근무 제안'));
        await t.pumpAndSettle();
        expect(find.byType(ProposeWorkConfirmationSheet), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
      () => MockClient(
        (r) async => _json(
          r.url.path.endsWith('/room/7')
              ? {'available': true, 'interview': _done}
              : {},
        ),
      ),
    );
  });

  testWidgets('방을 열어 둬도 재예약 시각과 완료 결과가 바뀌고 먼저 뜬 띠는 사라진다', (t) async {
    Map interview = _queued;
    await http.runWithClient(
      () async {
        await room(t);
        expect(find.text('19:05에 아리가 전화해요'), findsOneWidget);
        interview = {..._queued, 'scheduled_at': '2026-12-18T10:35:00Z'};
        await t.pump(const Duration(seconds: 30));
        await t.pumpAndSettle();
        expect(find.text('19:35에 아리가 전화해요'), findsOneWidget);
        interview = _done;
        await t.pump(const Duration(seconds: 30));
        await t.pumpAndSettle();
        expect(find.text('직접 채팅할게요'), findsNothing);
        expect(find.text('답 자세히'), findsOneWidget);
        expect(find.text('근무 제안'), findsOneWidget);
      },
      () => MockClient(
        (r) async => _json(
          r.url.path.endsWith('/room/7')
              ? {'available': true, 'interview': interview}
              : {},
        ),
      ),
    );
  });

  testWidgets('게시 직전 질문 저장과 끄기, 시트를 다시 열어도 끈 값 유지', (t) async {
    setup(t);
    final values = <Map?>[];
    Widget card({bool touched = false}) => app(
      Scaffold(
        body: Center(
          child: PhoneInterviewPostCard(
            touched: touched,
            onChanged: values.add,
          ),
        ),
      ),
    );
    await http.runWithClient(() async {
      await t.pumpWidget(card());
      await t.pumpAndSettle();
      expect(values.single?['call'], isTrue);
      await t.tap(find.text('아리가 먼저 물어봐요'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '주말에도 가능하세요?');
      await t.tap(find.text('저장'));
      await t.pumpAndSettle();
      expect(values.last, {'call': true, 'extraQuestion': '주말에도 가능하세요?'});
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(values.last, isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(card(touched: true));
      await t.pumpAndSettle();
      expect(find.text('아리 전화 꺼짐'), findsOneWidget);
      expect(values.last, isNull);
    }, () => MockClient((r) async => _json({'available': true})));
  });

  testWidgets('알바생 안내와 세 가지 선택, 처리 고지', (t) async {
    setup(t, client: false);
    final chosen = <String>[];
    await t.pumpWidget(
      app(
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PhoneInterviewWhenSheet(
              now: DateTime.utc(2027, 1, 1, 4),
              scheduledAt: DateTime.utc(2027, 1, 1, 4, 2),
              sending: false,
              onChoose: chosen.add,
            ),
          ),
        ),
      ),
    );
    expect(find.text('곧 전화가 와요'), findsOneWidget);
    expect(find.textContaining('아리 전화면접 · 070'), findsOneWidget);
    expect(find.textContaining('답은 사장님께만 전해요'), findsOneWidget);
    expect(find.textContaining('한국에이아이통신을 통해 미국 구글'), findsOneWidget);
    await shot(t, 'worker-choice');
    for (final label in ['지금 받을게요', '30분 뒤에', '채팅으로 답할게요']) {
      await t.ensureVisible(find.text(label));
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }
    expect(chosen, ['now', 'later', 'chat']);
  });
}
