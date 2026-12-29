// 공고 작성과 전환(#2272): 첫 화면의 시작 길, 지난 공고로 채우기, 올리기 전 비교와 아리 질문 바로가기, 올린 뒤 다음 할 일 하나.
// 성인만 지원은 이번 출시에서 빠졌다 — 앱이 그 조회를 하지도, 말을 보이지도 않는다. 모두 가상 예시.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/config/job_categories.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_parts.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords;

import 'support.dart';

const _owner = <String, Object>{'userId': 8, 'userType': 'client', 'accessToken': 'mock'};
var _user = 100; // 동의 값은 계정별로 기억된다 — 경우마다 다른 계정
Map<String, Object> _draft({int? user, Map<String, Object?> more = const {}, int q = 5, int from = 15, int days = 2, String start = '11:00', String end = '18:00'}) => {
  ..._owner,
  'userId': user ?? ++_user,
  'post_job_draft_v1': jsonEncode({
    'q': q, 'title': '팝업 방문객 안내', 'category': '행사스태프', 'majorCat': '이벤트·행사', 'location': '서울 송파구 올림픽로 300', 'locationCity': '서울 송파구',
    'lat': 37.51, 'lng': 127.1, 'isShortTerm': true, 'startDate': dayAfter(from), 'endDate': dayAfter(from + days - 1), 'startTime': start,
    'endTime': end, 'payType': '시급', 'pay': 15000, 'headcount': 2, 'rule': 'all',
    'description': '방문객에게 입장 순서와 화장실, 물품 보관함 위치를 안내해요. 흰 셔츠와 편한 검은 신발로 와 주세요. 쉬는 시간은 한 시간이에요.',
    ...more,
  }),
};
Map<String, dynamic> _past(int id, String title, {String? weekdays, String type = 'short'}) => {
  'id': id, 'client_id': 8, 'title': title, 'category': '행사스태프', 'location': '서울 송파구 올림픽로 300', 'location_city': '서울 송파구', 'lat': 37.51, 'lng': 127.1,
  'pay': '15000', 'pay_type': '시급', 'start_date': dayAfter(-9), 'end_date': dayAfter(-8), 'start_time': '11:00', 'end_time': '18:00', 'headcount': 2,
  'description': '방문객 안내', 'weekdays': weekdays, 'job_type': type, 'company': '모아기획', 'company_name': '모아기획', 'status': 'active',
  'created_at': DateTime.now().toUtc().toIso8601String(), 'adult_only': 1,
};

final _paths = <String>[];
String _sent = '';
var _sends = 0;
final _events = <Map>[];

/// 부르는 주소를 모두 적어 둔다 — 끝에 성인 확인 조회가 하나도 없었는지 본다
Reply _server({List<Map<String, dynamic>> past = const [], String? company = '모아기획', Map<String, dynamic>? posted, int freeUsed = 0, Object? consent, int passes = 0, bool few = false, bool dated = true}) => (http.Request r) {
  final p = r.url.path;
  _paths.add(p);
  if (p.endsWith('/tracking/event')) _events.add(jsonDecode(r.body) as Map);
  if (p.endsWith('/job/posting-dates')) return dated ? {'postingDates': true} : jsonReply({}, 404);
  if (p.endsWith('/job/post_job') || p.endsWith('/job/post_job/dated')) {
    _sent = r.body;
    _sends++;
    return posted ?? {'jobId': 5, 'status': 'reserved'};
  }
  if (p.endsWith('/user/ai-consent')) return consent == 'fail' ? jsonReply({}, 500) : {'consent': consent};
  if (p.endsWith('/pass/remain')) return {'instant': passes, 'instant7': 0, 'urgent': 0};
  if (p.endsWith('/api/job/my-jobs')) return {'jobs': past};
  if (p.endsWith('/billing/summary')) return {'ok': true, 'free': {'used': freeUsed, 'limit': 3}};
  if (p.contains('/client/profile')) return company == null ? jsonReply({}, 500) : {'company_name': company, 'manager_name': '담당', 'phone': ''};
  if (p.contains('nearby-workers')) return {'count': few ? 2 : 40, 'few': few};
  if (p.contains('available-workers') || p.contains('workers/count')) return {'count': 24};
  return {};
};

