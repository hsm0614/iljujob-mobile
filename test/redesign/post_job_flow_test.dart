// 공고 작성과 전환(#2272): 첫 화면의 시작 길, 지난 공고로 채우기, 올리기 전 비교와 아리 질문 바로가기, 올린 뒤 다음 할 일 하나.
// 성인만 지원은 이번 출시에서 빠졌다 — 앱이 그 조회를 하지도, 말을 보이지도 않는다. 모두 가상 예시.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_parts.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/widget/app_ui.dart' show AppPrimaryButton, keepWords;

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
Reply _server({List<Map<String, dynamic>> past = const [], String? company = '모아기획', Map<String, dynamic>? posted, int freeUsed = 0, Object? consent, int passes = 0, bool few = false, bool dated = true, Map<String, dynamic>? phone}) => (http.Request r) {
  final p = r.url.path;
  _paths.add(p);
  if (p.endsWith('/tracking/event')) _events.add(jsonDecode(r.body) as Map);
  if (p.endsWith('/job/posting-dates')) return dated ? {'postingDates': true} : jsonReply({}, 404);
  if (p.endsWith('/job/post_job') || p.endsWith('/job/post_job/dated')) {
    _sent = r.body;
    _sends++;
    return posted ?? {'jobId': 5, 'status': 'reserved'};
  }
  if (p.endsWith('/phone-interviews/me')) return phone ?? {'available': false};
  if (p.endsWith('/user/ai-consent')) return consent == 'fail' ? jsonReply({}, 500) : {'consent': consent};
  if (p.endsWith('/pass/remain')) return {'instant': passes, 'instant7': 0, 'urgent': 0};
  if (p.endsWith('/api/job/my-jobs')) return {'jobs': past};
  if (p.endsWith('/billing/summary')) {
    return {
      'ok': true, 'free': {'used': freeUsed, 'limit': 3},
      'passes': {'instant': passes},
      'forSale': {'passes': [{'id': 'instant_1', 'amount': 8900}]},
    };
  }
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

/// 공개 방법 화면(또는 설정)의 아리 스위치 — [title]이 붙은 줄
Finder _switchOf(String title) => find.descendant(of: find.ancestor(of: find.text(keepWords(title)).last, matching: find.byType(PostToggle)), matching: find.byType(Switch));
const _callOnText = '아리 전화면접 켜짐 · 이용량 사용', _chatOnText = '아리 채팅 질문 켜짐', _offText = '아리 질문 꺼짐';
Map<String, dynamic> _phone(int free, int paid) => {
  'available': true,
  'quota': {'free': {'left': free, 'limit': 3, 'kind': 'trial'}, 'paid': {'left': paid, 'limit': 5, 'kind': 'job'}},
};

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

  // 조회 실패 뒤에는 새 금액을 확인하는 탭과 결제 탭이 분리되어야 한다.
  for (final hub in [false, true]) {
    final where = hub ? 'hub' : 'post';
    for (final mode in ['error', 'missing', 'timeout', 'subscriptions', 'exhausted', 'pending']) {
      if (hub && mode == 'exhausted') continue;
      testWidgets('결제 가격 재확인 $where $mode', (t) async {
        final small = mode != 'error';
        final n = small ? 320 : 390;
        final exhausted = mode == 'exhausted';
        final reply = _server();
        var checks = 0;
        final next = Completer<http.Response>();
        final writes = <String>[];
        final pending = PlanCheckout.pending.value;
        addTearDown(() => PlanCheckout.pending.value = pending);
        await runScreen(t, () => hub
            ? const PlanHubScreen(passOnly: true, popOnSuccess: true, source: 'post_done')
            : _form(), (request) {
          final path = request.url.path;
          if (request.method == 'POST' && !path.endsWith('/tracking/event')) writes.add(path);
          if (path.endsWith('/job/free-post-usage')) return {'used': 0, 'limit': 3, 'remaining': 3};
          if (path.endsWith('/subscription/status')) return {'active': false};
          if (!path.endsWith('/billing/summary')) return reply(request);
          checks++;
          if (checks > 1) return next.future;
          if (mode == 'error') return jsonReply({}, 500);
          if (mode == 'timeout') throw TimeoutException('가상 시간 초과');
          return {
            'ok': true,
            'free': {'used': exhausted ? 3 : 0, 'limit': 3},
            'passes': {'instant': 0}, 'subscription': null,
            if (mode == 'subscriptions' || exhausted) 'forSale': {
              'subscriptions': [{'id': 'sub-v4-many', 'plan': 'many', 'amount': 9900}],
            },
          };
        }, () async {
          if (mode == 'pending') {
            PlanCheckout.pending.value = {'instant_1': DateTime.now().toUtc()};
            await settle(t);
          }
          if (!hub) {
            await _toPublish(t);
            if (!exhausted) expect(find.text('무료 공개 예약하기').hitTestable(), findsOneWidget);
            await _tap(t, find.text('지금 바로 공개').first);
          }
          expect(checks, 1);
          expect(find.textContaining('8,900원'), findsNothing);
          expect(find.textContaining('결제하기'), findsNothing);
          expect(find.textContaining('결제 후 바로 공개').hitTestable(), findsNothing);
          if (mode == 'pending') {
            expect(find.text(pendingPurchaseLabel), findsOneWidget);
            expect(find.text('가격 다시 확인하기'), findsNothing);
            if (hub) {
              expect(find.textContaining(keepWords('오른쪽 위 새로고침')), findsOneWidget);
            } else {
              expect(find.text(keepWords(notPaidYetMessage)), findsOneWidget);
            }
            await shot(t, '$where-pending-$n');
            return;
          }
          final retry = find.text('가격 다시 확인하기').hitTestable();
          expect(retry, findsOneWidget);
          await shot(t, '$where-$mode-$n');
          final at = t.getCenter(retry);
          await t.tapAt(at);
          await t.tapAt(at);
          await settle(t);
          expect(checks, 2);
          expect(find.textContaining('8,900원'), findsNothing);
          expect(find.text('가격 다시 확인하기').hitTestable(), findsNothing);
          expect(t.widgetList<AppPrimaryButton>(find.byType(AppPrimaryButton))
              .any((b) => !b.loading && b.onPressed != null && b.label.contains('결제')), isFalse);
          final amount = mode == 'timeout' ? 8900 : 4400;
          next.complete(jsonReply({
            'ok': true,
            'free': {'used': exhausted ? 3 : 0, 'limit': 3},
            'passes': {'instant': 0}, 'subscription': null,
            'forSale': {'passes': [
              {'id': 'instant_1', 'amount': amount, if (amount == 4400) 'offerLabel': '추천인 첫 결제 반값 · 정가 8,900원'}
            ]},
          }));
          await settle(t);
          final price = amount == 4400 ? '4,400원' : '8,900원';
          expect(find.text(hub ? '$price 결제하기' : '$price 결제 후 바로 공개').hitTestable(), findsOneWidget);
          expect(find.text('가격 다시 확인하기'), findsNothing);
          if (amount == 4400) {
            expect(find.text('8,900원'), findsNothing);
            expect(find.textContaining('8,900원 결제'), findsNothing);
          }
          expect(writes.where((p) => p.contains('verify') || p.contains('post_job') || p.contains('payment')), isEmpty);
          expect(_sends, 0);
          await shot(t, '$where-recovered-$mode-$n');
        }, width: n.toDouble(), height: small ? 568 : 844, scale: small ? 1.3 : 1, prefs: _draft());
      });
    }
  }

  testWidgets('결제 가격 이용권 화면에서 모두 조회 실패한 뒤 가격만 복구돼도 결제 대기 유지', (t) async {
    final pending = PlanCheckout.pending.value;
    addTearDown(() => PlanCheckout.pending.value = pending);
    var recovered = false;
    final reply = _server();
    await runScreen(t, () => const PlanHubScreen(), (request) {
      if (!recovered) return jsonReply({}, 500);
      return reply(request);
    }, () async {
      expect(find.text('가격 다시 확인하기').hitTestable(), findsOneWidget);
      expect(find.text('구독하지 않았어요'), findsNothing);
      expect(find.text('0장'), findsNothing);
      expect(find.textContaining('8,900원'), findsNothing);
      await shot(t, 'plans-error-390');
      PlanCheckout.pending.value = {'instant_1': DateTime.now().toUtc()};
      recovered = true;
      await settle(t);
      await _tap(t, find.byTooltip('새로고침'));
      expect(find.text(pendingPurchaseLabel), findsOneWidget);
      expect(find.textContaining('결제하기'), findsNothing);
      expect(find.text('가격 다시 확인하기'), findsNothing);
      expect(_sends, 0);
      await shot(t, 'plans-pending-390');
    }, prefs: _draft(), width: 390, height: 844);
  });

  for (final mode in ['free', 'pass', 'sub', 'unlimited', 'balance']) {
    testWidgets('결제 가격 미확인 시 기존 혜택 $mode', (t) async {
      final reply = _server(passes: mode == 'pass' ? 1 : mode == 'unlimited' ? -1 : 0);
      await runScreen(t, _form, (request) {
        final path = request.url.path;
        if (path.endsWith('/job/free-post-usage')) return {'used': 0, 'limit': 3, 'remaining': 3};
        if (path.endsWith('/pass/remain') && mode == 'balance') return jsonReply({}, 500);
        if (path.endsWith('/billing/summary')) {
          if (mode != 'sub') return jsonReply({}, 500);
          return {'ok': true, 'subscription': {'unlimitedInstant': true}, 'passes': {'instant': 0}};
        }
        return reply(request);
      }, () async {
        await _toPublish(t);
        expect(find.textContaining('8,900원'), findsNothing);
        if (mode == 'free') {
          await _tap(t, find.text('지금 바로 공개').first);
          await _tap(t, find.text('무료 예약으로 돌아가기'));
          await shot(t, 'free-320');
          await _free(t);
          expect(_sends, 1);
          expect(find.text('무료 공개를 예약했어요'), findsOneWidget);
          return;
        }
        await _tap(t, find.text('지금 바로 공개').first);
        final label = switch (mode) {
          'pass' => '이용권 1장으로 바로 공개',
          'sub' || 'unlimited' => '구독 혜택으로 바로 공개',
          _ => '다시 확인하기',
        };
        expect(find.text(label).hitTestable(), findsOneWidget);
        expect(find.text('가격 다시 확인하기'), findsNothing);
        await shot(t, 'benefit-$mode-320');
      }, prefs: _draft(), width: 320, height: 568, scale: 1.3);
    });
  }

  for (final invalid in [false, true]) {
    testWidgets('결제 가격 잔액 조회 복구 뒤에도 바로 공개 유지 invalid=$invalid', (t) async {
      var checks = 0;
      final reply = _server();
      await runScreen(t, _form, (r) {
        if (r.url.path.endsWith('/pass/remain') && ++checks == 1) {
          return invalid ? {'ok': true} : jsonReply({}, 500);
        }
        return reply(r);
      }, () async {
        await _toPublish(t);
        await _tap(t, find.text('지금 바로 공개').first);
        await _tap(t, find.text('다시 확인하기').hitTestable());
        expect(checks, 2);
        expect(find.text('8,900원 결제 후 바로 공개').hitTestable(), findsOneWidget);
        expect(find.text('무료 공개 예약하기'), findsNothing);
        expect(_sends, 0);
        await shot(t, 'post-balance-recovered-390');
      }, prefs: _draft(), width: 390, height: 844);
    });
  }

  testWidgets('결제 가격 보유권 예약 시각이 버튼을 누르기 전에 지나면 제출하지 않는다', (t) async {
    addTearDown(() => publishNowForTest = null);
    await runScreen(t, _form, _server(passes: 1), () async {
      await _toPublish(t);
      await _tap(t, find.text('지금 바로 공개').first);
      await _tap(t, find.text('날짜·시간 예약'));
      await _tap(t, find.text('날짜').last);
      await _tap(t, find.text('선택 완료').last);
      await _tap(t, find.text('시간').last);
      await _tap(t, find.textContaining('로 정하기').last);
      final button = find.textContaining('09:00에 올리기').hitTestable();
      expect(button, findsOneWidget);
      publishNowForTest = DateTime.now().add(const Duration(days: 2));
      await t.tap(button);
      await settle(t);
      expect(_sends, 0);
      expect(find.text(keepWords('지금보다 뒤의 날짜와 시간을 골라 주세요')), findsOneWidget);
      await shot(t, 'post-expired-390');
    }, prefs: _draft(), width: 390, height: 844);
  });

  testWidgets('근처 알바생이 적을 때: 바로 공개는 20km 안 고정이라고 안내한다(작은 화면)', (t) async {
    await runScreen(t, _form, _server(few: true), () async {
      await t.tap(find.text('이어서 작성'));
      await settle(t);
      // 근무지 단계를 지나야 근처 알바생 수를 읽는다
      for (final b in ['근무일 정하기', '급여 정하기', '상세 내용 입력하기']) {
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
        expect(find.textContaining(passes == 0 ? '결제 후 바로 공개' : '이용권 1장으로 바로 공개').hitTestable(), findsOneWidget);
      }, prefs: _draft(), width: 320, height: 640, scale: 1.3);
    });
  }

  for (final (w, sc) in [(320.0, 1.0), (360.0, 1.3), (390.0, 1.0), (412.0, 1.3)]) {
    testWidgets('업종 이름은 잘리지 않고 칸은 충분히 크다 ${w.toInt()} x$sc', (t) async {
      await runScreen(t, _form, _server(), () async {
        for (final (_, label, _) in kPostMajors) {
          final f = find.text(label);
          expect(f, findsOneWidget);
          expect(t.renderObject<RenderParagraph>(find.descendant(of: f, matching: find.byType(RichText))).didExceedMaxLines, isFalse, reason: label);
          expect(t.getRect(f).right, lessThanOrEqualTo(w - 20), reason: label);
          expect(t.getSize(find.ancestor(of: f, matching: find.byType(InkWell)).first).height, greaterThanOrEqualTo(48));
        }
        // 기타는 오른쪽 끝까지
        expect(t.getRect(find.ancestor(of: find.text('기타'), matching: find.byType(InkWell)).first).right, closeTo(w - 20, 2));
      }, width: w, height: 740, scale: sc, prefs: _owner);
    });
  }

  testWidgets('결제 후 바로 공개만 실패하면 가격 대신 남은 이용권을 표시한다', (t) async {
    final reply = _server();
    final job = {
      ..._past(5, '팝업 방문객 안내'),
      'status': 'reserved',
      'publish_at': DateTime.now().toUtc().add(const Duration(hours: 12)).toIso8601String(),
      'expires_at': DateTime.now().toUtc().add(const Duration(days: 3)).toIso8601String(),
      'start_date': dayAfter(15), 'end_date': dayAfter(16),
    };
    var purchases = 0;
    var attempts = 0;
    final deps = InstantPassDeps(
      fetchJob: (_) async => Job.fromJson(job),
      fetchRank: (_) async => null,
      confirm: (_, __, ___) async => 'instant',
      apply: (_, __, ___, ____) async => ++attempts == 1 ? 402 : 0,
      openPurchase: (_, __) async {
        purchases++;
        return true;
      },
      fetchBalance: () async => purchases,
    );
    await runScreen(t, () => PostJobForm(isRepost: false, existingJob: null, instantPassDeps: deps), (request) {
      final path = request.url.path;
      if (path.endsWith('/job/5')) return job;
      if (path.endsWith('/billing/summary')) {
        return {
          'ok': true, 'free': {'used': 0, 'limit': 3},
          'passes': {'instant': purchases},
          'forSale': {'passes': [{'id': 'instant_1', 'amount': purchases == 0 ? 4400 : 8900}]},
        };
      }
      return reply(request);
    }, () async {
      await _toPublish(t);
      await t.tap(find.text('무료 공개 예약하기').hitTestable());
      await settle(t);
      await t.tap(find.text('지금 공개 · 4,400원').hitTestable());
      await settle(t);
      expect(purchases, 1);
      expect(attempts, 2);
      await shot(t, 'reserved-recovery');
      await t.tap(find.text('나중에 쓸게요').hitTestable());
      await settle(t);
      expect(find.text('지금 공개 · 이용권 1장 사용').hitTestable(), findsOneWidget);
      expect(find.textContaining('4,400원'), findsNothing);
      expect(find.textContaining('8,900원'), findsNothing);
      expect(purchases, 1);
      await shot(t, 'reserved-recovered');
    }, width: 320, height: 568, scale: 1.3, prefs: _draft());
  });

  for (final (key, data, want) in <(String, Map<String, dynamic>, String)>[
    ('pass', {'passes': {'instant': 1}}, '지금 공개 · 이용권 1장 사용'),
    ('subscription', {'subscription': {'unlimitedInstant': true}}, '지금 공개 · 구독 혜택'),
    ('unknown', {}, '지금 공개하기'),
    ('failure', {}, '지금 공개하기'),
  ]) {
    testWidgets('무료 예약 이후 보유 혜택을 다시 조회한다 $key', (t) async {
      _push(true);
      final reply = _server();
      var posted = false;
      await runScreen(t, _form, (request) {
        final path = request.url.path;
        if (path.contains('/job/post_job')) posted = true;
        if (posted && path.endsWith('/billing/summary')) {
          return key == 'failure' ? jsonReply({}, 500) : {'ok': true, ...data};
        }
        return reply(request);
      }, () async {
        await _toPublish(t);
        await t.tap(find.text('무료 공개 예약하기').hitTestable());
        await settle(t);
        expect(find.text(want).hitTestable(), findsOneWidget);
        expect(find.textContaining('8,900원'), findsNothing);
        await shot(t, 'reserved-$key');
      }, width: 320, height: 568, scale: 1.3, prefs: _draft());
    });
  }

  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('처음 쓰는 사장님: 업종과 제목만 정하면 근무지로 간다 $n', (t) async {
      await runScreen(t, _form, _server(), () async {
        expect(find.text('1 / 5'), findsOneWidget);
        expect(find.text('지난 공고 불러오기'), findsNothing);
        expect(find.text(keepWords('업종을 골라 주세요')), findsOneWidget);
        await shot(t, '01-업종-처음_$n');
        await _tap(t, find.text('기타'));
        expect(find.text(keepWords('하는 일을 제목에 적어 주세요.')), findsOneWidget);
        expect(find.text(keepWords('공고 제목에 어떤 일인지 적어 주세요')), findsOneWidget);
        await _tap(t, find.text('이벤트·행사'));
        final title = find.widgetWithText(TextField, '예) 잠실 팝업 행사스태프');
        await t.ensureVisible(title);
        await settle(t);
        await t.enterText(title, '잠실 팝업 행사스태프');
        await settle(t);
        await shot(t, '01-업종-고름_$n');
        await t.tap(find.text('근무지 입력하기'));
        await settle(t);
        expect(find.text('2 / 5'), findsOneWidget);
        expect(find.text('현재 위치로 찾기'), findsOneWidget);
        expect(find.text(keepWords('근무지를 선택해 주세요')), findsOneWidget);
        await shot(t, '03-근무지-처음_$n');
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('불러온 세부 직종은 같은 업종이면 남고, 업종을 바꾸면 업종 이름만 보낸다 $n', (t) async {
      for (final (pick, want, sub) in [('이벤트·행사', '행사스태프', '행사스태프'), ('기타', '기타', null)]) {
        await runScreen(t, _form, _server(), () async {
          await _tap(t, find.text('이어서 작성'));
          await _tap(t, find.text(pick));
          for (final b in ['근무지 입력하기', '근무일 정하기', '급여 정하기', '상세 내용 입력하기', '공개 방법 선택하기']) {
            if (b == '근무일 정하기') await shot(t, '03-근무지_$n');
            await t.tap(find.text(b));
            await settle(t);
          }
          await _free(t);
          String? sent(String k) => RegExp('name="$k"\r\n(?:[^\r\n]+\r\n)*\r\n([^\r]*)\r\n').firstMatch(_sent)?.group(1);
          expect(sent('category'), want);
          expect(sent('category_major'), pick);
          expect(sent('category_sub'), sub);
        }, width: w, height: h, scale: sc, prefs: _draft(more: {'v': 3, 'q': 0, 'mode': 'dates', 'dates': [dayAfter(15)]}));
      }
    });

    testWidgets('지난 공고 하나면 바로, 날짜만 비어 있다 $n', (t) async {
      await runScreen(t, _form, _server(past: [_past(1, '팝업 방문객 안내')]), () async {
        await _tap(t, find.text(keepWords('지난 공고 불러오기')));
        expect(find.textContaining(keepWords('날짜를 새로 골라 주세요')), findsOneWidget);
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsOneWidget);
        await shot(t, '05-지난-공고-날짜부터_$n');
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        expect(find.text('서울 송파구 올림픽로 300'), findsOneWidget);
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        expect(find.widgetWithText(TextField, '팝업 방문객 안내'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('올리기 전: 동의한 사장님은 채팅 질문이 켜져 있고, 끈 선택이 남는다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text(keepWords('팝업 방문객 안내')), findsOneWidget);
        expect(find.textContaining('/ 5'), findsNothing); // 공고 확인에는 번호가 없다
        expect(find.text(_chatOnText).hitTestable(), findsOneWidget); // 버튼 바로 위
        await shot(t, '09-공고-확인-채팅_$n');
        await t.tap(find.text(_chatOnText));
        await settle(t);
        expect(find.text('아리 설정'), findsOneWidget);
        expect(find.text(keepWords('전화면접 우선')), findsNothing); // 전화가 열리지 않은 사장님
        // 늘 켜진 '근무 날짜'는 누를 수 없어도 흐리지 않고, 나머지는 눌러 고른다
        RawChip chip(String s) => t.widget(find.ancestor(of: find.text(s), matching: find.byType(RawChip)).first);
        expect((chip('근무 날짜 가능').isEnabled, chip('근무 날짜 가능').selected, chip('근무 날짜 가능').onSelected), (true, true, null));
        await _tap(t, find.text('비슷한 경험'));
        expect(chip('비슷한 경험').selected, isTrue);
        await shot(t, '07-아리-설정_$n');
        await _tap(t, find.text('비슷한 경험'));
        expect(chip('비슷한 경험').selected, isFalse);
        await _tap(t, _switchOf('아리가 먼저 물어보기'));
        await t.tap(find.text('확인'));
        await settle(t);
        expect(find.text(_offText), findsOneWidget);
        // 닫았다 다시 열어도 꺼짐 그대로
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text(_offText), findsOneWidget);
        await _free(t);
        expect(_aiSent(), {'enabled': false});
        expect(_ev('job_post_ai_question'), ['view', 'open', 'set', 'view']); // 화면마다 노출 1번
        expect(_done()['ai_question'], false);
        expect(_sent, contains('headcount_per_day'));
        expect(_sent, isNot(contains('adult_permit')));
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('전화면접: 동의하고 이용량이 남았을 때만 저절로 켜지고 채팅 질문을 함께 보낸다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true, phone: _phone(3, 5)), () async {
        await _toPublish(t);
        expect(find.text(_callOnText).hitTestable(), findsOneWidget);
        await t.ensureVisible(find.text(keepWords('전화면접 우선')));
        await settle(t);
        await shot(t, '09-공고-확인-전화_$n');
        await _free(t);
        expect(_sent, contains('{"call":true}'));
        expect(_aiSent()?['enabled'], true);
        expect(_done()['ai_call'], true);
      }, width: w, height: h, scale: sc, prefs: _draft());
      // 열려 있어도 이용량이 없거나, 이용량을 알 수 없거나, 동의 전이면 켜지 않는다
      for (final (phone, Object? consent, want) in [(_phone(0, 0), true, _chatOnText), (<String, dynamic>{'available': true}, true, _chatOnText), (_phone(3, 5), null, _offText)]) {
        await runScreen(t, _form, _server(consent: consent, phone: phone), () async {
          await _toPublish(t);
          expect(find.text(want), findsOneWidget);
          await _free(t);
          expect(_sent, isNot(contains('phone_interview')));
          expect(_done()['ai_call'], false);
        }, width: w, height: h, scale: sc, prefs: _draft());
      }
    });

    testWidgets('전화면접: 고른 공개 방법의 남은 통화를 따르고, 직접 끄면 다음에도 채팅만 $n', (t) async {
      await runScreen(t, _form, _server(consent: true, phone: _phone(0, 5)), () async {
        await _toPublish(t);
        expect(find.text(_chatOnText), findsOneWidget);
        await _tap(t, find.text('지금 바로 공개').first);
        expect(find.text(_callOnText), findsOneWidget);
        await t.tap(find.text(_callOnText));
        await settle(t);
        await shot(t, '09-아리-설정-전화_$n');
        await _tap(t, _switchOf('전화면접 우선'));
        await t.tap(find.text('확인'));
        await settle(t);
        expect(find.text(_chatOnText), findsOneWidget);
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await _tap(t, find.text('지금 바로 공개').first);
        expect(find.text(_chatOnText), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft());
      await runScreen(t, _form, _server(consent: true, phone: _phone(3, 5)), () async {
        await _toPublish(t);
        expect(find.text(_chatOnText), findsOneWidget);
        await _free(t);
        expect(_aiSent()?['enabled'], true);
        expect(_sent, isNot(contains('phone_interview')));
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'ariCall': false}));
    });

    testWidgets('전화면접을 서버가 못 켰으면 완료 화면에서 말한다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true, phone: _phone(3, 5), posted: {'jobId': 5, 'status': 'reserved', 'phone_interview': {'call': false}}), () async {
        await _toPublish(t);
        await _free(t);
        expect(find.textContaining(keepWords('전화면접은 켜지 못했어요')), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('부족한 것은 그것만 말하고, 채우러 가면 돌아와 켜진다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text(_offText), findsOneWidget);
        expect(find.text(keepWords('설명 50자 이상 필요')), findsOneWidget);
        await t.tap(find.text(_offText));
        await settle(t);
        await _tap(t, find.text('채우러 가기 ›'));
        expect(find.text('5 / 5'), findsOneWidget);
        await t.enterText(find.byType(TextField).first, '행사장 입구에서 방문객의 예약을 확인하고 입장 순서와 물품 보관소 위치를 안내해요. 처음 오셔도 시작 전에 함께 연습할 수 있어요.');
        await settle(t);
        await shot(t, '08-상세-내용_$n');
        await t.tap(find.text('수정 마치고 돌아가기'));
        await settle(t);
        expect(find.text('언제 공개할까요?'), findsOneWidget);
        expect(find.text(_chatOnText), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'description': '짧은 설명'}));
    });

    testWidgets('아리 질문: 동의 전·거절·조회 실패는 꺼진 채, 올릴 때 동의창 없이 올라간다 $n', (t) async {
      for (final Object? c in [null, false, 'fail']) {
        _sent = '';
        _sends = 0;
        await runScreen(t, _form, _server(consent: c), () async {
          await _toPublish(t);
          expect(find.text(_offText), findsOneWidget, reason: '$c');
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
        await t.tap(find.text(_chatOnText));
        await settle(t);
        await _type(t, '보건증 있으세요?');
        await t.tap(find.text('확인'));
        await settle(t);
        await _free(t);
        expect(_aiSent()?['enabled'], true);
        expect(_aiSent()?['custom'], '보건증 있으세요?');
        expect(_sent, isNot(contains('phone_interview'))); // 전화가 열리지 않은 사장님
        expect(_done()['ai_question'], true);
        expect(jsonEncode(_events), isNot(contains('보건증')));
      }, width: w, height: h, scale: sc, prefs: _draft());
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text(_offText), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'aiReply': {'enabled': false, 'checks': ['date'], 'custom': '', 'adultOnly': false}}));
    });

    testWidgets('아리 질문: 동의 조회가 잠깐 실패해도 켜 둔 선택은 남는다 $n', (t) async {
      Object? c = 'fail';
      await runScreen(t, _form, (r) => _server(consent: c)(r), () async {
        await _toPublish(t);
        expect(find.text(_offText), findsOneWidget);
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        c = true;
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.text(_chatOnText), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _draft(more: {'aiReply': {'enabled': true, 'checks': ['experience'], 'custom': '', 'adultOnly': false}}));
    });

    testWidgets('무료 기간 뒤: 무료 예약이면 켜짐도 전송도 없고, 바로 공개로 바꾸면 그때 노출 1번 $n', (t) async {
      aiFreeForTest = false;
      addTearDown(() => aiFreeForTest = null);
      await runScreen(t, _form, _server(consent: true), () async {
        await _toPublish(t);
        expect(find.text(_offText), findsOneWidget);
        expect(_ev('job_post_ai_question'), isEmpty);
        await shot(t, '15-무료-기간-뒤-무료_$n');
        await _tap(t, find.text('지금 바로 공개').first);
        expect(find.text(_chatOnText), findsOneWidget);
        expect(_ev('job_post_ai_question'), ['view']);
        await _tap(t, find.text('12시간 뒤 공개').first);
        expect(find.text(_offText), findsOneWidget);
        await _tap(t, find.text('지금 바로 공개').first);
        expect(_ev('job_post_ai_question'), ['view']);
        await _tap(t, find.text('12시간 뒤 공개').first);
        await _free(t);
        expect(_aiSent(), {'enabled': false});
        expect(_done()['ai_question'], false);
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('외부 신청 공고에는 아리 질문이 켜지지 않는다 $n', (t) async {
      await runScreen(t, _form, _server(consent: true, passes: 2), () async {
        await _toPublish(t);
        expect(find.text(_offText), findsOneWidget);
        expect(find.text(keepWords('앱에서 지원받기 필요')), findsOneWidget);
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
        expect(find.text('4 / 5'), findsOneWidget);
        await t.tap(find.text('수정 마치고 돌아가기'));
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

    testWidgets('추천인 할인 금액은 무료 예약이 끝나도 같다 $n', (t) async {
      _push(true);
      final reply = _server();
      await runScreen(t, _form, (request) {
        if (!request.url.path.endsWith('/billing/summary')) return reply(request);
        return {
          'ok': true,
          'free': {'used': 0, 'limit': 3},
          'passes': {'instant': 0},
          'forSale': {
            'passes': [
              {'id': 'instant_1', 'amount': 4400, 'name': '바로 공개',
               'offerLabel': '추천인 첫 결제 반값 · 정가 8,900원',
               'iosProductId': 'com.iljujob.pass1_barogo50', 'portoneProductId': 'instant_1'},
            ],
          },
        };
      }, () async {
        await t.tap(find.text('이어서 작성'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.textContaining('4,400원'), findsOneWidget);
        await shot(t, 'offer-$n');
        await t.tap(find.text('무료 공개 예약하기').hitTestable());
        await settle(t);
        expect(find.text('지금 공개 · 4,400원').hitTestable(), findsOneWidget);
        expect(find.textContaining('8,900원'), findsNothing);
        expect(find.text(keepWords('무료')).hitTestable(), findsOneWidget);
        await shot(t, 'reserved-$n');
      }, width: w, height: h, scale: sc, prefs: _draft());
    });

    testWidgets('올린 뒤 다음 할 일은 하나 $n', (t) async {
      final next = ['지원 알림 켜기', '지금 공개 · 8,900원', '단골·동네에 공고 퍼뜨리기'];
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
        expect(find.text('3 / 5'), findsOneWidget);
        await shot(t, '13-다시-올리기_$n');
      }, width: w, height: h, scale: sc, prefs: _owner);
      await runScreen(t, _form, _server(past: [_past(1, '매장 평일 안내', weekdays: '월,수,금', type: 'long')]), () async {
        await _tap(t, find.text(keepWords('지난 공고 불러오기')));
        expect(find.textContaining(keepWords('일정을 확인해 주세요')), findsOneWidget);
        expect(find.text(keepWords('일할 날짜를 골라 주세요')), findsNothing);
        await _tap(t, find.text('급여 정하기')); // 요일이 있어 바로 넘어간다
        expect(find.text('4 / 5'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _owner);
    });

    testWidgets('지난 공고 사진은 따라오지 않는다고 미리 말하고, 주소를 부르지 않는다 $n', (t) async {
      final job = Job.fromJson({..._past(1, '팝업 방문객 안내'), 'image_urls': ['https://example.com/a.jpg']});
      final hosts = <String>{};
      await runScreen(t, () => _form(repost: true, job: job), (r) {
        hosts.add(r.url.host);
        return _server()(r);
      }, () async {
        expect(find.textContaining(keepWords('사진 1장은 상세 내용에서 다시')), findsOneWidget);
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
