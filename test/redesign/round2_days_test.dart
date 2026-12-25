// 개편 2차(#2265) 날짜별 채용: 서버가 준 날만 확정·답할 날로 나누고, 부족한 날에서 그날 제안까지. 모두 가상 예시.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/presentation/chat/chat_list_screen.dart';
import 'package:iljujob/presentation/chat/work_confirmation_card.dart' show ProposeWorkConfirmationSheet;
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/owner_home_task.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/work_requests_screen.dart';
import 'package:iljujob/utils/work_days.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

import 'support.dart';

String ago(int m) => DateTime.now().toUtc().subtract(Duration(minutes: m)).toIso8601String();
Map<String, Object?> day(int n, String status) => {'date': dayAfter(n), 'status': status};
Map<String, Object?> seats(int n, int? need, int done, int wait) =>
    {'date': dayAfter(n), 'needed': need, 'confirmed': done, 'pending': wait, 'remaining': need == null ? null : need - done};

Map<String, Object?> job(int id, String title, int from, int to, Object? days, {int? perDay}) => {
  'id': id, 'title': title, 'status': 'active', 'pay': '15000', 'pay_type': '시급', 'start_date': dayAfter(from), 'end_date': dayAfter(to),
  'start_time': '23:58', 'end_time': '23:59', 'headcount': 2, 'headcount_per_day': perDay, 'applicant_count': 3, 'hiring_days': days,
  'ai_reply_config': {'enabled': true}, 'created_at': ago(120),
};
Map<String, Object?> person(int app, String name, List<Object?>? days, {String? work, bool confirmed = false}) => {
  'application_id': app, 'worker_id': app, 'worker_name': name, 'worker_phone_masked': '010-****-0000', 'applied_at': ago(app * 9),
  'chat_room_id': 100 + app, 'work_status': work, 'is_confirmed': confirmed, 'work_days': days,
};

final _jobs = [
  job(1, '잠실 팝업 안내', 1, 2, [seats(1, 2, 2, 0), seats(2, 2, 1, 1)], perDay: 2),
  job(2, '성수 행사 접수', 9, 10, [seats(9, null, 1, 0), seats(10, null, 0, 2)]),
];
final _groups = [
  {
    'job_id': 1, 'job_title': '잠실 팝업 안내', 'job_status': 'active', 'start_date': dayAfter(1), 'end_date': dayAfter(2),
    'start_time': '10:00', 'end_time': '18:00', 'pay': 15000, 'pay_type': '시급',
    'applicants': [
      person(11, '최가온', [day(1, 'accepted'), day(2, 'accepted')], work: 'accepted', confirmed: true),
      person(12, '이수빈', [day(1, 'accepted'), day(2, 'proposed')], work: 'proposed', confirmed: true),
      person(13, '박이든', const []),
    ],
  },
];

Object? owner(http.Request r) {
  final p = r.url.path;
  if (p.endsWith('/my-jobs')) return {'jobs': _jobs, 'pagination': {'totalCount': 2, 'totalPages': 1}};
  if (p.contains('/applicants/by-client/')) return {'jobs': _groups};
  if (p.endsWith('/client/summary')) return {'unansweredApplicants': 0};
  if (p.endsWith('/ari/attendance')) return {'enabled': false, 'todos': [], 'shifts': []};
  return null;
}

