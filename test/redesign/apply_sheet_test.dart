// 목록 지원: 조건과 선택 이력서를 한 창에서 보고 '지원 보내기' 한 번(#2369). 가상 공고·가상 응답만 쓴다.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/full_image_view_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

const _worker = {'userId': 8, 'userType': 'worker', 'accessToken': 'mock'};
const _full = {'available_days': '토,일', 'desired_period': 'day', 'has_experience': 1, 'health_cert': 0};

Job _job([Map<String, dynamic> more = const {}]) => Job.fromJson({
  'id': 71, 'client_id': 2, 'title': '홀 서빙', 'company': '호수식당', 'category': '음식점',
  'pay': '13000', 'pay_type': '시급', 'location': '서울 송파구 잠실동',
  'start_date': '2027-12-31', 'end_date': '2028-01-02', 'start_time': '10:00', 'end_time': '17:00',
  'status': 'active', 'description': '손님을 자리로 안내하고 음식을 내어 드려요.',
  'created_at': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String(),
  ...more,
});

/// 가상 서버. 앱이 보낸 요청과 기록을 모아 둔다
class _Server {
  Future<http.Response>? detail;
  DateTime? scheduled;
  final choices = <String>[];
  Map<String, dynamic>? profile;
  bool? applied; // null = 조회 실패
  String? skipped;
  FutureOr<http.Response> Function() onApply;
  final List<Map<String, dynamic>> applies = [], saves = [], events = [], chats = [];
  final List<String> writes = [];
  _Server({this.profile = const {}, this.applied = false, FutureOr<http.Response> Function()? onApply})
      : onApply = onApply ?? (() => jsonReply({'message': '지원 완료'}));

  Future<http.Response> call(http.Request r) async {
    final path = r.url.path;
    if (path.endsWith('/job/71') && detail != null) return detail!;
    if (path.contains('phone-interviews/by-job/')) {
      if (scheduled != null) {
        return jsonReply({'interview': {'id': 9, 'status': 'queued', 'scheduledAt': scheduled!.toIso8601String()}});
      }
      return jsonReply({'interview': skipped==null? null : {'status':'skipped','reason':skipped}});
    }
    if (r.method != 'GET') writes.add(path);
    Map<String, dynamic> body() => Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    if (path.endsWith('/phone-interviews/9/when')) {
      choices.add(body()['when']);
      scheduled = null;
      return jsonReply({'ok': true});
    }
    if (path.endsWith('/job/apply')) {
      applies.add(body());
      return onApply();
    }
    if (path.endsWith('/job/start-chat')) {
      chats.add(body());
      return jsonReply({'roomId': 5});
    }
    if (path.endsWith('/worker/update-profile')) {
      saves.add(body());
      return jsonReply({});
    }
    if (path.endsWith('/tracking/event')) {
      events.add(body());
      return jsonReply({'ok': true});
    }
    if (path.endsWith('/check-applied')) return applied == null ? jsonReply({}, 500) : jsonReply({'applied': applied});
    if (path.endsWith('/worker/profile')) return profile == null ? jsonReply({}, 500) : jsonReply(profile);
    return jsonReply({}, 404);
  }

  List<String> get names => [
    for (final e in events)
      // 사진 권하기는 접수 뒤의 별개 기록
      if (RegExp(r'^worker_apply(?!_photo)').hasMatch('${e['event_type']}')) '${e['event_type']}',
  ];
  Map<String, dynamic> props(String name) =>
      Map<String, dynamic>.from(events.lastWhere((e) => e['event_type'] == name)['properties'] as Map);
}

