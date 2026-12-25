// 7묶음: 알바생 마이·근무 제안과 계약서·프로필 미리보기·알림 설정·알림함·바뀐 계약서
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/presentation/contract/contract_change_screen.dart';
import 'package:iljujob/presentation/screens/mypagescreen/notification_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_my_page_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/notification_inbox_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/work_requests_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/worker_profile_screen.dart';
import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

const _me = {'userId': 77, 'userType': 'worker', 'accessToken': 't', 'workerName': '윤하늘'};

List<Map> _rooms() => [
  {'id': 1, 'job_id': 11, 'client_company_name': '한빛 잠실 팝업', 'job_title': '주말 팝업 안내', 'work_status': 'proposed',
   'work_date': dayAfter(3), 'work_dates': [dayAfter(3)], 'application_status': 'applied'},
  {'id': 2, 'job_id': 12, 'client_company_name': '모아기획 성수 쇼룸', 'job_title': '쇼룸 운영 보조', 'work_status': 'accepted',
   'work_date': dayAfter(6), 'work_dates': [dayAfter(5), dayAfter(6)], 'application_status': 'confirmed'},
  {'id': 3, 'job_id': 13, 'client_company_name': '제안 없는 가게', 'job_title': '홀 서빙', 'work_status': null, 'application_status': 'applied'},
  {'id': 4, 'job_id': 0, 'client_company_name': '운영자', 'job_title': '안내', 'work_status': 'proposed'},
];

Object? _reply(http.Request r, {int consent = 1}) {
  final p = r.url.path;
  if (p.endsWith('/chat/list')) return _rooms();
  if (p.endsWith('/settlement-summary')) return {'completedAmount': 371000, 'expectedAmount': 90000, 'completedCount': 4};
  if (p.endsWith('/activity-score')) return {'total_score': 72, 'grade': 'A'};
  if (p.endsWith('/worker/profile')) {
    return {'id': 77, 'name': '윤하늘', 'phone': '01000000000', 'introduction': '팝업 안내와 상품 진열을 해봤어요.',
      'available_days': '화,목,토', 'desired_work': '판매,안내', 'strengths': '꼼꼼함', 'resume_consent': consent, 'completed_count': 4};
  }
  if (p.endsWith('/experiences')) return [{'place': '가상 문구점', 'duration': '6개월', 'description': '판매와 안내'}];
  if (p.endsWith('/licenses')) return [];
  return null;
}

