import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/screens/client_screen/client_profile_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/worker_profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 12-06 상대 프로필 보기: 성별 없음 · 빈 프로필 · 열린 곳별 버튼 · 가게 새 칸이 null이면 그 칸만 숨김
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'accessToken': 't'}));

  const fullWorker = {
    'name': '김민지', 'birth_year': 2002, 'gender': '여', 'resume_consent': 1,
    'introduction': '주말 낮에 일할 수 있어요.', 'desired_work': '서빙,카페', 'available_days': '토,일',
    'available_times': '오후 12~6시', 'strengths': '꼼꼼해요', 'completed_count': 3, 'eval_good': 2,
  };
  const emptyWorker = {'name': '박서준', 'birth_year': 2000, 'gender': '남', 'resume_consent': 1, 'completed_count': 0, 'eval_good': 0};

  Future<void> show(WidgetTester t, Widget screen, Map<String, Object?> data) async {
    await http.runWithClient(() async {
      await t.pumpWidget(KeyedSubtree(key: UniqueKey(), child: MaterialApp(theme: AppTheme.theme, home: screen)));
      await t.pump();
      await t.pump();
    }, () => MockClient((r) async {
      final p = r.url.path;
      final body = p.endsWith('/profile') || p.endsWith('public-profile')
          ? data
          : p.endsWith('activity-score')
              ? {'total_score': 72}
              : p.contains('user-block')
                  ? {'isBlocked': false}
                  : [];
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    await t.pumpAndSettle();
  }

  group('알바생 프로필', () {
    testWidgets('성별이 안 보이고 나이는 더 보기 안에만', (t) async {
      await show(t, const WorkerProfileScreen(workerId: 1), fullWorker);
      expect(find.textContaining('여'), findsNothing);
      expect(find.textContaining('남'), findsNothing);
      expect(find.text('24세'), findsNothing);
      await t.tap(find.text('더 보기'));
      await t.pumpAndSettle();
      expect(find.text('24세'), findsOneWidget);
      expect(find.text('프로필 80% 채웠어요'), findsOneWidget);
    });

    testWidgets('빈 프로필: 안내 한 줄, 완성도 0%, 소개·칩 없음', (t) async {
      await show(t, const WorkerProfileScreen(workerId: 2), emptyWorker);
      expect(find.text('박서준'), findsOneWidget);
      expect(find.text('알바일주 첫 근무 전이에요'), findsOneWidget);
      expect(find.text('프로필 0% 채웠어요'), findsOneWidget);
      expect(find.textContaining('채팅에서 물어보세요'), findsOneWidget);
      expect(find.textContaining('남'), findsNothing);
    });

    testWidgets('버튼: 채팅에서 열면 없음 · 지원자면 이 사람 쓸게요 · 주변이면 채팅하기', (t) async {
      await show(t, const WorkerProfileScreen(workerId: 1), fullWorker);
      expect(find.byType(ElevatedButton), findsNothing);

      var hired = 0;
      await show(t, WorkerProfileScreen(workerId: 1, onHire: () => hired++), fullWorker);
      expect(find.text('채팅하기'), findsNothing);
      await t.tap(find.text('이 사람 쓸게요'));
      expect(hired, 1);

      var chat = 0;
      await show(t, WorkerProfileScreen(workerId: 1, onChat: () => chat++), fullWorker);
      expect(find.text('이 사람 쓸게요'), findsNothing);
      await t.tap(find.text('채팅하기'));
      expect(chat, 1);
    });
  });

  group('가게 정보', () {
    const base = {'company_name': '바다식당', 'is_certified_company': 1, 'job_count': 14, 'hire_count': 9, 'manager_name': '김**'};

    testWidgets('새 칸이 없거나 null이어도 깨지지 않고 그 칸만 숨는다', (t) async {
      await show(t, ClientProfileScreen(clientId: 1, onChat: () {}), {...base, 'openJobsCount': null, 'area': null, 'categories': null, 'reviewSummary': null});
      expect(find.text('가게 정보'), findsOneWidget);
      expect(find.text('위치'), findsNothing);
      expect(find.text('하는 일'), findsNothing);
      expect(find.text('모집 중'), findsNothing);
      expect(find.textContaining('알바생 후기'), findsNothing);
      expect(find.text('알바일주에서 알바생 9명을 뽑았어요'), findsOneWidget);
      expect(find.text('채팅하기'), findsOneWidget);
    });

    testWidgets('모집 중 공고 1개면 공고 보기 · 2개 이상이면 N개 보기 · 없으면 채팅하기 · 채팅에서 열면 없음', (t) async {
      var v = 0;
      final open = {...base, 'openJobsCount': 1, 'area': '부산 해운대구', 'categories': ['서빙']};
      await show(t, ClientProfileScreen(clientId: 1, onViewJobs: () => v++, onChat: () {}), open);
      expect(find.text('부산 해운대구'), findsOneWidget);
      expect(find.text('채팅하기'), findsNothing);
      await t.tap(find.text('공고 보기'));
      expect(v, 1);

      await show(t, ClientProfileScreen(clientId: 1, onViewJobs: () {}, onChat: () {}), {...open, 'openJobsCount': 2});
      expect(find.text('모집 중 공고 2개 보기'), findsOneWidget);

      await show(t, ClientProfileScreen(clientId: 1, onViewJobs: () {}, onChat: () {}), {...open, 'openJobsCount': 0});
      expect(find.text('지금은 없어요'), findsOneWidget);
      expect(find.text('채팅하기'), findsOneWidget);

      await show(t, const ClientProfileScreen(clientId: 1), open);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('후기가 있으면 많이 나온 말과 최근 후기를 보인다', (t) async {
      await show(t, const ClientProfileScreen(clientId: 1), {
        ...base,
        'hiredCount': 0,
        'reviewSummary': {
          'count': 3,
          'topTags': [{'tag': '친절했어요', 'count': 3}],
          'recent': [{'text': '설명이 자세했어요', 'date': '2026-11-20', 'jobTitle': '홀서빙', 'workerName': '윤○○'}],
        },
      });
      expect(find.text('알바일주에서 처음 사람을 구해요'), findsOneWidget);
      expect(find.text('알바생 후기 3'), findsOneWidget);
      expect(find.text('친절했어요 3'), findsOneWidget);
      expect(find.text('윤○○ · 홀서빙 · 11월'), findsOneWidget);
      expect(find.text('설명이 자세했어요'), findsOneWidget);
    });
  });
}
