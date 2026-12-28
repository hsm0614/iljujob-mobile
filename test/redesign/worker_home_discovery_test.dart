// 단어별 검색과 정렬이 첫 홈에 실제로 적용되는지 화면에 나온 공고로 검사한다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/worker_screen/home_main_screen.dart';
import 'package:iljujob/widget/job_list_tile.dart';

import 'support.dart';

const _worker = {
  'userId': 8,
  'userType': 'worker',
  'accessToken': 'mock',
  'worker_first_home_nearby': true,
  'gender_hint_dismissed': true,
  'work_location': '{"lat":37.51,"lng":127.1,"label":"잠실동"}',
};

Map<String, dynamic> _post(
  int id,
  String title,
  String company,
  String category,
  double offset,
  int rate,
) => {
  'id': id,
  'client_id': id + 50,
  'title': title,
  'company': company,
  'category': category,
  'location': '서울 송파구 잠실동',
  'lat': 37.51 + offset,
  'lng': 127.1,
  'pay_type': '시급',
  'pay': rate.toString(),
  'start_time': '10:00',
  'end_time': '17:00',
  'created_at':
      DateTime.now().toUtc().subtract(Duration(hours: id)).toIso8601String(),
  'status': 'active',
};

List<Map<String, dynamic>> _posts() => [
  {
    ..._post(1, '팝업 입장 안내', '모아기획', '행사 안내', .0072, 15000),
    'start_date': dayAfter(2),
    'end_date': dayAfter(2),
    'is_same_day_pay': 1,
  },
  {..._post(2, '포장과 진열', '오후의 빵집', '카페', .0108, 13500), 'weekdays': '토'},
  {
    ..._post(3, '전시회 티켓 확인', '온스튜디오', '행사 안내', .0162, 14000),
    'weekdays': '협의: 날짜 협의',
    'locations': [
      {'address': '서울 강남구 삼성동', 'lat': 37.51, 'lng': 127.14},
    ],
  },
  {
    ..._post(4, '홀 서빙', '호수식당', '음식점', .0207, 13000),
    'start_date': dayAfter(3),
    'end_date': dayAfter(5),
  },
];

Future<void> _home(
  WidgetTester t,
  Future<void> Function() check, {
  bool compact = false,
}) async {
  final rows = _posts();
  var availabilityWrites = 0;
  await runScreen(
    t,
    () => const HomeMainScreen(),
    (request) {
      final path = request.url.path;
      if (path.endsWith('/worker/profile')) return {'desired_work': '카페·바리스타'};
      if (path.endsWith('/me')) return {'success': true, 'assignments': []};
      if (path.endsWith('/job/jobs')) return rows;
      if (path.endsWith('/bookmark/list')) return [];
      if (path.endsWith('/available-today') && request.method != 'GET') {
        availabilityWrites++;
      }
      return null;
    },
    check,
    prefs: _worker,
    width: compact ? 320 : 390,
    height: compact ? 640 : 844,
    scale: compact ? 1.3 : 1,
  );
  expect(availabilityWrites, 0, reason: '공고를 찾는 동안 오늘 근무 가능 상태는 바꾸지 않는다');
}

List<String> _titles(WidgetTester t) =>
    t
        .widgetList<JobListTile>(find.byType(JobListTile))
        .map((x) => x.title)
        .toList();

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder.first);
  await settle(t);
  await t.tap(finder.first);
  await settle(t);
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('첫 목록부터 희망 업종이 반영되고 직접 고른 급여순이 우선한다', (t) async {
    await _home(t, () async {
      expect(_titles(t).first, '포장과 진열');
      await _tap(t, find.text('추천순'));
      await _tap(t, find.textContaining('급여 높은 순'));
      expect(_titles(t).take(3), ['팝업 입장 안내', '전시회 티켓 확인', '포장과 진열']);
    });
  });

  testWidgets('업체명과 추가 주소도 검색하고 단어는 모두 맞아야 한다', (t) async {
    await _home(t, () async {
      Future<void> query(String text, List<String> expected) async {
        await _tap(t, find.byIcon(Icons.search_rounded));
        await t.enterText(find.byType(EditableText).first, text);
        await settle(t);
        if (expected.isEmpty) {
          expect(find.text('검색 결과 0개'), findsOneWidget);
          await _tap(t, find.text('취소'));
          return;
        }
        await _tap(t, find.text('공고 ${expected.length}개 보기'));
        expect(_titles(t), expected, reason: text);
      }

      await query('잠실  행사', ['팝업 입장 안내', '전시회 티켓 확인']);
      await query('행사 삼성동', ['전시회 티켓 확인']);
      await query('오후의 빵집', ['포장과 진열']);
      await query('빵집 행사', []);
    });
  });

  testWidgets('시급과 업종을 적용한 뒤 검색에서 당일지급만 풀 수 있다', (t) async {
    await _home(t, () async {
      await _tap(t, find.text('필터'));
      await _tap(t, find.text('14,000원 이상'));
      await _tap(t, find.text('행사 안내').last);
      await _tap(t, find.text('공고 2개 보기'));
      expect(_titles(t), ['팝업 입장 안내', '전시회 티켓 확인']);
      await _tap(t, find.text('당일지급'));
      expect(_titles(t), ['팝업 입장 안내']);
      await _tap(t, find.byIcon(Icons.search_rounded));
      await t.enterText(find.byType(EditableText), '전시회');
      await settle(t);
      await _tap(t, find.text('당일지급 해제'));
      expect(_titles(t), ['전시회 티켓 확인']);
      await _tap(t, find.byTooltip('검색어 지우기'));
      expect(_titles(t), ['팝업 입장 안내', '전시회 티켓 확인']);
    });
  });

  testWidgets('작은 화면 첫 줄에서 근무일·당일지급·필터를 바로 누를 수 있다', (t) async {
    await _home(t, () async {
      for (final label in ['근무일', '당일지급', '필터']) {
        expect(find.text(label).hitTestable(), findsWidgets);
      }
      await _tap(t, find.text('근무일'));
      await _tap(t, find.textContaining('하루만'));
      expect(_titles(t), ['팝업 입장 안내']);
    }, compact: true);
  });
}
