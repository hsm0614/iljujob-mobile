// 1묶음: 사장님 홈과 지원자. 이름·공고·금액은 모두 가상 예시다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/client_home_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/owner_home_task.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

import 'support.dart';

Map<String, Object?> job(int id, String title, int day, {int? end, int seats = 3, int applicants = 1}) => {
  'id': id, 'title': title, 'status': 'active', 'pay': '15000', 'pay_type': '시급',
  'start_date': dayAfter(day), 'end_date': dayAfter(end ?? day), 'start_time': '23:58', 'end_time': '23:59',
  'headcount': seats, 'applicant_count': applicants, 'ai_reply_config': {'enabled': true},
  'created_at': DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String(),
};

Map<String, Object?> applicant(int app, int worker, String name, int minutes, {String? work, bool confirmed = false, String? message, String phone = '010-****-0000'}) => {
  'application_id': app, 'worker_id': worker, 'worker_name': name, 'worker_phone_masked': phone,
  'applied_at': DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toIso8601String(),
  'chat_room_id': 100 + app, 'work_status': work, 'is_confirmed': confirmed,
  if (message != null) ...{
    'last_message': message, 'last_sender_type': 'worker', 'unread_count': 1,
    'last_sent_at': DateTime.now().toUtc().subtract(Duration(minutes: minutes)).toIso8601String(),
  },
};

Map<String, Object?> group(int id, String title, int day, List<Object?> people, {int? end, String status = 'active'}) => {
  'job_id': id, 'job_title': title, 'job_status': status,
  'start_date': dayAfter(day), 'end_date': dayAfter(end ?? day), 'applicants': people,
};

final homeJobs = [
  job(1, '잠실 팝업 안내', 1, applicants: 3),
  job(2, '성수 행사 접수', 4, end: 5),
  job(3, '코엑스 전시 안내', 7, applicants: 2),
];
final people = [
  group(1, '잠실 팝업 안내', 1, [
    applicant(11, 1, '박이든', 18),
    applicant(12, 5, '최가온', 300, work: 'accepted', confirmed: true),
    applicant(13, 6, '이수빈', 320, work: 'accepted', confirmed: true),
  ]),
  group(2, '성수 행사 접수', 4, end: 5, [applicant(21, 2, '김나연', 32, message: '토요일은 가능해요. 일요일은 저녁에 답해도 될까요?')]),
  group(3, '코엑스 전시 안내', 7, [applicant(31, 3, '한서윤', 60, phone: ''), applicant(32, 1, '박이든', 120)]),
];

Object? ownerReply(http.Request r, {List<Object?>? jobs, List<Object?>? groups, Map<String, Object?>? attendance, int waiting = 0}) {
  final p = r.url.path;
  if(p.endsWith('/ad-requests/mine')) return {'requests':[]};
  if (p.endsWith('/my-jobs')) {
    final list = jobs ?? homeJobs;
    return {'jobs': list, 'pagination': {'totalCount': list.length, 'totalPages': 1}};
  }
  if (p.contains('/applicants/by-client/')) return {'jobs': groups ?? people};
  if (p.endsWith('/client/summary')) return {'unansweredApplicants': waiting};
  if (p.endsWith('/ari/attendance')) return attendance ?? {'enabled': false, 'todos': [], 'shifts': []};
  if (p.endsWith('/contact/11')) return {'worker_phone': '01000000000'};
  return null;
}