Widget _form({bool repost = false, Job? job}) => PostJobForm(key: UniqueKey(), isRepost: repost, existingJob: job);

void _push(bool on) => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
  const MethodChannel('plugins.flutter.io/firebase_messaging'),
  (c) async => c.method.contains('getNotificationSettings') || c.method.contains('requestPermission')
      ? {'authorizationStatus': on ? 1 : 0, 'alert': 1, 'announcement': 0, 'badge': 1, 'carPlay': 0, 'criticalAlert': 0, 'lockScreen': 1,
          'notificationCenter': 1, 'showPreviews': 1, 'timeSensitive': 0, 'sound': 1, 'providesAppNotificationSettings': 0}
      : null,
);

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await settle(t);
  await t.tap(f);
  await settle(t);
}

Future<void> _toPublish(WidgetTester t) async {
  await t.tap(find.text('이어서 작성'));
  await settle(t);
  await t.tap(find.text('공개 방법 선택하기'));
  await settle(t);
}

Future<void> _free(WidgetTester t) async {
  await t.tap(find.text('무료 공개 예약하기'));
  await settle(t);
  t.takeException(); // 시험에는 Firebase가 없다
}

Future<void> _type(WidgetTester t, String s) async {
  final f = find.widgetWithText(TextField, '직접 질문 (예: 보건증 있으세요?)');
  await t.ensureVisible(f);
  await settle(t);
  await t.enterText(f, s);
  await settle(t);
}

Finder _aiSwitch() => find.descendant(
  of: find.ancestor(of: find.text('아리가 먼저 물어봐 드려요'), matching: find.byType(Row)).first, matching: find.byType(Switch));

/// 멀티파트 본문의 ai_reply 칸
Map? _aiSent() {
  final m = RegExp(r'name="ai_reply"[^{]*(\{.*\})').firstMatch(_sent);
  return m == null ? null : jsonDecode(m.group(1)!) as Map;
}

