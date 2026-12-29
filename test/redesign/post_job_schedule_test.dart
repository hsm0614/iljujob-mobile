// 공고 작성 새 흐름(#2387): 떨어진 날짜·모두/하루만, 반복 기간 직접 정하기, 야간, 확인 뒤 고치기, 옛 임시저장, 서버 미지원, 무료 복귀, 예약 취소.
// 모두 가상 예시 — 실제 서버·결제·발송을 부르지 않는다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/config/job_categories.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_parts.dart';
import 'package:iljujob/utils/date_ymd.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

var _user = 700;
Map<String, Object> _prefs(Map<String, Object?> more) => {
  'userId': ++_user,
  'userType': 'client',
  'accessToken': 'mock',
  'post_job_draft_v1': jsonEncode({
    'v': 2, 'q': 2, 'title': '코엑스 행사스태프', 'titleTyped': false, 'tasks': ['행사스태프'], 'category': '행사스태프',
    'placeName': '코엑스', 'location': '서울 강남구 영동대로 513', 'locationCity': '서울 강남구', 'lat': 37.51, 'lng': 127.05,
    'mode': 'dates', 'dates': <String>[], 'weekdays': <String>[], 'payType': '시급', 'pay': 0, 'headcount': 2, ...more,
  }),
};

/// 확인 화면까지 다 채운 초안
Map<String, Object> _full([Map<String, Object?> more = const {}]) => _prefs({
  'q': 4, 'dates': [dayAfter(15), dayAfter(17)], 'rule': 'all', 'startTime': '09:00', 'endTime': '13:00', 'pay': 13000, ...more,
});

var _dated = true;
final _calls = <String>[];
http.Request? _post;

Object? _reply(http.Request r) {
  final p = r.url.path;
  _calls.add('${r.method} $p');
  if (p.endsWith('/job/posting-dates')) return _dated ? {'postingDates': true} : null;
  if (p.contains('/job/post_job')) {
    _post = r;
    return {'jobId': 5, 'status': 'reserved'};
  }
  if (p.endsWith('/billing/summary')) return {'ok': true, 'free': {'used': 0, 'limit': 3}};
  if (p.endsWith('/pass/remain')) return {'instant': 0, 'instant7': 0, 'urgent': 0};
  if (p.contains('/client/profile')) return {'company_name': '모아기획', 'manager_name': '담당', 'phone': ''};
  if (p.contains('nearby-workers')) return {'count': 40, 'few': false};
  return <String, dynamic>{};
}

/// 멀티파트 본문에서 칸 하나
String? _field(String name) => RegExp('name="$name"\\r\\n(?:[^\\r\\n]+\\r\\n)*\\r\\n([\\s\\S]*?)\\r\\n--').firstMatch(utf8.decode(_post!.bodyBytes))?.group(1);

Widget _form() => PostJobForm(key: UniqueKey(), isRepost: false, existingJob: null);

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await settle(t);
  await t.tap(f);
  await settle(t);
}

