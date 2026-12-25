// 채팅방(개편 3·4묶음): 날짜별 상태와 답, 앞날 근무의 출근, 전화, 사진 실패, 초안
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/work_confirmation_service.dart';
import 'package:iljujob/presentation/chat/chat_room_components.dart' show AlbailjuChatAppBarTitle;
import 'package:iljujob/presentation/chat/chat_room_controller.dart';
import 'package:iljujob/presentation/chat/chat_room_job_panel.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;
import 'package:provider/provider.dart';

import 'support.dart';

final d1 = dayAfter(22), d2 = dayAfter(23);

WorkConfirmation wc(int id, String date, String status, {int? group = 1, String start = '18:40', String end = '21:40'}) =>
    WorkConfirmation.fromJson({
      'id': id, 'chat_room_id': 1, 'job_id': 7, 'worker_id': 5, 'client_id': 8, 'work_date': date,
      'start_time': start, 'end_time': end, 'hourly_wage': 14000, 'pay_type': '시급', 'status': status,
      'company_name': '잠실 팝업', 'location': '잠실역 2번 출구 앞 안내대', 'group_id': group, 'proposed_at': '2026-12-25 05:00:00',
      if (status != 'proposed') 'accepted_at': '2026-12-25 05:10:00',
    });

class Room extends ChatRoomController {
  Room(String role, {List<WorkConfirmation> work = const [], List<Map<String, dynamic>>? talk, bool confirmed = false})
    : super(chatRoomId: 1, jobInfo: {
        'id': 7, 'title': '잠실 팝업 운영', 'pay': '14000', 'pay_type': '시급', 'start_date': d1, 'end_date': d2,
        'start_time': '18:40', 'end_time': '21:40', 'client_company_name': '잠실 팝업', 'user_name': '윤하늘',
        'client_id': 8, 'worker_id': 5,
      }) {
    userType = role;
    isLoading = false;
    isLoadingJobInfo = false;
    status = 'active';
    isConfirmed = confirmed;
    roomWorkerId = 5;
    workConfirmations = work;
    for (final m in talk ?? chatTalk) {
      upsertMessage(m);
    }
  }
  final accepted = <int>[];

  @override
  Future<void> init() async {}
  @override
  Future<void> respondToWorkConfirmation(WorkConfirmation c, String status, {bool signContract = false, String? identityImpUid}) async {
    accepted.add(c.id);
    workConfirmations = [for (final w in workConfirmations) w.id == c.id ? wc(w.id, w.workDate, status) : w];
    notifyListeners();
  }
}

