import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart'
    show JobApplicantGroup;
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_components.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:shared_preferences/shared_preferences.dart';

// 아리 정리 1(12-06 대표 "아리 채팅과 사장님·알바생 채팅이 구분이 안 돼"):
// 아리 말은 가운데 연파랑 카드 · 응대 중 띠 · 근무 카드는 맨 위 한 장 · 목록 '아리: '.
// 아리 정리 2(말 줄이기): 사장님 [채용 제안하기] · 확인 카드 [보내기] · '근무' · 꼬리표 '답 기다리는 중/답해 주세요/확정'.
// 캡처: ARI_CAPTURE=1 flutter test test/ari_chat_split_test.dart --update-goldens (test/captures/에 생김, 커밋 안 함)
final _capture = Platform.environment['ARI_CAPTURE'] == '1';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR');
    if (!_capture) return;
    Future<void> load(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        final bytes = File(f).readAsBytesSync();
        l.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await l.load();
    }

    final noto = [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'])
        'assets/fonts/NotoSansKRStd-$w.ttf',
    ];
    await load('NotoSansKR', noto);
    final root =
        Platform.environment['FLUTTER_ROOT'] ??
        File(
          Platform.resolvedExecutable,
        ).parent.parent.parent.parent.parent.path;
    await load('MaterialIcons', [
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  WorkConfirmation wc(
    int id,
    String status, {
    String date = '2099-01-03',
    int? group,
    String? proposedAt,
  }) => WorkConfirmation.fromJson({
    'id': id,
    'chat_room_id': 1,
    'job_id': 1,
    'worker_id': 1,
    'client_id': 1,
    'work_date': date,
    'start_time': '14:30',
    'end_time': '18:30',
    'hourly_wage': 70000,
    'status': status,
    'group_id': group,
    'proposed_at': proposedAt,
    'accepted_at':
        status == 'proposed' || status == 'cancelled'
            ? null
            : '2026-12-06 03:00:00',
  });

  Map<String, dynamic> m(int id, String sender, String text, String at) => {
    'id': id,
    'sender': sender,
    'message': text,
    'createdAt': at,
    'is_read': 1,
  };

  final asking = [
    m(1, 'worker', '안녕하세요, 지원했습니다!', '2026-12-06T04:00:00Z'),
    m(
      2,
      'bot',
      '지원해 주셔서 고마워요. 사장님 대신 몇 가지만 여쭤볼게요.\n1월 3일(토) 14:30~18:30에 오실 수 있어요?',
      '2026-12-06T04:00:10Z',
    ),
    m(3, 'worker', '네 가능해요', '2026-12-06T04:01:00Z'),
    m(4, 'bot', '비슷한 일을 해 보신 적 있어요?', '2026-12-06T04:01:10Z'),
  ];
  final afterOwner = [
    ...asking,
    m(5, 'worker', '카페에서 6개월 했어요', '2026-12-06T04:02:00Z'),
    m(6, 'bot', '정리해서 사장님께 전해 드렸어요. 사장님 답을 기다려 주세요.', '2026-12-06T04:02:10Z'),
    m(7, 'client', '안녕하세요! 토요일에 뵐게요. 앞치마는 매장에 있어요.', '2026-12-06T05:00:00Z'),
    m(8, 'worker', '네 알겠습니다 😊', '2026-12-06T05:01:00Z'),
  ];

  // 앱 버튼 글자는 글꼴을 안 적어 기기 시스템 글꼴로 나온다 — 캡처에서 네모로 나오지 않게 본문 글꼴을 적는다
  ThemeData theme() {
    final t = AppTheme.theme;
    ButtonStyle? f(ButtonStyle? s) => s?.copyWith(
      textStyle: WidgetStatePropertyAll(
        (s.textStyle?.resolve({}) ?? const TextStyle()).copyWith(
          fontFamily: 'NotoSansKR',
        ),
      ),
    );
    return t.copyWith(
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: f(t.elevatedButtonTheme.style),
      ),
      textButtonTheme: TextButtonThemeData(style: f(t.textButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: f(t.outlinedButtonTheme.style),
      ),
      appBarTheme: t.appBarTheme.copyWith(
        titleTextStyle: (t.appBarTheme.titleTextStyle ?? const TextStyle())
            .copyWith(fontFamily: 'NotoSansKR'),
      ),
    );
  }

  Widget room(
    String userType,
    List<Map<String, dynamic>> msgs, {
    List<WorkConfirmation> confirms = const [],
    bool band = false,
    bool panel = false,
    double width = 320,
  }) => MaterialApp(
    theme: theme(),
    debugShowCheckedModeBanner: false,
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, 568)),
      child: Scaffold(
        backgroundColor: AppColors.bgCard,
        body: Column(
          children: [
            if (panel)
              ChatRoomJobPanel(
                jobSource: const {
                  'title': '홀서빙 (주말)',
                  'pay': '70000',
                  'pay_type': '일급',
                  'start_date': '2099-01-03',
                  'start_time': '14:30',
                  'end_time': '18:30',
                },
                userType: userType,
                isConfirmed: false,
                isCompleted: false,
                status: 'active',
                workConfirmationStatus:
                    confirms.isEmpty ? null : confirms.last.status,
                onProposeWorkConfirmation: () {},
              ),
            if (band)
              AriChatBand(isClient: userType == 'client'),
            Expanded(
              child: ChatMessageList(
                messages: msgs,
                scrollController: ScrollController(),
                userType: userType,
                targetName: userType == 'client' ? '김알바' : '카페 일주',
                workConfirmations: confirms,
                inputOverlayHeight: 16,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name, {double h = 568}) async {
    await t.binding.setSurfaceSize(Size(320, h));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await settle(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('captures/$name.png'),
    );
  }

  group('말 줄이기', () {
    test('꼬리표: 사장님 답 기다리는 중 · 알바생 답해 주세요 · 확정 · 출근함 · 끝남', () {
      expect(workPlainLabel(wc(1, 'proposed'), worker: false), '답 기다리는 중');
      expect(workPlainLabel(wc(1, 'proposed'), worker: true), '답해 주세요');
      expect(
        workPlainLabel(wc(1, 'day_before_confirmed'), worker: false),
        '확정',
      );
      expect(
        workPlainLabel(wc(1, 'accepted'), worker: true, arrived: true),
        '출근함',
      );
      expect(workPlainLabel(wc(1, 'completed'), worker: false), '끝남');
      expect(
        workPlainLabel(wc(1, 'proposed', date: '2020-01-01'), worker: false),
        '지난 제안',
      );
      expect(workPlainLabel(wc(1, 'cancelled'), worker: false), '거절됨');
      expect(ariClosingTitle(active: 2), '다른 지원자 2명에게 마감 알리기');
    });

    testWidgets('사장님 카드는 근무·답 기다리는 중, 알바생 카드는 근무 제안·답해 주세요', (t) async {
      Widget host(String u) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 320,
              child: WorkConfirmationCard(
                confirm: wc(1, 'proposed'),
                userType: u,
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(host('client'));
      expect(find.text('근무'), findsOneWidget);
      expect(find.text('답 기다리는 중'), findsOneWidget);
      expect(find.text('근무 제안'), findsNothing);
      await t.pumpWidget(host('worker'));
      expect(find.text('근무 제안'), findsOneWidget);
      expect(find.text('답해 주세요'), findsOneWidget);
    });

    testWidgets('채팅 위 줄: 사장님 [채용 제안하기] (320pt)', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(room('client', asking, panel: true));
      expect(find.widgetWithText(ElevatedButton, '채용 제안하기'), findsOneWidget);
      expect(find.text('채용 제안'), findsNothing);
      expect(t.takeException(), isNull);
    });
  });

  test('제안 총액: 시급은 휴게 빼고, 일급·여러 날, 밤샘', () {
    WorkConfirmation p(int wage, String s, String e, {int id = 1}) => WorkConfirmation.fromJson({
      'id': id, 'chat_room_id': 1, 'job_id': 1, 'worker_id': 1, 'client_id': 1, 'work_date': '2099-01-03',
      'start_time': s, 'end_time': e, 'hourly_wage': wage, 'status': 'proposed',
    });
    expect(proposalTotalText([p(12000, '17:00', '22:00')]), '총 54,000원'); // 5시간 - 30분
    expect(proposalTotalText([p(10000, '22:00', '06:00')]), '총 75,000원'); // 밤샘 8시간 - 30분
    expect(proposalTotalText([p(70000, '14:30', '18:30'), p(70000, '14:30', '18:30', id: 2)]), '2일 총 140,000원');
    expect(proposalTotalText(const []), '');
  });

  group('목록 미리보기', () {
    test('아리 말이면 아리:, 내 말이면 나:, 시스템 안내는 그대로', () {
      expect(chatPreviewText('오실 수 있어요?', 'bot'), '아리: 오실 수 있어요?');
      expect(chatPreviewText('네', 'client', isMine: true), '나: 네');
      expect(chatPreviewText('네', 'worker'), '네');
      expect(
        chatPreviewText('김알바님이 대화 요청을 수락했어요.', 'system'),
        '김알바님이 대화 요청을 수락했어요.',
      );
      expect(chatPreviewText('', 'bot'), '대화가 시작되지 않았어요');
    });
  });

  group('고정 근무 카드 고르기', () {
    test('진행 중인 것 중 최근 · 끝난 것만 있으면 null', () {
      final done = [
        wc(
          1,
          'completed',
          date: '2026-11-01',
          proposedAt: '2026-12-01 00:00:00',
        ),
      ];
      final live = [wc(2, 'accepted', proposedAt: '2026-11-20 00:00:00')];
      final cancelled = [wc(3, 'no_show', proposedAt: '2026-12-05 00:00:00')];
      expect(pinnedWorkGroup([done, live, cancelled]), same(live));
      expect(pinnedWorkGroup([done, cancelled]), isNull); // 끝난 근무만 있으면 고정 안 함(12-06 대표)
      expect(pinnedWorkGroup(const []), isNull);
    });
  });

  group('채팅방 (320pt)', () {
    testWidgets('아리 카드에 다른 말풍선 형식의 보낸 시각', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(room('worker', [
        {'sender': 'bot', 'message': '근무 안내', 'createdAtMs': DateTime(2026, 12, 6, 21, 1).millisecondsSinceEpoch},
      ]));
      expect(find.text('아리'), findsOneWidget);
      expect(find.text('오후 9:01'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
    testWidgets('아리 말은 이름표 카드, 사장님은 고정 카드 없이 공고 줄로 근무 시트(메시지 사이엔 없음)', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        room(
          'client',
          afterOwner,
          confirms: [
            wc(
              1,
              'cancelled',
              proposedAt: '2026-12-06 04:30:00',
            ), // 알바생이 거절한 지난 제안
            wc(2, 'proposed', proposedAt: '2026-12-06 05:30:00'),
          ],
        ),
      );
      await t.pump();
      // 사장님이 말한 뒤엔 아리가 먼저 묻던 구간을 한 줄로 접는다(12-06 대표 "난잡해") — 누르면 펼친다
      expect(find.text('아리'), findsNothing);
      expect(find.text('카페에서 6개월 했어요'), findsNothing);
      await t.tap(find.text('아리가 먼저 물어봤어요 · 펼치기'));
      await t.pump();
      expect(find.text('아리'), findsWidgets);
      expect(find.text('카페에서 6개월 했어요'), findsOneWidget);
      expect(find.byType(PinnedWorkCard), findsNothing); // 사장님은 띠 하나 줄이기(12-06 대표)
      expect(find.byType(WorkConfirmationCard), findsNothing);
      expect(find.text('김알바'), findsWidgets); // 상대 이름은 첫 말풍선 위
      expect(t.takeException(), isNull);

      // 공고 줄(onOpenWork)이 부르는 시트
      final list = t.widget<ChatMessageList>(find.byType(ChatMessageList));
      expect(list.hasWork, isTrue);
      list.openWorkSheet(t.element(find.byType(ChatMessageList)));
      await t.pumpAndSettle();
      expect(
        find.byType(WorkConfirmationCard),
        findsNWidgets(2),
      ); // 지금 것 + 거절된 지난 것
      expect(t.takeException(), isNull);
    });

    testWidgets('알바생: 여러 날 제안은 카드에서 바로 [모두 할게요 (N일)]·총액, 누르면 시트', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        room(
          'worker',
          asking,
          confirms: [
            wc(1, 'proposed', group: 1, proposedAt: '2026-12-06 05:00:00'),
            wc(
              2,
              'proposed',
              date: '2099-01-04',
              group: 1,
              proposedAt: '2026-12-06 05:00:00',
            ),
          ],
        ),
      );
      await t.pump();
      expect(find.text('모두 할게요 (2일)'), findsOneWidget);
      expect(find.text('2일 총 140,000원'), findsOneWidget);
      expect(find.text('어려워요'), findsNothing);
      expect(find.textContaining('외 1일'), findsOneWidget);
      await t.tap(find.textContaining('외 1일'));
      await t.pumpAndSettle();
      expect(find.byType(WorkConfirmationGroupCard), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('응대 중 띠: 사장님·알바생 문구, [멈추기] 없음', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(room('client', asking, band: true));
      expect(
        find.text(keepWords('아리가 먼저 물어봐요 · 사장님이 답하면 아리는 멈춰요')),
        findsOneWidget,
      );
      expect(find.text('멈추기'), findsNothing);
      await t.pumpWidget(room('worker', asking, band: true));
      expect(find.text(keepWords('사장님이 이 답을 보고 골라요 · 두 가지만 답하면 돼요')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('알바생: 하루 제안은 카드에서 바로 [어려워요][할게요]', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      WorkConfirmation? accepted, rejected;
      final c = wc(1, 'proposed', proposedAt: '2026-12-06 05:00:00');
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChatMessageList(
            messages: asking,
            scrollController: ScrollController(),
            userType: 'worker',
            workConfirmations: [c],
            onAcceptWorkConfirmation: (x) => accepted = x,
            onRejectWorkConfirmation: (x) => rejected = x,
          ),
        ),
      ));
      await t.pump();
      expect(find.text('총 70,000원'), findsOneWidget); // 일급
      await t.tap(find.text('할게요'));
      expect(accepted, same(c));
      await t.tap(find.text('어려워요'));
      expect(rejected, same(c));
      expect(t.takeException(), isNull);
    });

    testWidgets('아리 질문 접기: 알바생은 답 안 한 질문을 접지 않는다, 사장님은 지난 것 접음', (t) async {
      const q1 = '지원해 주셔서 고마워요. 사장님 대신 몇 가지만 여쭤볼게요. 1월 3일(토) 14:30~18:30에 오실 수 있어요? 공고 시간 그대로예요.';
      final msgs = [
        m(1, 'worker', '안녕하세요, 지원했습니다!', '2026-12-06T04:00:00Z'),
        m(2, 'bot', q1, '2026-12-06T04:00:10Z'),
        m(3, 'bot', '비슷한 일을 해 보신 적 있어요?', '2026-12-06T04:00:20Z'),
      ];
      int? lines() => t.widget<Text>(find.text(q1)).maxLines;
      await t.pumpWidget(room('worker', msgs));
      expect(lines(), isNull);
      await t.pumpWidget(room('worker', [...msgs, m(4, 'worker', '네 가능해요', '2026-12-06T04:01:00Z')]));
      expect(lines(), 2); // 답한 뒤의 지난 질문은 접는다
      await t.pumpWidget(room('client', msgs));
      expect(lines(), 2);
    });
  });

  group('캡처', skip: !_capture, () {
    testWidgets('1 사장님 방 — 아리 응대 중', (t) async {
      await t.pumpWidget(room('client', asking, band: true));
      await shot(t, '1_owner_ari_asking');
    });
    testWidgets('2 사장님 방 — 아리 끝난 뒤 사장님이 말함', (t) async {
      await t.pumpWidget(
        room(
          'client',
          afterOwner,
          confirms: [wc(2, 'proposed', proposedAt: '2026-12-06 05:30:00')],
        ),
      );
      await shot(t, '2_owner_after_ari');
    });
    testWidgets('3 알바생 방 — 아리 응대 중', (t) async {
      await t.pumpWidget(room('worker', asking, band: true));
      await shot(t, '3_worker_ari_asking');
    });
    testWidgets('4 알바생 방 — 제안 받음', (t) async {
      await t.pumpWidget(
        room(
          'worker',
          afterOwner,
          confirms: [wc(2, 'proposed', proposedAt: '2026-12-06 05:30:00')],
        ),
      );
      await shot(t, '4_worker_proposal');
    });
    testWidgets('5 채팅 목록 미리보기 줄', (t) async {
      Widget line(String title, String preview) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTextStyles.jobMeta),
            const SizedBox(height: 4),
            Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body2.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: AppColors.bgCard,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line('홀서빙 · 김알바', chatPreviewText('비슷한 일을 해 보신 적 있어요?', 'bot')),
                const Divider(height: 1),
                line(
                  '홀서빙 · 이알바',
                  chatPreviewText('토요일에 뵐게요', 'client', isMine: true),
                ),
                const Divider(height: 1),
                line('주방보조 · 박알바', chatPreviewText('네 가능해요', 'worker')),
              ],
            ),
          ),
        ),
      );
      await shot(t, '5_chat_list_preview');
    });

    // ── 2단계: 말 줄이기 ── 가짜 서버(아래 fake) 응답으로 실제 화면을 띄운다
    Future<http.Response> fake(
      http.Request r,
      Map<String, Object> routes,
    ) async {
      final hit =
          routes.entries.where((e) => r.url.path.endsWith(e.key)).firstOrNull;
      return http.Response.bytes(
        utf8.encode(jsonEncode(hit?.value ?? {})),
        hit == null ? 404 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    Map<String, dynamic> card(
      int id,
      String name, {
      String status = 'waiting',
      String? reason,
      String? exp,
    }) => {
      'worker_id': id,
      'name': name,
      'chat_room_id': 100 + id,
      'applied_at': '2026-12-06T04:0$id:00.000Z',
      'status': status,
      'ai_status': 'complete',
      'facts': {
        'available': {
          'value': '1/3(토) 가능',
          'as_of': '2026-12-06T04:10:00.000Z',
        },
        if (exp != null)
          'experience': {'value': exp, 'as_of': '2026-12-06T04:11:00.000Z'},
        'distance_km': {'value': 1.8},
      },
      'reason': reason,
    };
    final group = JobApplicantGroup(
      jobId: 3,
      jobTitle: '홀서빙 (주말)',
      jobStatus: 'active',
      applicants: const [],
      pay: 70000,
      payType: '일급',
      startDate: '2099-01-03',
      startTime: '14:30',
      endTime: '18:30',
      location: '서울 마포구 일주로 1',
    );
    const ai = {'source': 'pilot', 'intro': {}, 'asks': [], 'missing': []};

    Future<void> applicants(
      WidgetTester t,
      String name,
      List cards,
      Map closing,
    ) async {
      SharedPreferences.setMockInitialValues({'ari_ai_intro_seen_v1': true});
      await http.runWithClient(
        () async {
          await t.pumpWidget(
            MaterialApp(
              theme: theme(),
              debugShowCheckedModeBanner: false,
              home: AriApplicantsScreen(group: group),
            ),
          );
          await t.pump();
          await t.pump();
        },
        () => MockClient(
          (r) => fake(r, {
            '/jobs/3/applicants': {'cards': cards},
            '/jobs/3/closing': closing,
            '/jobs/3/ai-reply': ai,
          }),
        ),
      );
      await shot(t, name, h: 700);
    }

    testWidgets('6 사장님 지원자 화면', (t) async {
      await applicants(
        t,
        '6_owner_applicants',
        [
          card(1, '김알바', reason: '가능 날짜가 맞고 카페 경험이 있어요', exp: '카페 6개월'),
          card(2, '박알바'),
        ],
        {'ready': false, 'recipients': []},
      );
    });
    testWidgets('6b 사장님 지원자 화면 — 확정 뒤 마감 알리기', (t) async {
      await applicants(
        t,
        '6b_owner_applicants_after',
        [
          card(
            1,
            '김알바',
            status: 'hired',
            reason: '가능 날짜가 맞고 카페 경험이 있어요',
            exp: '카페 6개월',
          ),
          card(2, '박알바'),
        ],
        {
          'ready': true,
          'recipients': [
            {'worker_id': 2, 'name': '박알바'},
          ],
          'draft': '이번 모집은 마감됐어요.',
        },
      );
    });
    testWidgets('7 [채용 제안하기] 확인 카드', (t) async {
      SharedPreferences.setMockInitialValues({});
      await http.runWithClient(() async {
        await t.pumpWidget(
          MaterialApp(
            theme: theme(),
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: AppColors.bgCard,
              body: SafeArea(
                child: ProposeWorkConfirmationSheet(
                  chatRoomId: 101,
                  jobId: 3,
                  workerId: 1,
                  jobLocation: group.location,
                  defaultWage: 70000,
                  payType: '일급',
                  defaultDate: '2099-01-03',
                  defaultStartTime: '14:30',
                  defaultEndTime: '18:30',
                  onPropose: (_) {},
                ),
              ),
            ),
          ),
        );
        await t.pump();
      }, () => MockClient((r) => fake(r, const {})));
      await shot(t, '7_owner_confirm_sheet', h: 900);
    });
    testWidgets('8 근무 메뉴', (t) async {
      SharedPreferences.setMockInitialValues({});
      final slot = {
        'id': 1,
        'work_date': '2099-01-03',
        'start_time': '14:30',
        'end_time': '18:30',
        'place': null,
        'assignments': [
          {
            'id': 12,
            'status': 'active',
            'answer': 'yes',
            'replaces_id': null,
            'company_name': '카페 일주',
            'slot': {
              'work_date': '2099-01-03',
              'start_time': '14:30',
              'end_time': '18:30',
            },
            'staff': {'id': 3, 'name': '김알바', 'has_app': true},
            'record': {
              'in_at': null,
              'out_at': null,
              'break_min': null,
              'version': 1,
              'state': 'before',
              'next': null,
            },
            'open_correction': null,
          },
        ],
      };
      await http.runWithClient(
        () async {
          await t.pumpWidget(
            MaterialApp(
              theme: theme(),
              debugShowCheckedModeBanner: false,
              home: const AriTodayScreen(),
            ),
          );
          await t.pump();
          await t.pump();
        },
        () => MockClient(
          (r) => fake(r, {
            '/ari/slots': {
              'slots': [slot],
            },
            '/ari/today': {'enabled': true, 'items': []},
          }),
        ),
      );
      await shot(t, '8_owner_work_menu');
    });
    testWidgets('9 사장님 방 — 채팅 위 [채용 제안하기]', (t) async {
      await t.pumpWidget(room('client', afterOwner, panel: true));
      await shot(t, '9_owner_room_hire_button');
    });
    testWidgets('10 사장님 방 — 확정(고정 카드 없음)', (t) async {
      await t.pumpWidget(
        room(
          'client',
          afterOwner,
          panel: true,
          confirms: [wc(2, 'accepted', proposedAt: '2026-12-06 05:30:00')],
        ),
      );
      await shot(t, '10_owner_pinned_confirmed');
    });
  });

  test('홈 내 근무: 공고 근무는 바로 채팅, 답하기·못 감·고친 기록·직원 근무표는 기록 화면(12-06 대표)', () {
    Map a(Object? conf, String answer, [String? next]) => {'confirmation_id': conf, 'answer': answer, 'record': {'next': next}};
    expect(ariHomeOpensChat(a(7, 'yes')), isTrue);
    expect(ariHomeOpensChat(a(7, 'pending')), isFalse);
    expect(ariHomeOpensChat(a(7, 'no')), isFalse);
    expect(ariHomeOpensChat(a(7, 'yes', 'worker')), isFalse);
    expect(ariHomeOpensChat(a(null, 'yes')), isFalse);
  });
}
