// 개편 2차(#2265) 사장님 근무: 고른 현장만의 급여, 매주 반복 저장 전 확인, 서버가 겹침을 막으면 저장 안 됨.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/ari_board_service.dart';
import 'package:iljujob/data/services/ari_service.dart';
import 'package:iljujob/presentation/ari/work_tab/work_tab.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';

import 'support.dart';

class _Api extends AriBoardService {
  final data = jsonDecode(File('test/fixtures/work_tab/four_sites.json').readAsStringSync()) as Map<String, dynamic>;
  final sent = <(String, Map?)>[], asked = <String>[];
  bool oldServer = false;
  bool payOffline = false;
  int overlapFrom = 99; // 이 번째 저장부터 서버가 겹침으로 막는다
  _Api() {
    for (final where in [data['/sites'], data['/board/week']]) {
      for (final (i, s) in ((where as Map)['sites'] as List).indexed) {
        s['name'] = ['잠실 팝업', '성수 쇼룸', '코엑스 행사', '물류 창고'][i];
      }
    }
    final days = (((data['/board/week'] as Map)['people'] as List).first as Map)['days'] as List;
    (days[0] as List).first['schedule_id'] = 5;
    for (final (i, s) in ((data['/attendance'] as Map)['shifts'] as List).indexed) {
      s['site_id'] = [1, 2, 4][i];
    }
  }

  @override
  Future<BoardJson> request(String method, String path, [BoardJson? body]) async {
    asked.add('$method $path');
    if (method != 'GET') {
      sent.add(('$method $path', body));
      if (path == '/slots' && sent.length >= overlapFrom) {
        throw AriException('겹치는 근무가 있어요.', 'SHIFT_OVERLAP', [
          {'date': '2027-01-16', 'site': '성수점', 'start': '10:00', 'end': '18:00'},
        ]);
      }
      return {'slot_id': 77};
    }
    final uri = Uri.parse(path), v = (data[uri.path] as Map?)?.cast<String, dynamic>() ?? {};
    if (uri.path == '/staff/1') {
      return {'id': 1, 'name': '민지', 'schedules': [{'id': 5, 'weekdays': '1', 'start_time': '09:00', 'end_time': '13:00', 'starts_on': '2026-11-02'}]};
    }
    final site = int.tryParse(uri.queryParameters['site_id'] ?? '');
    if (uri.path == '/attendance') {
      final rows = [for (final s in v['shifts'] as List) if (site == null || oldServer || s['site_id'] == site) s];
      return {'shifts': rows, if (!oldServer) 'site_id': site};
    }
    if (uri.path == '/board/pay') {
      if (payOffline) throw StateError('offline');
      return {...v, 'people': [{'staff_id': 1, 'name': '민지', 'juhu': {'state': 'candidate', 'amount': 30000}}], if (!oldServer) 'site_id': site};
    }
    return v;
  }
}