void main() {
  setUpAll(loadAppFonts);

  test('알림함 날짜 머리글', () {
    final now = DateTime.utc(2027, 1, 1, 1); // 한국 1월 1일 10시
    expect(inboxDay('2027-01-01 00:10', now: now), '오늘');
    expect(inboxDay('2026-12-31 23:50', now: now), '어제');
    expect(inboxDay('2026-12-25 09:00', now: now), '12월 25일');
    expect(inboxDay('', now: now), '');
  });

  for (final (w, h, s) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    testWidgets('마이: 답변 필요한 제안 수와 근무 기록 · $n', (t) async {
      var tab = '';
      await runScreen(
        t, () => WorkerMyPageScreen(onGoCalendar: () => tab = '근무', onGoApplied: () => tab = '지원'), _reply,
        () async {
          await shot(t, '마이_$n');
          final page = find.byType(Scrollable).first;
          await t.scrollUntilVisible(find.text('근무 제안과 계약서'), 120, scrollable: page);
          expect(find.text('답변 필요 1'), findsOneWidget); // 운영자 방·제안 없는 방은 안 센다
          for (final (label, want) in [('출퇴근 기록', '근무'), ('지원 내역', '지원')]) {
            await t.scrollUntilVisible(find.text(label), 80, scrollable: page);
            await t.drag(page, const Offset(0, 160)); // 고정 머리글 아래로
            await settle(t);
            if (label == '출퇴근 기록') await shot(t, '마이-근무-기록_$n');
            await t.tap(find.text(label));
            expect(tab, want);
          }
          expect(find.textContaining('정산 완료'), findsNothing);
        },
        width: w, height: h, scale: s, prefs: _me,
      );
    });

    testWidgets('근무 제안과 계약서: 답할 것 먼저, 여러 날은 추정하지 않음 · $n', (t) async {
      await runScreen(t, () => const WorkRequestsScreen(), _reply, () async {
        expect(find.text('답변 필요 1건'), findsOneWidget);
        expect(find.text('한빛 잠실 팝업'), findsOneWidget);
        expect(find.text('제안 답변 필요'), findsOneWidget);
        await shot(t, '제안과-계약서_$n');
        await t.scrollUntilVisible(find.text('날짜별 확인'), 80, scrollable: find.byType(Scrollable).first);
        expect(find.text('제안 없는 가게'), findsNothing);
        expect(find.text('운영자'), findsNothing);
      }, width: w, height: h, scale: s, prefs: _me);
    });

    testWidgets('사장님에게 보이는 모습 · $n', (t) async {
      await runScreen(t, () => const WorkerProfileScreen(workerId: 77, preview: true), _reply, () async {
        expect(find.byTooltip('더보기'), findsNothing); // 내 프로필에 신고·차단이 없다
        expect(find.text('돌아가기'), findsOneWidget);
        expect(find.textContaining('01000000000'), findsNothing);
        await shot(t, '프로필-미리보기_$n');
      }, width: w, height: h, scale: s, prefs: _me);
    });

    testWidgets('알림 설정: 바꾼 칸만 저장, 실패하면 되돌림 · $n', (t) async {
      final sent = <Map>[];
      var ok = true;
      await runScreen(t, () => const NotificationSettingsScreen(), (r) {
        if (r.url.path.endsWith('/update')) {
          sent.add(jsonDecode(r.body) as Map);
          return jsonReply({}, ok ? 200 : 500);
        }
        return {'match_alert': 1, 'push_consent': 0, 'sms_consent': 1, 'email_consent': 0};
      }, () async {
        await shot(t, '알림-설정_$n');
        bool on(String label) => t.widget<Switch>(find.descendant(
          of: find.ancestor(of: find.text(label), matching: find.byType(AppMenuRow)), matching: find.byType(Switch))).value;
        expect((on('지원·채팅·근무 알림'), on('앱 푸시')), (true, false));
        await t.ensureVisible(find.text('앱 푸시'));
        await t.tap(find.text('앱 푸시'));
        await settle(t);
        expect(sent.single.keys, containsAll(['pushConsent']));
        expect(sent.single.containsKey('smsConsent'), isFalse);
        expect(on('앱 푸시'), isTrue);
        ok = false;
        await t.tap(find.text('앱 푸시'));
        await settle(t);
        expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      }, width: w, height: h, scale: s, prefs: _me);
    });

    testWidgets('알림함: 날짜로 묶고 갈 곳 있는 알림만 화살표 · $n', (t) async {
      await runScreen(t, () => const NotificationInboxScreen(), (_) => {
        'items': [
          {'id': -1, 'title': '근무 제안이 왔어요', 'body': '한빛 잠실 팝업에서 날짜와 시급을 보냈어요.', 'chat_room_id': 1, 'sent_at_kst': '${dayAfter(0)} 09:10'},
          {'id': 2, 'title': '근처 새 공고', 'body': '집에서 2km 거리예요.', 'job_id': 11, 'sent_at_kst': '${dayAfter(0)} 08:00'},
          {'id': 3, 'title': '안내', 'body': '새 버전이 나왔어요.', 'sent_at_kst': '${dayAfter(-1)} 18:00'},
        ],
      }, () async {
        expect(find.text('오늘'), findsOneWidget);
        expect(find.text('09:10'), findsOneWidget);
        await shot(t, '알림함_$n');
        await t.scrollUntilVisible(find.text('어제'), 80, scrollable: find.byType(Scrollable).first);
        if (n == 390) expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));
      }, width: w, height: h, scale: s, prefs: _me);
    });

    testWidgets('바뀐 계약서: 서명 전후를 말하고 채팅으로 갈 수 있다 · $n', (t) async {
      var chat = 0;
      await runScreen(t, () => ContractChangeScreen(id: 5, onChat: () => chat++), (_) => {
        'id': 5, 'status': 'pending', 'html': '<p>가상</p>',
        'lines': [['알바생', '윤하늘'], ['지금', '월·수 10:00–18:00'], ['바뀜', '월·수 12:00–20:00']],
      }, () async {
        expect(find.textContaining(keepWords('서명하면 위 내용으로 바뀌어요')), findsOneWidget);
        expect(find.text('윤하늘'), findsNothing);
        await shot(t, '바뀐-계약서_$n');
        await t.tap(find.text('채팅으로 조율하기'));
        expect(chat, 1);
      }, width: w, height: h, scale: s, prefs: _me);
    });
  }

  testWidgets('이력서 비공개면 사장님 화면도 비공개로 보인다', (t) async {
    await runScreen(t, () => const WorkerProfileScreen(workerId: 77, preview: true), (r) => _reply(r, consent: 0), () async {
      expect(find.text('비공개'), findsOneWidget);
      expect(find.textContaining('팝업 안내와'), findsNothing);
      expect(find.textContaining(keepWords('이력서 공개를 꺼 두어')), findsOneWidget);
    }, prefs: _me);
  });

  testWidgets('불러오기 실패는 없음과 다르다', (t) async {
    await runScreen(t, () => const WorkRequestsScreen(), (_) => jsonReply({}, 500), () async {
      expect(find.text('제안을 불러오지 못했어요'), findsOneWidget);
      expect(find.textContaining('아직 받은'), findsNothing);
      await shot(t, '제안-불러오기-실패_390');
    }, prefs: _me);
    await runScreen(t, () => const NotificationSettingsScreen(), (_) => jsonReply({}, 500), () async {
      expect(find.text('알림 설정을 불러오지 못했어요'), findsOneWidget);
      expect(find.byType(Switch), findsNothing); // 기본값을 내 설정처럼 보여 주지 않는다
    }, prefs: _me);
  });
}