Finder _text(String s) => find.byWidgetPredicate((w) {
  if (w is! Text) return false;
  final t = (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('\u2060', '').replaceAll('\u00A0', ' ');
  return t.contains(s);
});
final _sheet = _text('지원 전 확인');

void main() {
  setUpAll(() async {
    await loadAppFonts();
    // 알림은 이미 허용한 사람으로 — 지원 뒤 알림 권한 창이 끼지 않게
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/firebase_messaging'),
      (c) async => c.method.contains('ermission') || c.method.contains('Settings') ? <String, int>{'authorizationStatus': 1} : null,
    );
  });

  Future<void> open(WidgetTester t, _Server s, Future<void> Function() body,
      {double width = 390, double height = 844, double scale = 1, bool auto = true, Map<String, dynamic> job = const {}, Map<String, Object> prefs = _worker}) =>
      runScreen(t, () => JobDetailScreen(job: _job(job), autoApply: auto, source: auto ? 'list' : 'other'), s.call, () async {
        await settle(t);
        await body();
      }, width: width, height: height, scale: scale, prefs: prefs);

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 640.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('빈 프로필: 창 하나, 고른 것만 저장하고 한 번 보낸다 $n', (t) async {
      final s = _Server();
      await open(t, s, () async {
        expect(_sheet, findsOneWidget);
        expect(_text('12월 31일(금) ~ 1월 2일(일)'), findsWidgets);
        expect(find.text('일할 수 있는 요일'), findsNothing); // 먼저 묻지 않는다
        expect(find.text('지원 보내기').hitTestable(), findsOneWidget);
        await shot(t, '빈프로필-1-조건_$n');

        await t.ensureVisible(find.text('내 정보 추가하기 (선택)'));
        await t.tap(find.text('내 정보 추가하기 (선택)'));
        await settle(t);
        expect(find.text('지원 보내기').hitTestable(), findsOneWidget); // 펼쳐도 버튼은 그 자리
        await shot(t, '빈프로필-2-펼침_$n');
        for (final v in ['일', '토', '있어요', '없어요', '없어요', '하루만']) { // 없어요 두 번 = 다시 비움
          await t.ensureVisible(find.text(v));
          await t.pump();
          await t.tap(find.text(v));
          await t.pump();
        }
        await t.ensureVisible(find.text('선택 마치고 접기'));
        await t.pump();
        await t.tap(find.text('선택 마치고 접기'));
        await settle(t);
        expect(find.text('내 정보 2개 선택 · 수정'), findsOneWidget);
        await shot(t, '빈프로필-3-고름_$n');

        await t.tap(find.text('지원 보내기'));
        await settle(t);
        expect(s.applies, hasLength(1));
        expect(s.saves.single, {'workerId': 8, 'id': 8, 'available_days': '토,일', 'desired_period': 'day'});
        expect(_sheet, findsNothing);
        expect(_text('사장님이 먼저 보는 4가지'), findsNothing); // 두 번째 창이 없다
        expect(s.names, ['worker_apply_sheet_open', 'worker_apply_options_open', 'worker_apply_tap', 'worker_apply_send', 'worker_apply_complete']);
        expect(s.events.where((e) => s.names.contains(e['event_type'])).map((e) => e['attempt_id']).toSet(), hasLength(1));
      }, width: w, height: h, scale: scale);
    });

    testWidgets('채운 프로필: 더 묻지 않는다 $n', (t) async {
      final s = _Server(profile: _full);
      await open(t, s, () async {
        expect(_sheet, findsOneWidget);
        expect(_text('내 정보'), findsNothing);
        expect(_text('빈칸이 있어도'), findsNothing);
        await shot(t, '채운프로필_$n');
        await t.tap(find.text('지원 보내기'));
        await settle(t);
        expect(s.applies, hasLength(1));
        expect(s.saves, isEmpty);
        expect(s.chats, hasLength(1));
        await settle(t);
        expect(_text('채용이 확정되면'), findsOneWidget);
        await shot(t, '접수-완료_$n');
      }, width: w, height: h, scale: scale);
    });

    testWidgets('닫으면 안 보내고 상세에 남고, 고른 것은 다시 열어도 있다 $n', (t) async {
      final s = _Server();
      await open(t, s, () async {
        await t.ensureVisible(find.text('내 정보 추가하기 (선택)'));
        await t.tap(find.text('내 정보 추가하기 (선택)'));
        await settle(t);
        await t.ensureVisible(find.text('하루만'));
        await t.pump();
        await t.tap(find.text('하루만'));
        await t.pump();
        await t.tap(find.byTooltip('보내지 않고 닫기'));
        await settle(t);
        expect(_sheet, findsNothing);
        expect(find.byType(JobDetailScreen), findsOneWidget);
        expect(s.applies, isEmpty);
        expect(s.saves, isEmpty);
        expect(s.names, ['worker_apply_sheet_open', 'worker_apply_options_open', 'worker_apply_sheet_close']);
        expect(s.props('worker_apply_sheet_close'), containsPair('stage', 'before_send'));
        await shot(t, '닫은-뒤-상세_$n');
        final again = t.getCenter(find.text('지원하기'));
        await t.tapAt(again);
        await t.tapAt(again); // 창이 올라오기 전 두 번
        await settle(t);
        expect(_sheet, findsOneWidget);
        expect(find.text('내 정보 1개 선택 · 수정'), findsOneWidget);
      }, width: w, height: h, scale: scale);
    });

    testWidgets('빠르게 여러 번 눌러도 한 번만, 보내는 동안 못 닫는다 $n', (t) async {
      final reply = Completer<http.Response>();
      final s = _Server(profile: _full, onApply: () => reply.future);
      await open(t, s, () async {
        final at = t.getCenter(find.text('지원 보내기'));
        for (var i = 0; i < 4; i++) {
          await t.tapAt(at); // 화면이 다시 그려지기 전에 연달아
        }
        await t.pump(const Duration(milliseconds: 50));
        await t.tapAt(at);
        await settle(t);
        expect(s.applies, hasLength(1));
        expect(find.text('보내는 중…'), findsOneWidget);
        await t.tapAt(const Offset(20, 40)); // 바깥
        await settle(t);
        expect(_sheet, findsOneWidget);
        await shot(t, '보내는-중_$n');
        reply.complete(jsonReply({'message': '지원 완료'}));
        await settle(t);
        expect(_sheet, findsNothing);
        expect(s.applies, hasLength(1));
        expect(s.names.where((e) => e == 'worker_apply_tap'), hasLength(1));
      }, width: w, height: h, scale: scale);
    });

    testWidgets('실패하면 창에 이유가 남고 다시 보낼 수 있다 $n', (t) async {
      var n0 = 0;
      final s = _Server(onApply: () => n0++ == 0 ? jsonReply({}, 500) : jsonReply({'message': '지원 완료'}));
      await open(t, s, () async {
        await t.tap(find.text('지원 보내기'));
        await settle(t);
        expect(_text('지원하지 못했어요').hitTestable(), findsOneWidget);
        await shot(t, '실패_$n');
        await t.tap(find.text('다시 보내기'));
        await settle(t);
        expect(s.applies, hasLength(2));
        expect(_sheet, findsNothing);
        expect(s.props('worker_apply_fail'), allOf(containsPair('reason', 'server'), containsPair('status', 500)));
        expect(s.names.last, 'worker_apply_complete');
      }, width: w, height: h, scale: scale);
    });

    testWidgets('상세에서 이력서가 완성된 사람도 지원 전 연락 방식을 고른다 $n', (t) async {
      final s = _Server(profile: _full)..detail = Future.value(jsonReply({'phone_interview': true}));
      await open(t, s, () async {
        await shot(t, 'detail-start-$n');
        await t.tap(find.text('지원하기').hitTestable());
        await settle(t);
        expect(s.applies, isEmpty);
        await shot(t, 'detail-choice-$n');
        await t.tap(find.text('채팅으로 받을게요').hitTestable());
        await settle(t);
        await t.tap(find.byTooltip('보내지 않고 닫기').hitTestable());
        await settle(t);
        expect(s.applies, isEmpty);
        await t.tap(find.text('지원하기').hitTestable());
        await settle(t);
        expect(find.text('전화로 받을게요').hitTestable(), findsOneWidget);
        await shot(t, 'detail-chat-$n');
        await t.tap(find.text('지원 보내기').hitTestable());
        await settle(t);
        expect(s.applies.single['interviewMode'], 'chat');
        expect(s.chats.single.containsKey('phoneInterviewConsent'), isFalse);
        expect(_text('이번엔 전화 없이 채팅'), findsOneWidget);
        await shot(t, 'detail-done-$n');
      }, auto: false, width: w, height: h, scale: scale, job: {'phone_interview': true});
    });

    testWidgets('상세에서 전화로 지원 후 예약을 채팅으로 바꾼다 $n', (t) async {
      final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
      final s = _Server(profile: _full)
        ..detail = Future.value(jsonReply({'phone_interview': true}))
        ..scheduled = DateTime.utc(kst.year, kst.month, kst.day + 1);
      await open(t, s, () async {
        await t.tap(find.text('지원하기').hitTestable());
        await settle(t);
        await t.tap(find.text('지원 보내기').hitTestable());
        await settle(t);
        expect(s.applies.single['interviewMode'], 'phone');
        expect(_text('내일 오전 9시쯤').hitTestable(), findsOneWidget);
        await shot(t, 'detail-queued-$n');
        await t.tap(find.text('채팅으로 답할게요').hitTestable());
        await settle(t);
        expect(s.choices, ['chat']);
        expect(_text('이번엔 전화 없이 채팅'), findsOneWidget);
        expect(s.applies, hasLength(1));
        await shot(t, 'detail-switched-$n');
      }, auto: false, width: w, height: h, scale: scale, job: {'phone_interview': true});
    });

    testWidgets('상세에서 채팅을 고른 뒤 다시 보내도 전화가 신청되지 않는다 $n', (t) async {
      var attempts = 0;
      final s = _Server(profile: _full, onApply: () => ++attempts == 1
          ? jsonReply({}, 500)
          : jsonReply({'message': '지원 완료'}))
        ..detail = Future.value(jsonReply({'phone_interview': true}));
      await open(t, s, () async {
        await t.tap(find.text('지원하기').hitTestable());
        await settle(t);
        await t.tap(find.text('채팅으로 받을게요').hitTestable());
        await settle(t);
        await t.tap(find.text('지원 보내기').hitTestable());
        await settle(t);
        expect(s.chats, isEmpty);
        expect(_text('지원하지 못했어요').hitTestable(), findsOneWidget);
        await t.tap(find.text('다시 보내기').hitTestable());
        await settle(t);
        expect(s.applies.map((a) => a['interviewMode']), ['chat', 'chat']);
        expect(s.chats.single.containsKey('phoneInterviewConsent'), isFalse);
      }, auto: false, width: w, height: h, scale: scale, job: {'phone_interview': true});
    });

    testWidgets('전화 면접은 고지를 보고 지원 전 채팅으로 바꿀 수 있다 $n', (t) async {
      final server = _Server();
      await open(
        t,
        server,
        () async {
          expect(_text('아리(AI)가 전화해요').hitTestable(), findsOneWidget);
          expect(find.text('채팅으로 받을게요').hitTestable(), findsOneWidget);
          expect(_text('시급 13,000원').hitTestable(), findsOneWidget);
          await shot(t, '전화면접-고지_$n');
          await t.tap(find.text('채팅으로 받을게요').hitTestable());
          await settle(t);
          await t.tap(find.text('지원 보내기'));
          await settle(t);
          expect(server.applies.single['interviewMode'], 'chat');
          expect(server.chats.single.containsKey('phoneInterviewConsent'), isFalse);
        },
        width: w,
        height: h,
        scale: scale,
        job: {'phone_interview': 1},
      );
    });

    testWidgets('지원할 때 통화 소진으로 채팅이 되면 완료 창에도 알린다 $n', (t) async {
      final server = _Server()..skipped = 'quota_trial';
      await open(
        t,
        server,
        () async {
          await t.tap(find.text('지원 보내기'));
          await settle(t);
          expect(server.applies.single['interviewMode'], 'phone');
          expect(_text('이번엔 전화 없이 채팅'), findsOneWidget);
          await shot(t, '전화대신채팅-$n');
        },
        width: w,
        height: h,
        scale: scale,
        job: {'phone_interview': 1},
      );
    });

    testWidgets('12주 공고의 시간과 장소가 보이고 월별 달력을 봐도 보내지 않는다 $n', (t) async {
      final server = _Server();
      final days = [
        for (int i = 0; i < 12; i++)
          for (int j = 0; j < 5; j++) DateTime(2027, 1, 4 + i * 7 + j).toIso8601String().split('T').first,
      ];
      await open(
        t,
        server,
        () async {
          expect(_text('총 60일').hitTestable(), findsOneWidget);
          await shot(t, '26b-$n');
          final link = find.text(w == 320 ? '달력 보기' : '전체 날짜 보기  ›').hitTestable();
          expect(_text('잠실동').hitTestable(), findsOneWidget);
          if (w == 320) expect(_text('이름·연락처·공개 이력서를 사장님께').hitTestable(), findsOneWidget);
          await t.tap(link);
          await settle(t);
          expect(_text('2027년 1월'), findsOneWidget);
          expect(_text('20일 근무'), findsOneWidget);
          for (int m = 2; m <= 3; m++) {
            await t.tap(find.byTooltip('다음 달'));
            await settle(t);
            expect(_text('2027년 $m월'), findsOneWidget);
            expect(_text('20일 근무'), findsOneWidget);
          }
          await shot(t, '26c-$n');
          expect(find.textContaining('총 60일${w == 320 ? "\n" : " · "}하루만 해도 돼요').hitTestable(), findsOneWidget);
          expect(server.applies, isEmpty);
          await t.tap(find.text('확인').hitTestable());
          await settle(t);
          await t.tap(find.byTooltip('보내지 않고 닫기').hitTestable());
          await settle(t);
          await shot(t, '26-$n');
        },
        width: w,
        height: w == 320 ? 568 : h,
        scale: scale,
        job: {
          'title': '행사 방문객 접수',
          'phone_interview': 1,
          'category': '이벤트·행사',
          'start_date': days.first,
          'end_date': days.last,
          'posting_dates': days,
          'attendance_rule': 'any',
          'start_time': '11:00',
          'end_time': '18:00',
          'pay': '15000',
          'location': '서울 송파구 잠실동',
        },
      );
    });

    testWidgets('이력서 비공개면 더 적으라고 하지 않는다 $n', (t) async {
      await open(t, _Server(profile: {'resume_consent': 0}), () async {
        expect(_text('공개를 꺼 둔 이력서는 보이지 않아요'), findsOneWidget);
        expect(_text('내 정보 추가하기'), findsNothing);
        await shot(t, '이력서-비공개_$n');
      }, width: w, height: h, scale: scale);
    });
  }

  testWidgets('답이 끊겨도 접수됐으면 완료로, 모르면 다시 보내도 한 번뿐이라고 알린다', (t) async {
    // 요청은 닿았는데 답만 끊긴 경우 — 접수 여부를 먼저 물어본다
    final landed = _Server(profile: _full);
    landed.onApply = () {
      landed.applied = true;
      throw const SocketException('끊김');
    };
    await open(t, landed, () async {
      await t.tap(find.text('지원 보내기'));
      await settle(t);
      expect(landed.applies, hasLength(1));
      expect(_sheet, findsNothing);
      expect(landed.props('worker_apply_complete'), containsPair('recovered', 1));
      expect(landed.names, isNot(contains('worker_apply_fail')));
    });

    // 못 닿은 줄 알았는데 다시 보내니 '이미 지원' — 앞 전송이 접수된 것이다
    var n = 0;
    late final _Server late;
    late = _Server(profile: _full, onApply: () {
      if (n++ == 0) throw const SocketException('끊김');
      late.applied = true; // 앞 전송이 뒤늦게 접수됐다
      return jsonReply({'message': '이미 지원한 공고입니다'}, 409);
    });
    await open(t, late, () async {
      await t.tap(find.text('지원 보내기'));
      await settle(t);
      expect(_text('아직 보내지 못했어요').hitTestable(), findsOneWidget);
      await t.tap(find.text('다시 보내기'));
      await settle(t);
      expect(_text('이미 지원한 공고예요'), findsNothing);
      expect(late.names.last, 'worker_apply_complete');
    });
  });

  testWidgets('답을 놓친 뒤에도 예전 지원·끝난 근무는 새 접수로 세지 않는다', (t) async {
    // (보내기 전 조회, 답을 놓친 뒤 조회, 재시도 때 서버 문구, 화면 문구, 기록 이유)
    for (final (before, after, server, text, reason) in [
      (null, true, '', '이미 지원한 공고예요', 'duplicate'), // 처음 조회 실패 + 예전 지원 또는 끝난 근무
      (null, null, '이미 지원한 공고입니다', '이미 지원한 공고예요', 'duplicate'),
      (null, null, '이미 완료한 알바입니다.', '이미 완료한 알바예요', 'completed_before'),
      (false, false, '이미 완료한 알바입니다.', '이미 완료한 알바예요', 'completed_before'), // 취소 표시가 남은 끝난 근무
    ]) {
      var n = 0;
      late final _Server s;
      s = _Server(profile: _full, applied: before, onApply: () {
        s.applied = after;
        if (n++ == 0) throw const SocketException('끊김');
        return jsonReply({'message': server}, 409);
      });
      await open(t, s, () async {
        await t.tap(find.text('지원 보내기'));
        await settle(t);
        if (after != true) {
          await t.tap(find.text('다시 보내기'));
          await settle(t);
        }
        expect(_sheet, findsNothing);
        expect(_text(text), findsOneWidget);
        expect(s.names, isNot(contains('worker_apply_complete')));
        expect(s.props('worker_apply_fail'), containsPair('reason', reason));
        expect(s.chats, isEmpty);
      });
    }
  });

  testWidgets('고르기만 하고 닫거나 나가면 프로필은 그대로다', (t) async {
    for (final close in ['×', '바깥', '끌어내리기', '뒤로']) {
      final s = _Server();
      await open(t, s, () async {
        final before = jsonEncode(s.profile);
        await t.tap(find.text('내 정보 추가하기 (선택)'));
        await settle(t);
        for (final v in ['토', '하루만', '해 봤어요', '있어요']) {
          await t.ensureVisible(find.text(v));
          await t.pump();
          await t.tap(find.text(v));
          await t.pump();
        }
        switch (close) {
          case '×':
            await t.tap(find.byTooltip('보내지 않고 닫기'));
          case '바깥':
            await t.tapAt(const Offset(20, 40));
          case '끌어내리기':
            await t.fling(_sheet, const Offset(0, 500), 3000);
          case '뒤로':
            await t.binding.handlePopRoute();
        }
        await settle(t);
        expect(_sheet, findsNothing, reason: close);
        await t.pumpWidget(const SizedBox()); // 화면도 나간다
        await t.pump(const Duration(seconds: 6));
        expect(s.saves, isEmpty, reason: close);
        expect(s.applies, isEmpty, reason: close);
        expect(s.writes.where((p) => p.contains('/worker/') || p.contains('profile')), isEmpty, reason: close);
        expect(jsonEncode(s.profile), before);
      });
    }
  });

  testWidgets('보내는 중 끌어내려 닫아도 한 번만 보내고 결과를 상세에서 알린다', (t) async {
    final reply = Completer<http.Response>();
    final s = _Server(profile: _full, onApply: () => reply.future);
    await open(t, s, () async {
      await t.tap(find.text('지원 보내기'));
      await t.pump();
      await t.fling(_sheet, const Offset(0, 500), 3000);
      await settle(t);
      await t.tapAt(t.getCenter(find.byType(AppPrimaryButton).last)); // 상세 버튼은 처리 중
      await t.pump();
      reply.complete(jsonReply({}, 500));
      await settle(t);
      expect(s.applies, hasLength(1));
      expect(_text('지원하지 못했어요'), findsOneWidget);
    });
  });

  testWidgets('세션이 끝났으면 로그인하라고 알린다', (t) async {
    final s = _Server(profile: _full, onApply: () => jsonReply({}, 401));
    await open(t, s, () async {
      await t.tap(find.text('지원 보내기'));
      await settle(t);
      expect(_text('로그인이 필요해요'), findsOneWidget);
    });
  });

  testWidgets('마감·중복·정지는 창을 닫고 상세에서 이유를 알린다', (t) async {
    for (final (status, text, reason) in [
      (410, '마감된 공고예요', 'closed'),
      (409, '이미 지원한 공고예요', 'duplicate'),
      (423, '정지 상태에서는', 'blocked'),
    ]) {
      final s = _Server(profile: _full, onApply: () => jsonReply({}, status));
      await open(t, s, () async {
        await t.tap(find.text('지원 보내기'));
        await settle(t);
        expect(_sheet, findsNothing);
        expect(_text(text), findsWidgets);
        expect(s.props('worker_apply_fail'), containsPair('reason', reason));
        expect(s.names, isNot(contains('worker_apply_complete')));
      });
    }
  });

  testWidgets('이미 지원·마감·외부 신청·비로그인은 지원 창을 띄우지 않는다', (t) async {
    for (final (server, job, prefs) in [
      (_Server(applied: true), <String, dynamic>{}, _worker),
      (_Server(), {'status': 'closed'}, _worker),
      (_Server(), {'external_apply_enabled': 1, 'external_apply_url': 'https://example.com/apply'}, _worker),
      (_Server(), <String, dynamic>{}, <String, Object>{}),
    ]) {
      await open(t, server, () async {
        expect(_sheet, findsNothing);
        expect(server.applies, isEmpty);
      }, job: job, prefs: prefs);
    }
  });

  testWidgets('상세에서 선택 항목을 닫으면 미접수 안내, 다시 열고 추가 정보 없이 한 번만 접수', (t) async {
    final s = _Server();
    await open(t, s, () async {
      await t.tap(find.text('지원하기').hitTestable());
      await settle(t);
      expect(find.text('일할 수 있는 요일'), findsNothing);
      await t.tap(find.text('내 정보 추가하기 (선택)').hitTestable());
      await settle(t);
      expect(find.text('일할 수 있는 요일'), findsOneWidget);
      await t.tapAt(const Offset(10, 10));
      await settle(t);
      expect(s.applies, isEmpty);
      expect(_text('아직 지원하지 않았어요'), findsOneWidget);
      expect(s.names, contains('worker_apply_options_open'));
      expect(s.props('worker_apply_sheet_close')['stage'], 'before_send');
      await t.pump(const Duration(seconds: 5));
      await settle(t);
      await t.tap(find.text('지원하기').hitTestable());
      await settle(t);
      await t.tap(find.text('이대로 지원하기').hitTestable());
      await settle(t);
      expect(s.applies, hasLength(1));
      expect(s.names.where((e) => e == 'worker_apply_send'), hasLength(1));
    }, auto: false);
  });

  testWidgets('이력서를 작성하는 동안 전화가 켜져도 안내하지 않은 전화는 신청하지 않는다', (t) async {
    final detail = Completer<http.Response>();
    final s = _Server()..detail = detail.future;
    await open(t, s, () async {
      await t.tap(find.text('지원하기').hitTestable());
      await settle(t);
      expect(find.text('이대로 지원하기'), findsOneWidget);
      detail.complete(jsonReply({'phone_interview': true}));
      await settle(t);
      expect(_text('지원 전에 채팅으로 바꿀 수 있어요'), findsOneWidget);
      await t.tap(find.text('이대로 지원하기').hitTestable());
      await settle(t);
      expect(s.applies.single['interviewMode'], 'chat');
    }, auto: false);
  });

  testWidgets('상세를 읽고 누르면 확인 창 없이 바로 보낸다', (t) async {
    final s = _Server(profile: _full);
    await open(t, s, () async {
      final at = t.getCenter(find.text('지원하기'));
      await t.tapAt(at);
      await t.tapAt(at);
      await settle(t);
      expect(_sheet, findsNothing);
      expect(s.applies, hasLength(1));
      expect(s.applies.single['interviewMode'], 'chat');
      expect(s.names, ['worker_apply_tap', 'worker_apply_send', 'worker_apply_complete']);
      expect(s.props('worker_apply_tap'), containsPair('entry', 'detail'));
    }, auto: false);
  });

  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 640.0, 1.3)]) {
    final n = w.toInt();
    testWidgets('전단과 사진: 안내문 바로 열기·크게 보기·확대 $n', (t) async {
      const photo = 'https://example.com/photo.png', poster = 'https://example.com/poster.png';
      await _fakeImage(t, photo, 'scene', 1200, 700);
      await _fakeImage(t, poster, 'light', 800, 1200);
      await open(t, _Server(), () async {
        expect(_text('모집 안내문 보기'), findsOneWidget);
        await shot(t, '전단과사진-1-위_$n');
        await t.tap(_text('모집 안내문 보기'));
        await settle(t);
        expect(find.byType(FullImageGalleryScreen), findsOneWidget);
        expect(find.text('2/2'), findsOneWidget); // 전단부터 열린다
        await shot(t, '전단과사진-2-크게_$n');
        double zoom() => t.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value.getMaxScaleOnAxis();
        final c = t.getCenter(find.byType(InteractiveViewer));
        await t.tapAt(c);
        await t.pump(const Duration(milliseconds: 80));
        await t.tapAt(c);
        await settle(t);
        expect(zoom(), closeTo(2.5, .01));
        await shot(t, '전단과사진-3-확대_$n');
        await t.pageBack();
        await settle(t);
        await t.scrollUntilVisible(find.text('모집 안내문'), 200, scrollable: find.byType(Scrollable).first);
        await settle(t);
        await shot(t, '전단과사진-4-본문_$n');
      }, width: w, height: h, scale: scale, auto: false, job: {'image_urls': [photo, poster]});
      imageCache.clear();
    });

    testWidgets('사진을 못 받으면 다시 불러오기를 준다 $n', (t) async {
      const url = 'https://example.com/none.png';
      await open(t, _Server(), () async {
        await settle(t);
        expect(find.text('사진을 불러오지 못했어요'), findsOneWidget);
        final retry = find.text('다시 불러오기', findRichText: true);
        await Scrollable.ensureVisible(t.element(retry), alignment: .5);
        await settle(t);
        expect(retry.hitTestable(), findsOneWidget);
        await shot(t, '사진-실패_$n');
        // 누르기 전후 실패 문구가 같아도 이전 그림을 버리고 다시 요청했는지 확인한다.
        final key = await ResizeImage.resizeIfNeeded(1200, null, const NetworkImage(url)).obtainKey(ImageConfiguration.empty);
        await _fakeImage(t, url, 'retry-placeholder', 8, 8);
        expect(imageCache.containsKey(key), isTrue);
        await t.tap(retry.hitTestable());
        await settle(t);
        expect(imageCache.containsKey(key), isFalse);
        expect(find.text('사진을 불러오지 못했어요'), findsOneWidget); // 또 실패해도 다시 누를 수 있다
        expect(retry.hitTestable(), findsOneWidget);
        await const NetworkImage(url).evict();
      }, width: w, height: h, scale: scale, auto: false, job: {'image_urls': [url]});
    });
  }
}

/// 네트워크 대신 그림 캐시에 넣어 둔다. SHOT_IMAGES 폴더가 있으면 시안의 가상 그림을 쓴다
Future<void> _fakeImage(WidgetTester t, String url, String name, int w, int h) async {
  final img = (await t.runAsync(() async {
    final dir = Platform.environment['SHOT_IMAGES'];
    final f = dir == null ? null : Directory(dir).listSync().whereType<File>().where((f) => f.path.split('/').last.startsWith(name)).firstOrNull;
    if (f != null) return (await (await ui.instantiateImageCodec(await f.readAsBytes())).getNextFrame()).image;
    final r = ui.PictureRecorder();
    Canvas(r).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFFFFCC55));
    return r.endRecording().toImage(w, h);
  }))!;
  for (final p in <ImageProvider>[NetworkImage(url), ResizeImage.resizeIfNeeded(1200, null, NetworkImage(url))]) {
    final key = await p.obtainKey(ImageConfiguration.empty);
    imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: img.clone()))));
  }
}
