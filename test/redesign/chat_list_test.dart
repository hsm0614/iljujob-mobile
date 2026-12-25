// 채팅 목록(개편 3묶음): 누구·상태·공고, 고르기, 여러 날 제안을 확정으로 추정하지 않기, 못 불러왔을 때
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';

import 'support.dart';

String ago(int minutes) => DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toIso8601String();

Map<String, dynamic> room(int id, String person, String shop, String job, Map<String, dynamic> more) => {
  'id': id, 'job_id': id, 'job_title': job, 'user_name': person, 'client_company_name': shop,
  'application_status': 'applied', 'client_replied': 1, 'last_sender_type': 'client', 'last_message': '확인했어요',
  'last_sent_at': ago(id * 7), 'unread_count_client': 0, 'unread_count_worker': 0, ...more,
};

List<Map<String, dynamic>> rooms() => [
  room(1, '윤하늘', '잠실 팝업', '잠실 팝업 운영', {
    'last_sender_type': 'worker', 'last_message': '네, 가능합니다. 어디로 가면 될까요?', 'unread_count_client': 1,
  }),
  room(2, '김지민', '서울숲 마켓', '주말 행사 진행', {
    'work_status': 'proposed', 'work_date': dayAfter(8), 'work_dates': [dayAfter(7), dayAfter(8)],
    'application_status': 'confirmed', 'last_message': '근무 제안을 보냈어요.',
  }),
  room(3, '이수빈', '성수 쇼룸', '성수 쇼룸 안내', {
    'work_status': 'accepted', 'work_date': dayAfter(8), 'work_dates': [dayAfter(7), dayAfter(8)],
    'application_status': 'confirmed', 'last_sender_type': 'worker', 'last_message': '내일 9시까지 갈게요.',
    'last_sent_at': ago(60 * 24 * 8),
  }),
  room(4, '최민준', '코엑스 행사', '코엑스 행사 안내', {
    'work_status': 'accepted', 'work_date': dayAfter(0), 'application_status': 'confirmed',
  }),
  room(5, '정서연', '연남 카페', '주말 음료 제조', {
    'work_status': 'completed', 'work_date': dayAfter(-9), 'application_status': 'completed', 'last_message': '고생하셨어요!',
  }),
];

void main() {
  setUpAll(loadAppFonts);
  for (final client in [true, false]) {
    final who = client ? '사장님' : '알바생';
    final prefs = <String, Object>{'userId': 8, 'userType': client ? 'client' : 'worker'};
    for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 640.0, 1.3)]) {
      testWidgets('$who 채팅 목록 ${w.toInt()}', (t) async {
        await runScreen(t, () => ChatListScreen(isClient: client),
            (r) => r.url.path.endsWith('/chat/list') ? rooms() : {}, () async {
          await shot(t, '목록-$who-${w.toInt()}');
          expect(find.text(client ? '윤하늘' : '잠실 팝업'), findsOneWidget);
          expect(find.text('답할 일 1').hitTestable(), findsOneWidget);
          if (w < 390) return;
          // 이틀 묶음의 마지막 하루가 확정이어도 전부 확정이라 하지 않는다
          expect(find.text('날짜별 확인'), findsOneWidget);
          expect(find.text(client ? '제안 답변 대기' : '제안 답변 필요'), findsOneWidget);
          expect(find.text('오늘 근무'), findsOneWidget);
          await t.tap(find.text('답할 일 1'));
          await settle(t);
          expect(find.text('이수빈'), findsNothing);
          expect(find.text(client ? '윤하늘' : '서울숲 마켓'), findsOneWidget);
          await t.tap(find.text('근무'));
          await settle(t);
          expect(find.text(client ? '윤하늘' : '잠실 팝업'), findsNothing);
          expect(find.text(client ? '정서연' : '연남 카페'), findsOneWidget);
        }, width: w, height: h, scale: scale, prefs: prefs);
      });
    }
  }

  testWidgets('못 불러오면 채팅이 없다고 하지 않고 다시 불러온다', (t) async {
    var fail = true;
    await runScreen(t, () => const ChatListScreen(isClient: true),
        (r) => !r.url.path.endsWith('/chat/list') ? {} : fail ? jsonReply({}, 500) : rooms(), () async {
      expect(find.text('채팅을 불러오지 못했어요'), findsOneWidget);
      expect(find.textContaining('채팅이 열려요'), findsNothing);
      await shot(t, '목록-실패-390');
      fail = false;
      await t.tap(find.text('다시 불러오기'));
      await settle(t);
      expect(find.text('윤하늘'), findsOneWidget);
    });
  });

  test('답할 일은 양쪽 같은 뜻', () {
    final r = rooms();
    expect([for (final c in r) chatHasTodo(c, isWorker: false)], [true, false, false, false, false]);
    expect([for (final c in r) chatHasTodo(c, isWorker: true)], [false, true, false, false, false]);
    expect(chatListStage({...r[2], 'work_status': 'cancelled'}, isWorker: true)?.label, '날짜별 확인');
    expect(chatListStage({...r[2], 'application_status': 'cancelled', 'work_status': 'cancelled'}, isWorker: true)?.label, '지원 취소');
    expect(chatListStage({'job_id': 0}, isWorker: true), isNull);
  });

  test('안내는 답할 일이 아니고, 묻는 말만', () {
    for (final x in ['내일 9시까지 와 주실 수 있나요', '가능하세요?', '가능한 시간 알려 주세요', '확인 부탁드려요']) {
      expect(asksReply(x), isTrue, reason: x);
    }
    for (final x in ['2번 출구 앞 안내대로 오시면 돼요.', '확인했어요', '조심히 와 주세요', '도착하면 연락 주세요', '[이미지]', '네 알겠습니다']) {
      expect(asksReply(x), isFalse, reason: x);
    }
  });
}