Map<String, Object?> shift(int id, String name, {bool on = true}) => {
  'assignment_id': id, 'staff_id': id, 'worker_name': name, 'work_ymd': dayAfter(0), 'start_time': '00:00',
  'in_at': on ? DateTime.now().toUtc().toIso8601String() : null, 'state': on ? 'working' : 'not_in',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);
  tearDown(() {
    openApplicantsFilter.value = null;
    openApplicantsForJob.value = null;
    AriService.attendanceTab.value = false;
  });

  Widget home({VoidCallback? work}) => ClientHomeScreen(api: AiApi(''), onOpenApplicants: () {}, onOpenWork: work ?? () {});

  for (final (width, height, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    testWidgets('공개한 지 하루 지난 무지원 장기 공고만 광고 안내와 숨기기가 된다 $width', (t) async {
      final jobs = [
        {
          ...job(1, '잠실 팝업 행사스태프', 15, end: 17, applicants: 3),
          'posting_dates': [dayAfter(15), dayAfter(17)],
          'attendance_rule': 'any',
          'start_time': '11:00',
          'end_time': '18:00',
        },
        {
          ...job(2, '행사 방문객 접수', 6, end: 87, applicants: 0),
          'created_at': DateTime.now().toUtc().subtract(const Duration(days: 2)).toIso8601String(),
          'posting_dates': [
            for (int i = 0; i < 12; i++)
              for (int j = 0; j < 5; j++) dayAfter(6 + i * 7 + j),
          ],
          'attendance_rule': 'any',
          'start_time': '11:00',
          'end_time': '18:00',
        },
        {...homeJobs.last, 'start_time': '10:00', 'end_time': '15:00'},
      ];
      final groups = [
        group(1, '잠실 팝업 행사스태프', 15, [applicant(11, 1, '박이든', 18, message: '언제 가면 될까요?')]),
        group(2, '행사 방문객 접수', 6, []),
        people.last,
      ];
      await runScreen(
        t,
        home,
        (r) => ownerReply(
          r,
          jobs: jobs,
          groups: groups,
          waiting: 1,
          attendance: {
            'enabled': true,
            'todos': [],
            'shifts': [shift(1, '김지훈'), shift(2, '정다온')],
          },
        ),
        () async {
          await shot(t, '11-${width.toInt()}');
          final ad = find.textContaining('홈 배너로 알리기');
          expect(ad, findsOneWidget);
          await t.ensureVisible(ad);
          await settle(t);
          await t.tap(ad);
          await settle(t);
          await shot(t, 'ad-${width.toInt()}');
          expect(find.textContaining('열려 있어요.').hitTestable(), findsOneWidget);
          expect(find.text('50,000원 · 한 번 결제').hitTestable(), findsOneWidget);
          expect(find.text('배너 만들기'), findsOneWidget);
          await t.tap(find.text('이 공고에서 다시 보지 않기'));
          await settle(t);
          expect(ad, findsNothing);
        },
        width: width,
        height: height,
        scale: scale,
      );
    });
  }

  testWidgets('여러 공고: 내일 빈자리가 맨 위, 답장 대기와 새 지원 4건은 그대로 남는다', (t) async {
    await runScreen(t, home, (r) => ownerReply(r, waiting: 1, attendance: {
      'enabled': true, 'todos': [], 'shifts': [shift(1, '김지훈'), shift(2, '정다온')],
    }), () async {
      expect(find.text(keepWords('한 명이 더 필요해요')), findsOneWidget);
      expect(find.text('잠실 팝업 안내 · 3명 중 2명 확정'), findsOneWidget);
      expect(find.text('지원자 1건 보기'), findsOneWidget);
      expect(find.text('1명이 답장을 기다려요'), findsOneWidget);
      expect(find.text('3건'), findsOneWidget);
      expect(find.text('코엑스 전시 안내'), findsOneWidget);
      expect(find.byTooltip('공고 공유'),findsNWidgets(3));
      expect(find.text('4건'), findsOneWidget);
      expect(find.text('2명'), findsOneWidget);
      expect(find.text('모두 출근 기록이 있어요'), findsOneWidget);
      await shot(t, '01-홈-여러공고');
    });
  });

  testWidgets('내 공고: 홈에서 한 번에 들어가 퍼뜨리기·관리를 쓰고, 지원자 버튼은 그 공고로 돌아온다', (t) async {
    var opened = 0;
    await runScreen(t, () => ClientHomeScreen(api: AiApi(''), onOpenApplicants: () => opened++), ownerReply, () async {
      await t.tap(find.text('내 공고'));
      await settle(t);
      expect(find.byTooltip('퍼뜨리기'), findsNWidgets(3));
      expect(find.byTooltip('공고 관리'), findsNWidgets(3));
      await shot(t, '13-내공고');
      await t.tap(find.text('지원자 2명 ›'));
      t.takeException(); // 시험에는 Firebase가 없다
      await settle(t);
      expect((opened, openApplicantsForJob.value), (1, 3));
      expect(openApplicantsFilter.value, ApplicantFilter.all); // 센 만큼 다 보이게
      expect(find.byTooltip('퍼뜨리기'), findsNothing);
      await t.tap(find.text('지원자 2명 ›').hitTestable());
      await settle(t);
      expect((opened,openApplicantsForJob.value),(2,3));
      expect(openApplicantsFilter.value, ApplicantFilter.all);
    });
  });

  testWidgets('지원자 N명으로 들어오면 전체, 공고만 고르면 새 지원 먼저', (t) async {
    for (final f in [ApplicantFilter.all, null]) {
      openApplicantsForJob.value = 3;
      openApplicantsFilter.value = f;
      await runScreen(t, () => const ApplicantManagementScreen(), ownerReply, () async {
        final dynamic view = t.widget(find.byWidgetPredicate((w) => '${w.runtimeType}' == '_ApplicationBoard'));
        expect(view.picked, f);
        if (f != null) await shot(t, '14-지원자-전체로-열림');
      });
      expect((openApplicantsForJob.value, openApplicantsFilter.value), (null, null));
    }
  });

  testWidgets('출근 기록이 없으면 가장 먼저, 결근이라고 쓰지 않는다', (t) async {
    await runScreen(t, home, (r) => ownerReply(r, waiting: 1, attendance: {
      'enabled': true,
      'todos': [{'kind': 'not_in', 'worker_name': '김지훈', 'work_ymd': dayAfter(0), 'start_time': '00:00', 'chat_room_id': 5}],
      'shifts': [shift(1, '김지훈', on: false), shift(2, '정다온')],
    }), () async {
      expect(find.text('김지훈님에게 물어보기'), findsOneWidget);
      expect(find.textContaining('결근'), findsNothing);
      expect(find.text('출근 미확인 1명'), findsOneWidget);
      await shot(t, '02-홈-출근미확인');
    });
  });

  testWidgets('새 계정: 첫 공고 하나만 권하고 근무 탭 이야기는 없다', (t) async {
    await runScreen(t, home, (r) => ownerReply(r, jobs: [], groups: []), () async {
      expect(find.text('첫 공고 올리기'), findsOneWidget);
      expect(find.text('오늘 근무'), findsNothing);
      await shot(t, '03-홈-새계정');
    });
  });

  testWidgets('지원 목록을 못 읽으면 0건이라고 하지 않고 다시 시도한다', (t) async {
    var fail = true;
    await runScreen(t, home, (r) => fail && r.url.path.contains('/by-client/') ? jsonReply({}, 500) : ownerReply(r), () async {
      expect(find.text('0건'), findsNothing);
      expect(find.text(keepWords('한 명이 더 필요해요')), findsNothing); // 확정 인원을 모르면 빈자리도 말하지 않는다
      expect(find.text('지금 급한 일은 없어요'), findsNothing);
      await shot(t, '04-홈-조회실패');
      fail = false;
      await t.tap(find.text('불러오지 못했어요. 눌러서 다시 시도해 주세요.'));
      await settle(t);
      expect(find.text('4건'), findsOneWidget);
    });
  });

  for (final (w, sc) in [(320.0, 1.3), (360.0, 1.0)]) {
    testWidgets('홈·지원자 $w폭 글씨 $sc배에서 넘치지 않는다', (t) async {
      await runScreen(t, home, (r) => ownerReply(r, waiting: 1), () => shot(t, '05-홈-${w.toInt()}-$sc'), width: w, height: 640, scale: sc);
      await runScreen(t, () => const ApplicantManagementScreen(), ownerReply, () => shot(t, '06-지원자-${w.toInt()}-$sc'), width: w, height: 640, scale: sc);
    });
  }

  testWidgets('한 사람이 두 공고에 지원하면 두 줄, 번호 없는 사람은 버튼이 없다', (t) async {
    await runScreen(t, () => const ApplicantManagementScreen(), ownerReply, () async {
      expect(find.text('새 지원 4건'), findsOneWidget);
      expect(find.textContaining('박이든', findRichText: true), findsNWidgets(2));
      expect(find.text('전화번호 보기'), findsNWidgets(3));
      expect(find.text('번호 미등록'), findsOneWidget);
      await shot(t, '07-지원자-새지원');
      await t.tap(find.text('답장을 기다리는 지원 1건'));
      await settle(t);
      expect(find.text('답장 필요 1건'), findsOneWidget);
      await shot(t, '08-지원자-답장필요');
    });
  });

  testWidgets('전화번호는 목적 확인 뒤에만 보이고, 걸기와 복사를 나눈다', (t) async {
    final asked = <String>[];
    await runScreen(t, () => const ApplicantManagementScreen(), (r) {
      asked.add(r.url.path);
      return ownerReply(r);
    }, () async {
      await t.tap(find.text('전화번호 보기').first);
      await settle(t);
      expect(asked.where((p) => p.contains('/contact/')), isEmpty);
      await shot(t, '09-전화번호-확인');
      await t.tap(find.text('확인하고 보기'));
      await settle(t);
      expect(asked.where((p) => p.contains('/contact/')), hasLength(1));
      expect(find.text('010-0000-0000 전화 걸기'), findsOneWidget);
      await shot(t, '10-전화번호-열림');
    });
  });

  testWidgets('마감된 공고뿐이어도 지원자를 찾을 수 있고, 일부만 확정된 사람은 답변 대기에도 있다', (t) async {
    await runScreen(t, () => const ApplicantManagementScreen(), (r) => ownerReply(r, jobs: [], groups: [
      group(9, '주말 행사 안내', 2, end: 3, status: 'closed', [applicant(91, 9, '박이든', 90, work: 'proposed', confirmed: true)]),
    ]), () async {
      expect(find.text('전체 1건'), findsOneWidget);
      expect(find.text('일부 확정 · 답변 대기'), findsOneWidget);
      await shot(t, '11-지원자-마감공고');
      await t.tap(find.text('전체 1건'));
      await settle(t);
      expect(find.text('제안 답변 대기 1건'), findsOneWidget);
      expect(find.text('근무 확정 1건'), findsOneWidget);
      await shot(t, '12-지원자-보기고르기');
    });
  });

  test('빈자리: 하루 공고만, 모르면 없음, 시작이 지나면 없음', () {
    final now = DateTime.utc(2027, 1, 8, 3); // 한국 1월 8일 12시
    Job j(int id, String start, String end, String time) =>
        Job.fromJson({'id': id, 'title': 't$id', 'status': 'active', 'pay': '1', 'headcount': 3, 'start_date': start, 'end_date': end, 'start_time': time, 'end_time': '18:00'});
    final one = j(1, '2027-01-09', '2027-01-09', '11:00');
    final many = j(2, '2027-01-08', '2027-01-10', '13:00');
    final past = j(3, '2027-01-08', '2027-01-08', '11:00');
    expect(nearestVacancy([one, many, past], null, now: now), isNull);
    final v = nearestVacancy([many, past, one], const [], now: now)!;
    expect((v.job.title, v.need, v.dayLabel), ('t1', 3, '내일 1/9(토)'));
    expect(seatLine(many, const []), '모집 3명'); // 여러 날은 확정 인원을 지어내지 않는다
  });
}