void main() {
  setUpAll(loadAppFonts);
  for (final (w, h, scale) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();
    Future<void> open(WidgetTester t, _Api api, int tab, Future<void> Function() body) =>
        runScreen(t, () => Scaffold(body: WorkTab(service: api, date: DateTime(2026, 12, 7), initialTab: tab)), (_) => {}, body,
            width: w, height: h, scale: scale, prefs: {'userId': 8, 'userType': 'client', 'work_tab_intro_v1': true});
    Future<void> pickSite(WidgetTester t, String name) async {
      await t.tap(find.text('모든 현장'));
      await settle(t);
      await t.tap(find.text(name).last);
      await settle(t);
    }
    Future<void> openForm(WidgetTester t) async {
      await t.tap(find.byIcon(Icons.add_rounded));
      await settle(t);
      await t.tap(find.text('근무 넣기').last);
      await settle(t);
      await t.tap(find.text('민재').last); // 9~18시로 두면 월요일에 이미 근무가 있다
      await settle(t);
    }
    Future<void> show(WidgetTester t, Finder f) async {
      // 글 칸도 Scrollable이라 세로로 가장 큰 것을 민다
      final all = find.byType(Scrollable).hitTestable().evaluate().where((e) => axisDirectionToAxis((e.widget as Scrollable).axisDirection) == Axis.vertical).toList()
        ..sort((a, b) => b.size!.height.compareTo(a.size!.height));
      await t.scrollUntilVisible(f, 120, scrollable: find.byWidget(all.first.widget));
      await t.ensureVisible(f);
      await settle(t);
    }

    testWidgets('급여: 고른 현장만, 탭을 옮겨도 그대로, 주휴는 섞지 않는다 $n', (t) async {
      final api = _Api();
      await open(t, api, 4, () async {
        expect(find.textContaining('전체 현장 4곳'), findsOneWidget);
        await shot(t, '급여-모든-현장_$n');
        await pickSite(t, '잠실 팝업');
        expect(find.textContaining('잠실 팝업만'), findsOneWidget);
        expect(find.textContaining('더할 수 있어요'), findsNothing); // 주휴 후보 금액
        expect(find.textContaining('민재'), findsNothing);
        await shot(t, '급여-한-현장_$n');
        expect(api.asked.where((p) => p.contains('/board/pay')).last, contains('site_id=1'));
        expect(api.asked.where((p) => p.contains('/attendance')).last, contains('site_id=1'));
        await t.tap(find.text('기록 받기'));
        await settle(t);
        expect(find.textContaining(keepWords('잠실 팝업 기록만')), findsOneWidget);
        expect(api.exportPath('2026-12-01', '2026-12-31', 'person', 1), endsWith('&by=person&site_id=1'));
        await shot(t, '급여-한-현장-파일_$n');
        await t.tapAt(const Offset(10, 10));
        await settle(t);
        await t.tap(find.text('출퇴근'));
        await settle(t);
        expect(find.text('잠실 팝업'), findsWidgets);
        await t.tap(find.text('급여'));
        await settle(t);
        expect(find.textContaining('잠실 팝업만'), findsOneWidget);
      });
    });

    testWidgets('급여: 서버가 현장을 확인해 주지 않으면 금액을 보이지 않는다 $n', (t) async {
      final api = _Api()..oldServer = true;
      await open(t, api, 4, () async {
        await pickSite(t, '성수 쇼룸');
        expect(find.textContaining(RegExp(r'\d원')), findsNothing);
        expect(find.textContaining(keepWords('따로 확인하지 못했어요')), findsOneWidget);
        await shot(t, '급여-현장-확인-안-됨_$n');
        await t.tap(find.text('모든 현장 급여 보기'));
        await settle(t);
        expect(find.textContaining('전체 현장 4곳'), findsOneWidget);
      });
    });

    testWidgets('근무표: 오늘 현장별 인원을 누르면 그 현장만 $n', (t) async {
      final api = _Api();
      await open(t, api, 0, () async {
        expect(find.textContaining('오늘 3명'), findsOneWidget);
        await shot(t, '근무표-오늘-현장별-인원_$n');
        await t.tap(find.text('잠실 팝업 1명'));
        await settle(t);
        expect(find.textContaining('오늘 1명'), findsOneWidget);
        expect(find.text('모든 현장'), findsNothing);
      });
    });

    testWidgets('근무표: 빈자리는 그날만 세고 급여가 끊겨도 시간과 현장이 보인다 $n', (t) async {
      final api = _Api()..payOffline = true;
      final openings = api.data['/board/week']['open'] as List;
      openings.add({...openings.first as Map, 'slot_id': 34, 'date': '2026-12-08'});
      openings.add({...openings.first as Map, 'slot_id': 35, 'date': '2026-12-03'});
      await open(t, api, 0, () async {
        final vacant = find.byKey(const ValueKey('work-vacant-strip'));
        await show(t, vacant);
        expect(find.text('12/7(월) 빈자리 1곳'), findsOneWidget);
        await t.tap(vacant);
        await settle(t);
        expect(find.text('12월 7일 월'), findsOneWidget);
        expect(find.textContaining('\n잠실 팝업'), findsWidgets);
        expect(find.textContaining('기본급 참고'), findsNothing);
        await shot(t, '하루-현장별_$n');
      });
    });

    testWidgets('근무표: 한 현장만 보고 보낼 때 범위를 먼저 확인한다 $n', (t) async {
      final api = _Api();
      await open(t, api, 0, () async {
        await pickSite(t, '성수 쇼룸');
        await t.tap(find.text('근무표 보내기'));
        await settle(t);
        expect(find.text('모든 현장에 보낼까요?'), findsOneWidget);
        await shot(t, '보내기-범위_$n');
        await t.tap(find.text('취소'));
        await settle(t);
        expect(api.sent, isEmpty);
      });
    });

    testWidgets('매주 반복: 누구·어디·언제부터를 보고 저장, 겹치면 저장 안 됨 $n', (t) async {
      final api = _Api()..overlapFrom = 1;
      await open(t, api, 0, () async {
        await openForm(t);
        await show(t, find.text('매주 반복'));
        await t.tap(find.text('매주 반복'));
        await settle(t);
        await show(t, find.text('날짜').evaluate().isEmpty ? find.text('시작하는 날') : find.text('날짜'));
        await t.tap(find.text('시작하는 날'));
        await settle(t);
        await t.tap(find.text('9').last);
        await t.tap(find.text('OK'));
        await settle(t);
        await show(t, find.byKey(const ValueKey('repeat-summary')));
        expect(find.textContaining(keepWords('매주 수 09:00–18:00, 12/9(수)부터')), findsOneWidget);
        await t.tap(find.widgetWithText(AppFilterPill, '금'));
        await settle(t);
        await shot(t, '반복-요일과-시작일_$n');
        await t.tap(find.text('매주 반복 확인하기'));
        await settle(t);
        expect(find.textContaining(keepWords('매주 수·금')), findsWidgets);
        expect(find.textContaining('민재님 ·'), findsOneWidget);
        expect(api.sent, isEmpty); // 확인 전에는 저장하지 않는다
        await shot(t, '반복-저장-전-확인_$n');
        await t.tap(find.text('매주 반복 넣기'));
        await settle(t);
        expect(find.text('근무가 겹쳐서 저장하지 않았어요'), findsOneWidget);
        expect(find.textContaining(keepWords('성수점 10:00–18:00')), findsOneWidget);
        await shot(t, '반복-서버-겹침_$n');
        await t.tap(find.text('시간 다시 고르기'));
        await settle(t);
        expect(find.text('매주 반복 확인하기'), findsOneWidget); // 적은 내용 그대로
        api.overlapFrom = 99;
        await t.tap(find.text('매주 반복 확인하기'));
        await settle(t);
        await t.tap(find.text('매주 반복 넣기'));
        await settle(t);
        expect(find.text('매주 반복 확인하기'), findsNothing);
      });
      expect(api.sent.length, 2);
      expect(api.sent.last.$2!['repeat_weekdays'], [3, 5]);
      expect(api.sent.last.$2!['work_date'], '2026-12-09');
      expect(api.sent.last.$2!['site_id'], 1);
    });

    testWidgets('반복 근무 메뉴: 하루만과 계속을 나누고, 서버가 허용할 때만 계속 바꾸기 $n', (t) async {
      for (final allowed in [false, true]) {
        final api = _Api();
        final slot = (((((api.data['/board/week'] as Map)['people'] as List).first as Map)['days'] as List)[0] as List).first as Map;
        if (allowed) slot['schedule_editable'] = true;
        await open(t, api, 0, () async {
          await show(t, find.byKey(const ValueKey('work-day-2026-12-14')));
          await t.tap(find.byKey(const ValueKey('work-day-2026-12-14')));
          await settle(t);
          await t.tap(find.text('민지').last);
          await settle(t);
          expect(find.textContaining('이날 하루만 고쳐요'), findsOneWidget);
          expect(find.text('앞으로 계속 바꾸기'), allowed ? findsOneWidget : findsNothing);
          if (!allowed) return;
          await shot(t, '반복-메뉴_$n');
          await t.tap(find.text('앞으로 계속 바꾸기'));
          await settle(t);
          await t.tap(find.widgetWithText(AppFilterPill, '수'));
          await settle(t);
          expect(find.textContaining(keepWords('매주 월·수 09:00–13:00')), findsOneWidget);
          await shot(t, '반복-계속-바꾸기_$n');
          await t.tap(find.text('이날부터 계속 바꾸기'));
          await settle(t);
        });
        if (allowed) {
          expect(api.sent.single.$1, 'PATCH /schedules/5');
          expect(api.sent.single.$2, {'from_date': '2026-12-14', 'weekdays': [1, 3], 'start_time': '09:00', 'end_time': '13:00'});
        }
      }
    });

    testWidgets('직원: 이번 주 고정 근무만 보기 $n', (t) async {
      await open(t, _Api(), 3, () async {
        await t.tap(find.text('이번 주 고정 근무 1'));
        await settle(t);
        expect(find.text('민지'), findsOneWidget);
        expect(find.text('민재'), findsNothing);
        await shot(t, '직원-고정-근무만_$n');
      });
    });
  }
}