List<Map<String, dynamic>> get chatTalk => [
  for (final (i, (who, text)) in [
    ('worker', '안녕하세요. 팝업 운영에 지원한 윤하늘입니다.'),
    ('client', '하늘 님, 토요일 저녁 6시 40분부터 가능하세요?'),
    ('worker', '네, 가능합니다. 어디로 가면 될까요?'),
  ].indexed)
    {
      'id': i + 1, 'sender': who, 'message': text, 'is_read': 1,
      'createdAt': DateTime.now().toUtc().subtract(Duration(minutes: 30 - i * 5)).toIso8601String(),
    },
];

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester t, Room room, Future<void> Function() body,
      {double w = 390, double h = 844, double scale = 1, Reply? reply, Map<String, Object> prefs = const {}}) => runScreen(
    t,
    () => ChangeNotifierProvider<ChatRoomController>.value(value: room, child: ChatRoomView(jobInfo: room.jobInfo)),
    reply ?? (r) => r.url.path == '/api/work-confirmation/room/1'
        ? [for (final w in room.workConfirmations) {
            'id': w.id, 'chat_room_id': 1, 'job_id': 7, 'worker_id': 5, 'client_id': 8, 'work_date': w.workDate,
            'start_time': w.startTime, 'end_time': w.endTime, 'hourly_wage': w.hourlyWage, 'pay_type': w.payType,
            'status': w.status, 'group_id': w.groupId,
          }]
        : {},
    body,
    width: w, height: h, scale: scale,
    prefs: {'userId': room.isClient ? 8 : 5, 'userType': room.userType, ...prefs},
  );

  final s1 = shortDay(d1), s2 = shortDay(d2);
  List<WorkConfirmation> part() => [wc(2, d2, 'proposed'), wc(1, d1, 'accepted')];

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    testWidgets('알바생: 하루 확정·하루 답변 필요 $n — 답하는 날이 버튼에', (t) async {
      final room = Room('worker', work: part(), confirmed: true);
      await open(t, room, () async {
        await shot(t, '방-알바생-일부확정-$n');
        expect(find.textContaining('$s1 확정 · $s2 답변 필요'), findsOneWidget);
        expect(find.text('출근 확인'), findsNothing); // 3주 뒤 근무
        await t.tap(find.text('$s2 할게요'));
        await settle(t);
        expect(find.text('$s2 근무를 확정할까요?'), findsOneWidget);
        expect(room.accepted, isEmpty);
        await shot(t, '방-알바생-확정확인-$n');
        await t.tap(find.text('$s2 확정'));
        await settle(t);
        expect(room.accepted, [2]);
      }, w: w, h: h, scale: scale);
    });

    testWidgets('사장님: 일부 확정 $n', (t) async {
      await open(t, Room('client', work: part(), confirmed: true), () async {
        await shot(t, '방-사장님-일부확정-$n');
        expect(find.text('일부 확정'), findsOneWidget);
        expect(find.text('근무 확정'), findsNothing);
        expect(find.text('$s1 확정 · $s2 답변 대기'), findsOneWidget);
      }, w: w, h: h, scale: scale);
    });

    testWidgets('이틀 제안: 날짜별로 답하기 $n', (t) async {
      final room = Room('worker', work: [wc(2, d2, 'proposed'), wc(1, d1, 'proposed')]);
      await open(t, room, () async {
        await shot(t, '방-알바생-이틀제안-$n');
        await t.tap(find.text('날짜별로 답하기'));
        await settle(t);
        await shot(t, '방-알바생-날짜별-$n');
        await t.ensureVisible(find.text('$s1 할게요'));
        await settle(t);
        await t.tap(find.text('$s1 할게요'));
        await settle(t);
        expect(find.textContaining(keepWords('다른 날짜는 답변 전으로 남아요')), findsOneWidget);
        await t.tap(find.text('$s1 확정'));
        await settle(t);
        expect(room.accepted, [1]);
        expect(find.textContaining('$s1 확정 · $s2 답변 필요'), findsOneWidget);
      }, w: w, h: h, scale: scale);
    });

    testWidgets('채용 전 $n', (t) async {
      await open(t, Room('client'), () async {
        await shot(t, '방-사장님-채용전-$n');
        expect(find.text('근무 제안'), findsOneWidget);
        await t.tap(find.byTooltip('첨부하기'));
        await settle(t);
        await shot(t, '방-사장님-더보기-$n');
        for (final x in ['사진', '전화', '공고', '내 번호']) {
          expect(find.text(x).hitTestable(), findsOneWidget);
        }
      }, w: w, h: h, scale: scale);
      await open(t, Room('worker'), () async {
        await shot(t, '방-알바생-채용전-$n');
        expect(find.text('아직 확정 전이에요. 제안이 오면 조건을 확인하세요'), findsOneWidget);
        expect(find.text('지원 취소'), findsOneWidget);
      }, w: w, h: h, scale: scale);
    });
  }

  testWidgets('출근 확인은 지금이 근무 시간대일 때만', (t) async {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    String hm(int h) => '${(kst.hour + h).clamp(0, 23).toString().padLeft(2, '0')}:59';
    Widget panel(List<WorkConfirmation> w) => MaterialApp(home: Scaffold(body: ChatRoomJobPanel(
      jobSource: {'title': '팝업', 'start_date': dayAfter(0), 'end_date': d2, 'start_time': '09:00', 'end_time': '18:00'},
      userType: 'worker', isConfirmed: true, isCompleted: false, status: 'active', workConfirmations: w, onCheckin: () {},
    )));
    await t.pumpWidget(panel([wc(1, dayAfter(0), 'accepted', start: hm(0), end: hm(3) == hm(0) ? '03:00' : hm(3))]));
    expect(find.text('출근 확인'), findsOneWidget);
    await t.pumpWidget(panel([wc(1, d1, 'accepted'), wc(2, d2, 'accepted')]));
    expect(find.text('출근 확인'), findsNothing);
    expect(find.textContaining('도착하면'), findsOneWidget);
  });

  testWidgets('사장님 전화: 확인 뒤에만 정식 조회, 내 번호 보내기와 따로', (t) async {
    final calls = <String>[];
    await open(t, Room('client'), () async {
      await t.tap(find.byTooltip('전화와 연락처'));
      await settle(t);
      await shot(t, '전화-사장님');
      expect(find.text('내 번호 보내기'), findsOneWidget);
      await t.tap(find.text('윤하늘님에게 직접 전화'));
      await settle(t);
      expect(calls, isEmpty);
      await t.tap(find.text('확인하고 보기'));
      await settle(t);
      expect(calls, ['/api/applicants/contact/31']); // 이 공고의 지원 건만
      expect(find.text('010-0000-0000'), findsOneWidget);
      await shot(t, '전화-사장님-번호');
    }, reply: (r) {
      if (r.url.path.startsWith('/api/applicants/contact/')) {
        calls.add(r.url.path);
        return {'worker_phone': '01000000000'};
      }
      if (r.url.path == '/api/applicants/by-client/8') {
        return {'jobs': [
          for (final (job, app) in [(6, 30), (7, 31)])
            {'job_id': job, 'job_title': '공고', 'applicants': [{'application_id': app, 'worker_id': 5, 'worker_name': '윤하늘', 'status': 'pending'}]},
        ]};
      }
      return {};
    });
  });

  testWidgets('아리 전화 면접: 전화 메뉴에 따로 있고, 확인 전에는 요청이 안 간다. 확정 뒤에는 없다', (t) async {
    final posts = <String>[];
    Object reply(dynamic r) {
      if (r.method != 'GET' && '${r.url.path}'.contains('phone-interviews') || '${r.url.path}'.endsWith('/call')) posts.add(r.url.path);
      if (r.url.path == '/api/phone-interviews/room/1') return {'available': true, 'interview': null};
      if (r.url.path == '/api/phone-interviews/job/7') {
        return {'available': true, 'quota': {'kind': 'month', 'left': 3}, 'questions': [{'q': '토요일 저녁에 일할 수 있나요?'}]};
      }
      return {};
    }
    await open(t, Room('client'), () async {
      await t.tap(find.byTooltip('전화와 연락처'));
      await settle(t);
      await shot(t, '전화-사장님-아리-전화-면접');
      await t.tap(find.text('아리 전화 면접'));
      await settle(t);
      // 밤에는 '지금은 전화할 수 없어요', 낮에는 질문 확인 — 어느 쪽이든 걸리지 않았다
      expect(find.text('지금은 전화할 수 없어요').evaluate().length + find.text('전화 면접 확인').evaluate().length, 1);
      expect(posts, isEmpty);
    }, reply: reply);
    await open(t, Room('client', work: [wc(1, d1, 'accepted')], confirmed: true), () async {
      await t.tap(find.byTooltip('전화와 연락처'));
      await settle(t);
      expect(find.text('아리 전화 면접'), findsNothing);
    }, reply: reply);
  });

  testWidgets('알바생 전화: 사장님이 남긴 번호만, 없으면 요청 문구를 쓰던 글 뒤에', (t) async {
    await open(t, Room('worker'), () async {
      await t.enterText(find.byType(TextField), '토요일 가능해요.');
      await t.tap(find.byTooltip('전화와 연락처'));
      await settle(t);
      await shot(t, '전화-알바생-없음');
      expect(find.text('공유받은 번호가 없어요'), findsOneWidget);
      await t.tap(find.text('요청 문구 쓰기'));
      await settle(t);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, startsWith('토요일 가능해요.\n'));
    });
    await open(t, Room('worker', talk: [
      ...chatTalk,
      {'id': 8, 'sender': 'worker', 'message': '사장님 연락처: 010-1111-1111', 'createdAt': DateTime.now().toUtc().toIso8601String()},
      {'id': 9, 'sender': 'client', 'message': '사장님 연락처: 010-0000-0000', 'createdAt': DateTime.now().toUtc().toIso8601String()},
    ]), () async {
      await t.tap(find.byTooltip('전화와 연락처'));
      await settle(t);
      expect(find.text('010-0000-0000'), findsOneWidget);
      await shot(t, '전화-알바생-공유받음');
    });
  });

  testWidgets('사진이 안 올라가면 말풍선에 남아 지우거나 다시 보낸다', (t) async {
    final f = File('${Directory.systemTemp.createTempSync('chat').path}/a.png')
      ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
    final room = Room('worker');
    var uploads = 0;
    await open(t, room, () async {
      // 시험 시계 안에서는 파일 그림이 안 풀려 미리 읽어 둔다(말풍선과 같은 크기)
      await t.runAsync(() => precacheImage(ResizeImage(FileImage(File(f.path)), width: 600), t.element(find.byType(ChatRoomView))));
      await t.runAsync(() => room.sendImage(f));
      await settle(t);
      expect(uploads, 1);
      expect(find.text('전송 실패'), findsOneWidget);
      await shot(t, '사진-실패');
      await t.runAsync(() async {
        await t.tap(find.text('다시 보내기'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settle(t);
      expect(uploads, 2);
      await t.tap(find.text('지우기'));
      await settle(t);
      expect(find.text('전송 실패'), findsNothing);
    }, reply: (r) {
      if (r.url.path != '/api/chat/upload-image') return {};
      uploads++;
      return jsonReply({}, 500);
    });
  });

  testWidgets('320 큰 글씨: 이름·대화가 남고, 키보드를 열어도 대화가 보인다', (t) async {
    final old = [for (final m in chatTalk) {...m, 'createdAt': DateTime.now().toUtc().subtract(Duration(hours: 5, minutes: 9 - (m['id'] as int))).toIso8601String()}];
    for (final (name, room) in [
      ('사장님-답장대기', Room('client', talk: old)),
      ('사장님-일부확정', Room('client', work: part(), confirmed: true)),
      ('알바생-일부확정', Room('worker', work: part(), confirmed: true)),
    ]) {
      await open(t, room, () async {
        final last = find.text('네, 가능합니다. 어디로 가면 될까요?', findRichText: true);
        void visible() {
          final r = t.getRect(last);
          expect(r.height, greaterThan(20));
          expect(t.hitTestOnBinding(r.center).path.any((e) => e.target == t.renderObject(last)), isTrue, reason: '$name 마지막 말이 가려짐');
        }
        if (room.isClient) expect(t.getSize(find.descendant(of: find.byType(AlbailjuChatAppBarTitle), matching: find.text('윤하늘'))).width, greaterThan(55)); // 이름 세 글자 온전히
        visible();
        await shot(t, '작은화면-$name');
        t.view.viewInsets = const FakeViewPadding(bottom: 520); // 논리 260
        await settle(t);
        visible();
        await shot(t, '작은화면-$name-키보드');
        t.view.resetViewInsets();
        await settle(t);
      }, w: 320, h: 568, scale: 1.3);
    }
  });

  testWidgets('쓰던 글은 그 방에만 남는다', (t) async {
    await open(t, Room('client'), () async {
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '2번 출구 앞에서 봬요');
      expect(find.text(keepWords('다른 방 글')), findsNothing);
    }, prefs: {'chat_draft_client_8_1': '2번 출구 앞에서 봬요', 'chat_draft_client_8_2': '다른 방 글', 'chat_draft_worker_5_1': '알바생 글'});
  });
}
