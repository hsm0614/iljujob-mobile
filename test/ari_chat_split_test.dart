import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/chat_room_components.dart';
import 'package:iljujob/presentation/chat/message_list.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

// 아리 정리 1(12-06 대표 "아리 채팅과 사장님·알바생 채팅이 구분이 안 돼"):
// 아리 말은 가운데 연파랑 카드 · 응대 중 띠 · 근무 카드는 맨 위 한 장 · 목록 '아리: '.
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
    );
  }

  Widget room(
    String userType,
    List<Map<String, dynamic>> msgs, {
    List<WorkConfirmation> confirms = const [],
    bool band = false,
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
            if (band)
              AriChatBand(
                isClient: userType == 'client',
                onStop: userType == 'client' ? () {} : null,
              ),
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

  Future<void> shot(WidgetTester t, String name) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await settle(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('captures/$name.png'),
    );
  }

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
    test('진행 중인 것 중 최근 · 없으면 최근 · 없으면 null', () {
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
      expect(pinnedWorkGroup([done, cancelled]), same(cancelled));
      expect(pinnedWorkGroup(const []), isNull);
    });
  });

  group('채팅방 (320pt)', () {
    testWidgets('아리 말은 이름표 카드, 근무 카드는 맨 위 한 장만(메시지 사이엔 없음)', (t) async {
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
      expect(find.text('아리 · 자동 안내'), findsWidgets);
      expect(find.byType(PinnedWorkCard), findsOneWidget);
      expect(find.byType(WorkConfirmationCard), findsNothing);
      expect(find.text('김알바'), findsWidgets); // 상대 이름은 첫 말풍선 위
      expect(t.takeException(), isNull);

      await t.tap(find.byType(PinnedWorkCard));
      await t.pumpAndSettle();
      expect(
        find.byType(WorkConfirmationCard),
        findsNWidgets(2),
      ); // 지금 것 + 거절된 지난 것
      expect(t.takeException(), isNull);
    });

    testWidgets('알바생: 답할 제안이면 [답하기], 여러 날은 외 N일', (t) async {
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
      expect(find.text('답하기'), findsOneWidget);
      expect(find.textContaining('외 1일'), findsOneWidget);
      await t.tap(find.text('답하기'));
      await t.pumpAndSettle();
      expect(find.byType(WorkConfirmationGroupCard), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('응대 중 띠: 사장님·알바생 문구, 사장님만 [멈추기]', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(room('client', asking, band: true));
      expect(
        find.text(keepWords('아리가 대신 묻고 있어요 · 사장님이 쓰시면 아리는 멈춰요')),
        findsOneWidget,
      );
      expect(find.text('멈추기'), findsOneWidget);
      await t.pumpWidget(room('worker', asking, band: true));
      expect(find.text(keepWords('아리(자동 안내)가 먼저 몇 가지 여쭤봐요')), findsOneWidget);
      expect(find.text('멈추기'), findsNothing);
      expect(t.takeException(), isNull);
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
  });
}