Map<String, dynamic> room(int id, String person, String shop, List<Object?>? days, {String work = 'proposed'}) => {
  'id': id, 'job_id': id, 'job_title': '주말 행사 안내', 'user_name': person, 'client_company_name': shop, 'application_status': 'confirmed',
  'client_replied': 1, 'last_sender_type': 'client', 'last_message': '확인했어요', 'last_sent_at': ago(id * 7), 'unread_count_client': 0,
  'unread_count_worker': 0, 'work_status': work, 'work_date': dayAfter(8), 'work_dates': [dayAfter(7), dayAfter(8)],
  if (days != null) 'work_days': days,
};
final _rooms = [
  room(1, '이수빈', '잠실 팝업', [day(7, 'accepted'), day(8, 'proposed')]),
  room(2, '김지민', '서울숲 마켓', [day(7, 'accepted'), day(8, 'accepted')], work: 'accepted'),
  room(3, '박이든', '성수 쇼룸', null, work: 'accepted'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  tearDown(() {
    openApplicantsFilter.value = null;
    openApplicantsForJob.value = null;
    openApplicantsForDay.value = null;
  });

  final d1 = shortDay(dayAfter(1)), d2 = shortDay(dayAfter(2)), d7 = shortDay(dayAfter(7)), d8 = shortDay(dayAfter(8));

  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    testWidgets('사장님: 부족한 날 → 그날 제안할 지원자 → 그날만 담긴 제안 $n', (t) async {
      await runScreen(t, () => ClientHomeScreen(api: AiApi(''), onOpenApplicants: () {}), owner, () async {
        expect(find.textContaining('2명 중 1명 확정'), findsOneWidget); // 다 찬 첫날이 아니라 이튿날
        await shot(t, '홈-부족한-날_$n');
        await t.tap(find.text('지원자 1건 보기'));
        await settle(t);
        t.takeException();
        expect((openApplicantsForJob.value, openApplicantsForDay.value), (1, dayAfter(2)));
      }, width: w, height: h, scale: sc);
      await runScreen(t, () => ClientHomeScreen(api: AiApi(''), listOnly: true, onOpenApplicants: () {}), owner, () async {
        await shot(t, '내공고_$n');
        await t.ensureVisible(find.text('$d2 1명 부족 ›'));
        await settle(t);
        await t.tap(find.text('$d2 1명 부족 ›'));
        await settle(t);
        expect(find.text('2명 중 1명 확정 · 1명 답변 대기'), findsOneWidget);
        expect(find.text('다 찼어요'), findsOneWidget);
        await shot(t, '날짜별-인원_$n');
        await t.tap(find.text(d2));
        await settle(t);
        t.takeException();
        expect(openApplicantsForDay.value, dayAfter(2));
      }, width: w, height: h, scale: sc);
      await runScreen(t, () => const ApplicantManagementScreen(), owner, () async {
        expect(find.text(keepWords('$d2에 제안할 수 있는 지원 1건')), findsOneWidget);
        expect(find.textContaining('박이든', findRichText: true), findsWidgets);
        expect(find.textContaining('이수빈', findRichText: true), findsNothing); // 이미 물어본 사람은 다시 묻지 않는다
        await shot(t, '지원자-부족한-날_$n');
        await t.ensureVisible(find.text('이날 제안'));
        await settle(t);
        await t.tap(find.text('이날 제안'));
        await settle(t);
        final sheet = t.widget<ProposeWorkConfirmationSheet>(find.byType(ProposeWorkConfirmationSheet));
        expect((sheet.workerId, sheet.defaultDate, sheet.defaultEndDate), (13, dayAfter(2), dayAfter(2)));
        await shot(t, '그날-제안_$n');
      }, width: w, height: h, scale: sc);
      openApplicantsForJob.value = 1;
      openApplicantsFilter.value = ApplicantFilter.all;
      await runScreen(t, () => const ApplicantManagementScreen(), owner, () async {
        expect(find.text(keepWords('$d1 확정 · $d2 답변 대기')), findsOneWidget);
        await shot(t, '지원자-날짜별_$n');
      }, width: w, height: h, scale: sc);
    });

    for (final client in [true, false]) {
      testWidgets('${client ? '사장님' : '알바생'} 채팅 목록: 확정한 날과 답할 날 $n', (t) async {
        await runScreen(t, () => ChatListScreen(isClient: client), (r) => r.url.path.endsWith('/chat/list') ? _rooms : {}, () async {
          expect(find.text(keepWords('$d7 확정 · $d8 ${client ? '답변 대기' : '답할 날'}')), findsOneWidget);
          expect(find.text(client ? '일부 확정 · 답변 대기' : '남은 날 답변 필요'), findsOneWidget);
          await shot(t, '채팅목록-${client ? '사장님' : '알바생'}_$n');
        }, width: w, height: h, scale: sc, prefs: {'userId': 8, 'userType': client ? 'client' : 'worker'});
      });
    }

    testWidgets('알바생: 제안함과 지원 내역의 날짜별 상태 $n', (t) async {
      const me = {'userId': 8, 'userType': 'worker', 'accessToken': 'mock'};
      await runScreen(t, () => const WorkRequestsScreen(), (r) => r.url.path.endsWith('/chat/list') ? _rooms : null, () async {
        expect(find.text('답변 필요 1건'), findsOneWidget);
        await shot(t, '제안함_$n');
      }, width: w, height: h, scale: sc, prefs: me);
      Map<String, Object?> applied(int id, String title, Object? days) => {
        ...job(id, title, 7, 8, null), 'company': '모아기획', 'client_id': 2, 'applied_at': ago(900), 'client_replied': 1,
        'work_status': 'proposed', 'is_confirmed': 1, 'work_days': days,
      };
      await runScreen(t, () => MyAppliedJobsScreen(onGoHome: () {}), (r) {
        if (r.url.path.endsWith('/applications/my-jobs')) return [applied(1, '잠실 팝업 안내', [day(7, 'accepted'), day(8, 'proposed')])];
        if (r.url.path.endsWith('/bookmark/list')) return [];
        return null;
      }, () async {
        await settle(t);
        await t.scrollUntilVisible(find.text('남은 날 답하기'), 150, scrollable: find.byType(Scrollable).last);
        expect(find.text(keepWords('$d7 확정 · $d8 답할 날')), findsOneWidget);
        await shot(t, '지원-내역_$n');
      }, width: w, height: h, scale: sc, prefs: me);
    });
  }

  test('날짜 자료: 없으면 추측하지 않고, 하루 인원을 모르면 빈자리도 없다', () {
    final now = DateTime.utc(2027, 1, 14, 3);
    expect(parseWorkDays(null), isNull);
    expect(dayStatusLine(parseWorkDays([{'date': '2027-01-16', 'status': 'accepted'}, {'date': '2027-01-17', 'status': 'cancelled'}]), isWorker: true, now: now), '1/16(토) 확정');
    expect(chatListStage(_rooms[2], isWorker: true)?.label, '날짜별 확인');
    Job j(Object? days) => Job.fromJson({'id': 1, 'title': 't', 'status': 'active', 'pay': '1', 'headcount': 3, 'start_date': '2027-01-15', 'end_date': '2027-01-16', 'start_time': '10:00', 'end_time': '18:00', 'hiring_days': days});
    Map d(String date, int? need, int done) => {'date': date, 'needed': need, 'confirmed': done, 'pending': 5, 'remaining': need == null ? null : need - done};
    expect(nearestVacancy([j([d('2027-01-15', null, 0), d('2027-01-16', null, 0)])], const [], now: now), isNull);
    final v = nearestVacancy([j([d('2027-01-15', 3, 3), d('2027-01-16', 3, 1)])], const [], now: now)!;
    expect((v.day, v.need, v.confirmed, v.seats), ('2027-01-16', 2, 1, 3)); // 답변 대기 5명은 자리를 채우지 않는다
    expect(hiringSummary(parseHiringDays([d('2027-01-15', null, 1), d('2027-01-16', null, 0)])!), '날짜별 확정·답변 대기 보기');
  });
}