Future<void> _open(WidgetTester t) => _tap(t, find.text('이어서 작성'));
Future<Map> _draftNow() async => jsonDecode((await SharedPreferences.getInstance()).getString('post_job_draft_v1')!) as Map;
Finder _k(String s) => find.text(keepWords(s));
Finder _kk(String s) => find.textContaining(keepWords(s));
bool _on(WidgetTester t, String label) => t.widget<AppPrimaryButton>(find.widgetWithText(AppPrimaryButton, label)).onPressed != null;

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    // 알림은 켜진 것으로
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/firebase_messaging'),
      (c) async => c.method.contains('getNotificationSettings') ? {'authorizationStatus': 1, 'alert': 1, 'announcement': 0, 'badge': 1,
        'carPlay': 0, 'criticalAlert': 0, 'lockScreen': 1, 'notificationCenter': 1, 'showPreviews': 1, 'timeSensitive': 0, 'sound': 1,
        'providesAppNotificationSettings': 0} : null,
    );
    _dated = true;
    _calls.clear();
    _post = null;
  });

  test('날짜·요일 묶음·공휴일 계산과 업종 칸', () {
    final sat = DateTime(2027, 1, 2);
    expect(repeatDates(DateTime(2027, 1, 1), 3, ['토']).map(shortDay), ['1/2(토)', '1/9(토)', '1/16(토)']);
    expect(repeatDates(sat, 0, ['토']), isEmpty);
    expect(busiestWeek([sat, plusDays(sat, 6), plusDays(sat, 7), plusDays(sat, 60)]), 2); // 떨어진 날은 한 주로 안 친다
    expect([weekdaysText(['금', '월', '화', '수', '목']), weekdaysText(['금', '월', '수']), weekdaysText(['일', '토'])], ['월~금', '월·수·금', '토·일']);
    // 시안 예시: 2027-01-04부터 12주 평일 60일, 그 안의 공휴일은 2/8·2/9·3/1
    final days = repeatDates(DateTime(2027, 1, 4), 12, ['월', '화', '수', '목', '금']);
    expect((days.length, shortDay(days.last)), (60, '3/26(금)'));
    expect(days.where(isHoliday).map(shortDay), ['2/8(월)', '2/9(화)', '3/1(월)']);
    // 업종 칸은 앱의 업종 목록과 같은 이름을 저장한다
    final names = {for (final c in jobCategories) c.name};
    expect({for (final (name, _, _) in kPostMajors) name}..remove('기타'), names..remove('기타'));
  });

  testWidgets('월을 넘겼다가 돌아와도 고른 날짜만 유지하고 지난 날은 고를 수 없다', (t) async {
    final selected = <DateTime>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => PostingMonthCalendar(
        today: DateTime(2026, 12, 30),
        selected: selected,
        onTap: (d) => update(() {
          if (!selected.remove(d)) selected.add(d);
        }),
      ),
    ))));
    await _tap(t, find.byKey(const ValueKey('day-2026-12-29')));
    expect(selected, isEmpty);
    await _tap(t, find.byKey(const ValueKey('day-2026-12-31')));
    await _tap(t, find.byTooltip('다음 달'));
    await _tap(t, find.byKey(const ValueKey('day-2027-01-02')));
    expect(selected.map(toYmd), ['2026-12-31', '2027-01-02']);
    await _tap(t, find.byTooltip('이전 달'));
    await _tap(t, find.byKey(const ValueKey('day-2026-12-31')));
    expect(selected.map(toYmd), ['2027-01-02']);
  });

  for (final (w, h, sc) in [(390.0, 844.0, 1.0), (320.0, 568.0, 1.3)]) {
    final n = w.toInt();

    testWidgets('떨어진 이틀·하루만 가능·야간을 정해 끝까지 올린다 $n', (t) async {
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        for (final d in [dayAfter(17), dayAfter(15)]) {
          if (find.byKey(ValueKey('day-$d')).evaluate().isEmpty) {
            final back = d == dayAfter(15) && DateTime.parse(d).month != DateTime.parse(dayAfter(17)).month;
            await _tap(t, find.byTooltip(back ? '이전 달' : '다음 달'));
          }
          await _tap(t, find.byKey(ValueKey('day-$d')));
        }
        final two = '${shortDay(DateTime.parse(dayAfter(15)))}, ${shortDay(DateTime.parse(dayAfter(17)))}';
        expect(find.text(two), findsOneWidget);
        await shot(t, '20-떨어진-날짜_$n');
        expect(_k('하루만 지원해도 되는지 선택해 주세요'), findsOneWidget); // 대신 정하지 않는다
        await _tap(t, find.text('하루만도 가능'));
        await t.ensureVisible(w >= 390 ? _k('언제 일하나요?') : find.byType(PostingMonthCalendar));
        await settle(t);
        await shot(t, '04-월별-일정_$n');
        await _tap(t, _k('출근'));
        await t.enterText(find.byType(TextField).last, '2200');
        await settle(t);
        await t.enterText(find.byType(TextField).last, '6');
        await settle(t);
        expect(_on(t, '근무 시간 적용'), isFalse);
        await shot(t, '21-근무-시간-야간_$n');
        await _tap(t, find.text('다음 날 06:00 퇴근 확인'));
        await t.tap(find.text('근무 시간 적용'));
        await settle(t);
        expect(_k('다음 날 퇴근'), findsOneWidget);
        await t.ensureVisible(find.text('하루 모집 인원'));
        await settle(t);
        await shot(t, '22-일정-다-정함_$n');
        await _tap(t, find.text('급여 정하기'));

        expect(find.text('월급'), findsNothing); // 끝나는 날이 있는 공고
        await t.enterText(find.byType(TextField).first, '10500');
        await settle(t);
        expect(_kk('최저시급보다 낮아요'), findsOneWidget); // 2027년 최저시급
        expect(_on(t, '상세 내용 입력하기'), isFalse);
        await t.enterText(find.byType(TextField).first, '13000');
        await settle(t);
        await shot(t, '23-급여_$n');
        await _tap(t, find.text('상세 내용 입력하기'));
        await t.enterText(find.byType(TextField).first, '행사장 입구에서 방문객의 예약을 확인하고 입장 순서와 물품 보관 위치를 안내해요. 첫 근무 전 함께 연습해요.');
        await settle(t);
        await shot(t, '08-상세-작성_$n');
        await _tap(t, _k('더 정하기'));
        await _tap(t, find.text('60분'));
        await shot(t, '24-더-정하기_$n');
        await t.enterText(find.widgetWithText(TextField, '예) 건설업 이수증, 경력 1개월'), '행사 경험');
        await settle(t);
        await t.tap(find.text('완료'));
        await settle(t);
        await shot(t, '25-상세-내용_$n');
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await shot(t, '26-공개-방법_$n');
        await _tap(t, find.text('공고 확인 ›'));
        expect(_kk('22:00 ~ 다음 날 06:00 · 휴게 60분 · 하루 2명'), findsOneWidget);
        expect(_k('하루만도 지원할 수 있어요'), findsOneWidget);
        await shot(t, '25-공고-확인_$n');
        await t.tap(find.text('공개 방법으로 돌아가기'));
        await settle(t);
        // 유료를 골라 봐도 무료로 바로 돌아온다
        await _tap(t, find.text('지금 바로 공개').first);
        expect(find.text('무료 예약으로 돌아가기').hitTestable(), findsOneWidget);
        await shot(t, '27-유료-골라-봄_$n');
        await t.tap(find.text('무료 예약으로 돌아가기'));
        await settle(t);
        await t.tap(find.text('무료 공개 예약하기'));
        await settle(t);
        t.takeException(); // 시험에는 Firebase가 없다

        expect(_post!.url.path, endsWith('/post_job/dated'));
        expect(jsonDecode(_field('posting_dates')!), [dayAfter(15), dayAfter(17)]);
        expect(_field('attendance_rule'), 'any');
        expect((_field('start_date'), _field('end_date')), (dayAfter(15), dayAfter(17)));
        expect((_field('start_time'), _field('end_time'), _field('headcount_per_day')), ('22:00', '06:00', '2'));
        expect(_k('하루만도 지원할 수 있어요'), findsOneWidget); // 완료 화면에도 조건
        await shot(t, '28-예약-완료_$n');
      }, width: w, height: h, scale: sc, prefs: _prefs({}));
    });

    testWidgets('매주 반복: 기간을 대신 정하지 않고, 유한은 날짜들로 계속은 장기로 $n', (t) async {
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await _tap(t, find.text('매주 반복'));
        await _tap(t, find.text('토'));
        expect(find.text('기간을 선택하세요'), findsOneWidget);
        expect(_k('반복 기간을 직접 정해 주세요'), findsOneWidget);
        await shot(t, '30-반복-기간-미정_$n');
        await _tap(t, find.text('기간을 선택하세요'));
        await _tap(t, find.text('3주'));
        expect(_k('매주 토 · 3주 · 총 3일'), findsOneWidget);
        expect(find.text('하루만 지원해도 되나요?'), findsOneWidget);
        await shot(t, '31-반복-3주_$n');
        await _tap(t, find.text('3주'));
        await _tap(t, find.text('계속 · 종료일 없음'));
        expect(find.text('하루만 지원해도 되나요?'), findsNothing);
        await _tap(t, find.text('시간 협의'));
        await _tap(t, find.text('급여 정하기'));
        expect(find.text('월급'), findsOneWidget);
        await t.enterText(find.byType(TextField).first, '10500');
        await settle(t);
        expect(_on(t, '상세 내용 입력하기'), isFalse); // 계속 근무는 곧 바뀔 최저시급까지
        await t.enterText(find.byType(TextField).first, '12000');
        await settle(t);
        await t.tap(find.text('상세 내용 입력하기'));
        await settle(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await t.tap(find.text('무료 공개 예약하기'));
        await settle(t);
        t.takeException();
        expect(_post!.url.path, endsWith('/post_job')); // 기존 등록 그대로
        expect((_field('posting_dates'), _field('attendance_rule'), _field('weekdays')), (null, null, '토'));
        expect(_calls.where((c) => c.contains('posting-dates')), isEmpty);
      }, width: w, height: h, scale: sc, prefs: _prefs({}));
    });

    testWidgets('여러 날을 못 받는 서버면 공개 방법 전에 막고 내용은 남긴다 $n', (t) async {
      _dated = false;
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        expect(find.textContaining('여러 날 공고를 지금은'), findsOneWidget);
        expect(find.text('언제 공개할까요?'), findsNothing);
        await shot(t, '33-여러-날-미지원_$n');
        expect((await _draftNow())['dates'], [dayAfter(15), dayAfter(17)]);
        expect(_post, isNull);
      }, width: w, height: h, scale: sc, prefs: _full());
      // 하루 공고는 물어보지도 않고 예전처럼
      _calls.clear();
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await t.tap(find.text('무료 공개 예약하기'));
        await settle(t);
        t.takeException();
        expect(_post!.url.path, endsWith('/post_job'));
        expect((_field('posting_dates'), _field('start_date'), _field('end_date')), (null, dayAfter(15), dayAfter(15)));
        expect(_calls.where((c) => c.contains('posting-dates')), isEmpty);
      }, width: w, height: h, scale: sc, prefs: _full({'dates': [dayAfter(15)], 'rule': null}));
    });

    testWidgets('매주 반복: 공휴일을 빼면 총 일수와 보내는 날짜에서 함께 빠지고, 임시 저장에 남는다 $n', (t) async {
      // 평일 12주 — 어느 날 돌려도 되게 기대값은 같은 계산으로 만든다
      final start = DateTime.parse(dayAfter(15));
      final all = repeatDates(start, 12, ['월', '화', '수', '목', '금']);
      final work = [for (final d in all) if (!isHoliday(d)) d];
      final off = all.length - work.length;
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        expect(_k('매주 월~금 · 12주 · 총 ${all.length}일'), findsOneWidget);
        await shot(t, '05-반복_$n');
        if (off == 0) return expect(_kk('은 쉬어요'), findsNothing);
        await _tap(t, _kk('공휴일 $off일은 쉬어요'));
        expect(_k('매주 월~금 · 12주 · 총 ${work.length}일'), findsOneWidget);
        await shot(t, '05-공휴일-제외_$n');
        await t.pump(const Duration(seconds: 1));
        expect((await _draftNow())['skipHolidays'], true);
        for (final b in ['급여 정하기', '상세 내용 입력하기', '공개 방법 선택하기']) {
          await _tap(t, find.text(b));
        }
        expect(_kk('총 ${work.length}일'), findsOneWidget);
        await t.tap(find.text('무료 공개 예약하기'));
        await settle(t);
        t.takeException();
        expect(jsonDecode(_field('posting_dates')!), [for (final d in work) toYmd(d)]);
      }, width: w, height: h, scale: sc, prefs: _full({
        'q': 2, 'mode': 'repeat', 'dates': <String>[], 'repeatStart': dayAfter(15), 'repeatWeeks': 12, 'weekdays': ['월', '화', '수', '목', '금'],
      }));
    });

    testWidgets('공고 확인에서 고치면 공개 방법으로 돌아오고, 뒤로 가면 고치기 전 그대로다 $n', (t) async {
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        Future<void> editPay() async {
          await _tap(t, find.text('공고 확인 ›'));
          await _tap(t, _k('시급 13,000원'));
          expect(find.text('4 / 5'), findsOneWidget);
          await t.enterText(find.byType(TextField).first, '15000');
          await settle(t);
        }

        await editPay();
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        expect(find.text('언제 공개할까요?'), findsOneWidget);
        expect(_kk('시급 13,000원'), findsOneWidget);
        await editPay();
        await t.tap(find.text('수정 마치고 돌아가기'));
        await settle(t);
        expect(find.text('언제 공개할까요?'), findsOneWidget);
        expect(_kk('시급 15,000원'), findsOneWidget);
        // 상세에서 인원만 바꾸면 상세로 돌아온다
        await t.tap(find.byTooltip('이전 단계'));
        await settle(t);
        await _tap(t, find.text('2명 변경 ›'));
        await _tap(t, find.byTooltip('한 명 늘리기'));
        await t.tap(find.text('수정 마치고 돌아가기'));
        await settle(t);
        expect(find.text('5 / 5'), findsOneWidget);
        expect(find.text('3명 변경 ›'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _full());
    });

    testWidgets('별도 페이지 지원은 주소가 있어야 공개 방법(결제)으로 간다 $n', (t) async {
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await _tap(t, find.descendant(of: find.widgetWithText(PostToggle, keepWords('별도 페이지로 지원 받기')), matching: find.byType(Switch)));
        expect(_on(t, '공개 방법 선택하기'), isFalse);
        await t.enterText(find.widgetWithText(TextField, 'https://example.com/apply'), 'example.com/apply');
        await settle(t);
        expect(_on(t, '공개 방법 선택하기'), isTrue);
      }, width: w, height: h, scale: sc, prefs: _full());
    });

    testWidgets('예전 임시저장: 기간은 날짜들로 펴고, 새로 정할 지원 조건에서 시작한다 $n', (t) async {
      final old = {
        'userId': ++_user, 'userType': 'client', 'accessToken': 'mock',
        'post_job_draft_v1': jsonEncode({
          'q': 5, 'title': '팝업 방문객 안내', 'category': '행사스태프', 'majorCat': '이벤트·행사', 'location': '서울 송파구 올림픽로 300',
          'locationCity': '서울 송파구', 'lat': 37.51, 'lng': 127.1, 'isShortTerm': true, 'startDate': dayAfter(-1), 'endDate': dayAfter(2),
          'startTime': '09:00', 'endTime': '18:00', 'payType': '시급', 'pay': 15000, 'headcount': 2,
        }),
      };
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        expect(find.text('3 / 5'), findsOneWidget);
        final days = [for (var i = 0; i <= 2; i++) shortDay(DateTime.parse(dayAfter(i)))]; // 지난 날은 빠진다
        expect(find.text(days.join(', ')), findsOneWidget);
        await _tap(t, find.byKey(ValueKey('day-${dayAfter(0)}'))); // 오늘 근무가 이미 끝난 시각에 돌려도 같은 결과로
        expect(_k('하루만 지원해도 되는지 선택해 주세요'), findsOneWidget);
        await _tap(t, find.text('모든 날 필수'));
        await _tap(t, find.text('급여 정하기'));
        await _tap(t, find.text('상세 내용 입력하기'));
        await _tap(t, find.text('공개 방법 선택하기'));
        await _tap(t, find.text('공고 확인 ›'));
        expect(_k('모든 날 가능해야 해요'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: old);
    });

    testWidgets('완료 화면에서 예약을 취소하면 확인한 뒤 공고를 지운다 $n', (t) async {
      await runScreen(t, _form, _reply, () async {
        await _open(t);
        await t.tap(find.text('공개 방법 선택하기'));
        await settle(t);
        await t.tap(find.text('무료 공개 예약하기'));
        await settle(t);
        t.takeException();
        await _tap(t, find.text('예약 취소'));
        expect(_calls.where((c) => c.startsWith('DELETE')), isEmpty);
        await t.tap(find.text('예약 취소').last);
        await settle(t);
        expect(_calls.where((c) => c.startsWith('DELETE')), hasLength(1));
        expect(find.text('사장님 홈'), findsOneWidget);
      }, width: w, height: h, scale: sc, prefs: _full(), routes: {'/client_main': (_) => const Scaffold(body: Text('사장님 홈'))});
    });
  }
}