String _name(Map e) => '${e['event_type'] ?? e['eventType']}';
List<String> _ev(String prefix) => [for (final e in _events) if (_name(e).startsWith(prefix)) _name(e).split('_').last];
Map _done() => _events.lastWhere((e) => _name(e) == 'job_post_complete')['properties'] as Map;

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    _paths.clear();
    _sent = '';
    _sends = 0;
    _events.clear();
    _push(true);
  });
  tearDown(() => expect(_paths.where((p) => p.contains('adult') || p.contains('eligibility')), isEmpty));

  testWidgets('근처 알바생이 적을 때: 바로 공개는 20km 안 고정이라고 안내한다(작은 화면)', (t) async {
    await runScreen(t, _form, _server(few: true), () async {
      await t.tap(find.text('이어서 작성'));
      await settle(t);
      // 근무지 단계를 지나야 근처 알바생 수를 읽는다
      for (final b in ['근무 일정 정하기', '급여와 설명 입력하기', '공고 확인하기']) {
        await t.tap(find.text(b));
        await settle(t);
      }
      await t.tap(find.text('공개 방법 선택하기'));
      await settle(t);
      expect(find.textContaining('20km 안 목록 맨 위 최대 3일'), findsOneWidget);
      expect(find.textContaining('30km 안 목록'), findsNothing);
      await shot(t, 'pin-근처적음-320');
    }, prefs: _draft(q: 2), width: 320, height: 640, scale: 1.3);
  });

  for (final passes in [0, 1]) {
    testWidgets('바로 공개를 고르면 결제·이용권 버튼과 고정 범위가 한 화면에 보인다(작은 화면, 이용권 $passes장)', (t) async {
      await runScreen(t, _form, _server(passes: passes), () async {
        await _toPublish(t);
        final scope = find.textContaining(keepWords('한 업체는 가까운 5개까지'));
        if (passes == 0) {
          expect(scope, findsNothing); // 무료를 고른 동안은 없다
          await t.tap(find.text('지금 바로 공개').first);
          await settle(t);
        }
        await shot(t, 'pin-공개방법-이용권$passes-320');
        expect(scope.hitTestable(), findsOneWidget);
        expect(find.textContaining(passes == 0 ? '결제하고 바로 공개' : '이용권 1장으로 바로 공개').hitTestable(), findsOneWidget);
      }, prefs: _draft(), width: 320, height: 640, scale: 1.3);
    });
  }

  for (final (w, sc) in [(320.0, 1.0), (360.0, 1.3), (412.0, 1.3)]) {
    testWidgets('바로 고르는 일과 모든 업무 이름은 잘리지 않는다 ${w.toInt()} x$sc', (t) async {
      await runScreen(t, _form, _server(), () async {
        void whole(String name) {
          final f = find.text(name);
          final p = t.renderObject<RenderParagraph>(find.descendant(of: f.last, matching: find.byType(RichText)));
          expect(p.didExceedMaxLines, isFalse, reason: name);
          expect(t.getRect(f.last).right, lessThanOrEqualTo(w), reason: name);
        }

        for (final (job, _, _) in kQuickJobs) {
          whole(job);
        }
        await _tap(t, find.textContaining(keepWords('하는 일 검색')));
        for (final c in jobCategories) {
          c.sub.forEach(whole);
        }
      }, width: w, height: 740, scale: sc, prefs: _owner);
    });
  }

  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('처음 쓰는 사장님: 다른 말로 찾아도 일을 고르고, 제목은 저절로·직접 쓴 뒤엔 물어본다 $n', (t) async {
      await runScreen(t, _form, _server(), () async {
        expect(find.text('1 / 4'), findsOneWidget);
        for (final (job, _, _) in kQuickJobs) {
          expect(t.getSize(find.ancestor(of: find.text(job), matching: find.byType(InkWell)).first).height, greaterThanOrEqualTo(48));
        }
        expect(find.text('지난 공고 불러오기'), findsNothing);
        await shot(t, '01-하는-일_$n');
        await _tap(t, find.textContaining(keepWords('하는 일 검색')));
        await t.enterText(find.widgetWithText(TextField, '업종이나 업무 검색'), '없는일이름');
        await settle(t);
        expect(find.text('일치하는 일이 없어요. 다른 단어로 찾아보세요.'), findsOneWidget);
        await t.enterText(find.byType(TextField).last, '캐셔');
        await settle(t);
        await shot(t, '02-하는-일-찾기_$n');
        await t.tap(find.text('계산원').last);
        await settle(t);
        expect(find.widgetWithText(TextField, '계산원'), findsOneWidget); // 자동 제목
        expect(find.text(keepWords('근무지를 선택해 주세요')), findsOneWidget);
        await shot(t, '03-업무와-장소-처음_$n');
        // 직접 쓴 제목은 업무가 바뀌어도 덮지 않고 물어본다
        await t.enterText(find.widgetWithText(TextField, '계산원'), '주말 마트 계산');
        await settle(t);
        await _tap(t, find.text('업무 추가'));
        await _tap(t, find.text('편의점').last);
        await t.tap(find.text('선택 완료'));
        await settle(t);
        expect(find.widgetWithText(TextField, '주말 마트 계산'), findsOneWidget);
        expect(find.text(keepWords('바뀐 업무와 제목을 확인해 주세요')), findsOneWidget);
        await t.ensureVisible(find.text('다시 만들기'));
        await settle(t);
        await shot(t, '04-제목-다시-묻기_$n');
        await _tap(t, find.text('다시 만들기'));
        expect(find.widgetWithText(TextField, '계산원 · 편의점'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('지난 공고가 있으면 최근 하나로 시작하고 날짜만 비어 있다 $n', (t) async {
      await runScreen(t, _form, _server(past: [_past(1, '팝업 방문객 안내'), _past(2, '전시 입장 안내')]), () async {
        expect(find.text(keepWords('팝업 방문객 안내')), findsOneWidget);
        expect(find.text(keepWords('전시 입장 안내')), findsNothing); // 하나만
        await _tap(t, find.text(keepWords('지난 공고 불러오기')));
        expect(find.textContaining(keepWords('날짜를 새로 골라 주세요')), findsOneWidget);
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsOneWidget);
        await shot(t, '05-지난-공고-날짜부터_$n');
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        expect(find.widgetWithText(TextField, '팝업 방문객 안내'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('올리기 전: 시간·비용을 비교하고, 동의한 사장님은 아리 질문이 켜져 있으며 끈 선택이 남는다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.textContaining(RegExp('${keepWords('근무 시작까지')} 1.?[345].?일')), findsNWidgets(2)); // 무료·바로
        final row = find.text('아리가 먼저 묻기');
        await t.ensureVisible(row); // 공개 방법 바로 아래
        await settle(t);
        expect(row.hitTestable(), findsOneWidget);
        expect(find.text('켜짐'), findsOneWidget);
        expect(find.textContaining(keepWords('지원한 사람에게 근무 날짜')), n == 390 ? findsOneWidget : findsNothing);
        if (n == 320) {
          expect(t.getBottomLeft(find.text('지금 바로 공개')).dy, lessThan(t.getTopLeft(row).dy - 12));
        }
        await shot(t, '06-공개-방법-비교_$n');
        await t.tap(row);
        await settle(t);
        await t.pump(const Duration(seconds: 1));
        expect(find.text('지원자 응대').hitTestable(), findsOneWidget);
        await shot(t, '07-아리-질문-바로가기_$n');
        // 늘 켜진 '근무 날짜'는 누를 수 없어도 흐리지 않고, 나머지는 눌러 고른다
        RawChip chip(String s) => t.widget(find.ancestor(of: find.text(s), matching: find.byType(RawChip)).first);
        expect((chip('근무 날짜 가능').isEnabled, chip('근무 날짜 가능').selected, chip('근무 날짜 가능').onSelected), (true, true, null));
        await _tap(t, find.text('비슷한 경험'));
        expect(chip('비슷한 경험').selected, isTrue);
        await t.pump(const Duration(seconds: 1));
        await shot(t, '07-1-아리-질문-고름_$n');
        await _tap(t, find.text('비슷한 경험'));
        expect(chip('비슷한 경험').selected, isFalse);
        await _tap(t, _aiSwitch());
        expect(find.text('꺼짐'), findsOneWidget);
        await shot(t, '07-2-아리-질문-끔_$n');
        // 닫았다 다시 열어도 꺼짐 그대로
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text('꺼짐'), findsOneWidget);
        await _free(t);
        expect(_aiSent(), {'enabled': false});
        expect(_ev('job_post_ai_question'), ['view', 'open', 'set', 'view']); // 시트마다 노출 1번
        expect(_done()['ai_question'], false);
        expect(_sent, contains('headcount_per_day'));
        expect(_sent, isNot(contains('adult_permit')));
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('아리 질문: 동의 전·거절·조회 실패는 꺼진 채, 올릴 때 동의창 없이 올라간다 $n', (t) async {
      for (final Object? c in [null, false, 'fail']) {
        _sent = '';
        _sends = 0;
        await runScreen(t, _form, _server(consent: c), () async {
          await _toPublish(t);
          expect(find.text('꺼짐'), findsOneWidget, reason: '$c');
          await _free(t);
          expect(find.text('외부 AI를 써도 될까요?'), findsNothing);
          expect(_sends, 1);
          expect(_aiSent(), {'enabled': false});
        }, width: w, height: h, scale: sc, prefs: _draft(user: ++_user));
      }
    });

    testWidgets('아리 질문: 켜 둔 채 올리면 질문이 실리고 글은 기록하지 않는다. 임시 저장에서 끈 선택도 남는다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        await _tap(t, find.text('아리가 먼저 묻기'));
        await _type(t, '보건증 있으세요?');
        await _free(t);
        expect(_aiSent()?['enabled'], true);
        expect(_aiSent()?['custom'], '보건증 있으세요?');
        expect(_sent, isNot(contains('phone_interview'))); // 전화 면접은 저절로 켜지지 않는다
        expect(_done()['ai_question'], true);
        expect(jsonEncode(_events), isNot(contains('보건증')));
      }, width: w, height: h, scale: sc, prefs: _draft());
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text('꺼짐'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'aiReply': {'enabled': false, 'checks': ['date'], 'custom': '', 'adultOnly': false}}));
    });

    testWidgets('아리 질문: 동의 조회가 잠깐 실패해도 켜 둔 선택은 남는다 $n', (t) async {
      Object? c = 'fail';
      await runScreen(t, _form, (r) => _server(consent: c)(r), () async {
        await _toPublish(t);
        expect(find.text('꺼짐'), findsOneWidget);
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        c = true;
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text('켜짐'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'aiReply': {'enabled': true, 'checks': ['experience'], 'custom': '', 'adultOnly': false}}));
    });

    testWidgets('무료 기간 뒤: 무료 예약이면 켜짐도 전송도 없고, 바로 공개로 바꾸면 그때 노출 1번 $n', (t) async {
      aiFreeForTest = false;
      addTearDown(() => aiFreeForTest = null);
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text('꺼짐'), findsOneWidget);
        expect(_ev('job_post_ai_question'), isEmpty);
        await shot(t, '15-무료-기간-뒤-무료_$n');
        await _tap(t, find.text('지금 바로 공개').first);
        expect(find.text('켜짐'), findsOneWidget);
        expect(_ev('job_post_ai_question'), ['view']);
        await _tap(t, find.text('12시간 뒤 공개').first);
        expect(find.text('꺼짐'), findsOneWidget);
        await _tap(t, find.text('지금 바로 공개').first);
        expect(_ev('job_post_ai_question'), ['view']);
        await _tap(t, find.text('12시간 뒤 공개').first);
        await _free(t);
        expect(_aiSent(), {'enabled': false});
        expect(_done()['ai_question'], false);
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('외부 신청 공고에는 아리 질문이 없다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true, passes: 2), () async {
        await _toPublish(t);
        expect(find.text('아리가 먼저 묻기'), findsNothing);
        expect(find.text('지원자 응대'), findsNothing);
        await t.tap(find.text('이용권 1장으로 바로 공개'));
        await settle(t);
        t.takeException();
        expect(_sends, 1);
        expect(_aiSent(), {'enabled': false});
        expect(_ev('job_post_ai_question'), isEmpty);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'externalApplyEnabled': true, 'externalApplyUrl': 'https://example.com/apply'}));
    });

    testWidgets('급여 협의는 공개 방법 전에 한 번만 묻고, 고치기는 급여로 $n', (t) async {
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text('급여를 숫자로 적어 볼까요?'), findsOneWidget);
        expect(find.text('언제 공개할까요?'), findsNothing);
        await shot(t, '16-급여-협의-먼저_$n');
        await t.tap(find.text('고치기'));
        await settle(t);
        expect(find.text('3 / 4'), findsOneWidget);
        await t.tap(find.text('수정한 내용 확인하기'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await t.tap(find.text('협의로 두기'));
        await settle(t);
        expect(find.text('언제 공개할까요?'), findsOneWidget);
        await t.tap(find.byTooltip('이전 단계')); // 닫고 다시 열어도 또 묻지 않는다
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text('언제 공개할까요?'), findsOneWidget);
        await _free(t);
        expect(_sends, 1);
        expect(_sent, contains('pay_number_confirmed'));
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'payType': '협의', 'pay': 0}));
    });

    testWidgets('올린 뒤 다음 할 일은 하나 $n', (t) async {
      final next = ['지원 알림 켜기', '기다리지 않고 지금 공개 · 8,900원', '단골·동네에 공고 퍼뜨리기'];
      for (final (name, push, posted, want) in [
        ('08-올린-뒤-예약', true, {'jobId': 5, 'status': 'reserved'}, next[1]),
        ('09-올린-뒤-공개됨', true, {'jobId': 5, 'status': 'active', 'is_paid': true}, next[2]),
        ('10-올린-뒤-알림-꺼짐', false, {'jobId': 5, 'status': 'reserved'}, next[0]),
      ]) {
        _push(push);
        await runScreen(t, _form, _server(posted: posted), () async {
          await t.tap(find.text('이어서 작성'));
          await settle(t);
          await t.tap(find.text('공개 방법 선택하기'));
          await settle(t);
          await t.tap(find.text('무료 공개 예약하기'));
          await settle(t);
          t.takeException();
          for (final x in next) {
            expect(find.text(x), x == want ? findsOneWidget : findsNothing, reason: '$name $x');
          }
          expect(find.text(want).hitTestable(), findsOneWidget);
          expect(find.text('공고를 등록하고 있어요'), findsNothing);
          await shot(t, '${name}_$n');
        }, width: w, height: h, scale: sc, prefs: _draft());
      }
    });

    testWidgets('시간이 부족하면 무료 예약 대신 일정 바꾸기와 바로 공개 $n', (t) async {
      // 지금부터 5시간 뒤 시작하는 하루 근무
      final at = DateTime.now().toUtc().add(const Duration(hours: 14));
      String hm(DateTime d) => '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';
      final day = DateTime.utc(at.year, at.month, at.day).difference(DateTime.parse('${dayAfter(0)}T00:00:00Z')).inDays;
      await runScreen(t, _form, _server(), () async {
        await t.tap(find.text('이어서 작성'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text('무료 공개 예약하기'), findsNothing);
        expect(find.text('근무 일정 바꾸기'), findsOneWidget);
        expect(find.textContaining(keepWords('근무 시작까지')), findsOneWidget);
        expect(find.text('공개 방법을 선택해 주세요'), findsOneWidget); // 유료를 먼저 골라 두지 않는다
        await shot(t, '11-시간-부족_$n');
        await _tap(t, find.text('근무 일정 바꾸기'));
        expect(find.text('언제 공개할까요?'), findsNothing);
      }, width: w, height: h, scale: sc, prefs: _draft(from: day, days: 1, start: hm(at), end: hm(at.add(const Duration(hours: 6)))));
    });

    testWidgets('업체명은 공개 방법을 고르기 전에 묻는다 $n', (t) async {
      await runScreen(t, _form, _server(company: ''), () async {
        await t.tap(find.text('이어서 작성'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text('가게 이름을 알려 주세요'), findsOneWidget);
        expect(find.text('언제 공개할까요?'), findsNothing);
        await shot(t, '12-업체명-먼저_$n');
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('다시 올리기는 날짜 단계에서, 장기 공고는 요일까지 채워진다 $n', (t) async {
      await runScreen(t, () => _form(repost: true, job: Job.fromJson(_past(1, '팝업 방문객 안내'))), _server(), () async {
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsOneWidget);
        expect(find.text('2 / 4'), findsOneWidget);
        await shot(t, '13-다시-올리기_$n');
      }, width: w, height: h, scale: sc, prefs: _owner);
      await runScreen(t, _form, _server(past: [_past(1, '매장 평일 안내', weekdays: '월,수,금', type: 'long')]), () async {
        await _tap(t, find.text(keepWords('지난 공고 불러오기')));
        expect(find.textContaining(keepWords('일정을 확인해 주세요')), findsOneWidget);
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsNothing);
        await _tap(t, find.text('급여와 설명 입력하기')); // 요일이 있어 바로 넘어간다
        expect(find.text('3 / 4'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('지난 공고 사진은 따라오지 않는다고 미리 말하고, 주소를 부르지 않는다 $n', (t) async {
      final job = Job.fromJson({..._past(1, '팝업 방문객 안내'), 'image_urls': ['https://example.com/a.jpg']});
      final hosts = <String>{};
      await runScreen(t, () => _form(repost: true, job: job), (r) {
        hosts.add(r.url.host);
        return _server()(r);
      }, () async {
        expect(find.textContaining(keepWords('사진 1장은 다음 화면에서 다시')), findsOneWidget);
        await shot(t, '14-지난-사진-안내_$n');
      }, width: w, height: h, scale: sc, prefs: _owner);
      expect(hosts, isNot(contains('example.com')));
    });

    testWidgets('알바생 목록·상세는 성인 확인을 묻지 않는다 $n', (t) async {
      const worker = <String, Object>{'userId': 8, 'userType': 'worker', 'accessToken': 'mock', 'job_list_scope': 'nationwide'};
      await runScreen(t, () => const HomeMainScreen(), (r) {
        _paths.add(r.url.path);
        return r.url.path.endsWith('/job/jobs') ? [_past(1, '팝업 방문객 안내')] : null;
      }, () async {
        expect(find.textContaining('성인만'), findsNothing);
      }, width: w, height: h, scale: sc, prefs: worker);
      await runScreen(t, () => JobDetailScreen(job: Job.fromJson({..._past(1, '팝업 방문객 안내'), 'start_date': dayAfter(3), 'end_date': dayAfter(4)})), (r) {
        _paths.add(r.url.path);
        return r.url.path.endsWith('check-applied') ? {'applied': false} : null;
      }, () async {
        expect(find.textContaining('성인만'), findsNothing);
        expect(find.text('지원하기'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: worker);
    });
  }
}
