import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../widget/app_kit.dart';
import '../../../widget/app_ui.dart';

/// 일할 기간 서버값 → 화면 글자 (이력서 화면과 같이 쓴다)
const resumePeriods = {'day': '하루만', 'week': '1주 이내', 'month': '1개월 이상'};
const _days = ['월', '화', '수', '목', '금', '토', '일'];

typedef ResumeQuestion = ({String key, String label, bool multi, Map<Object, String> options});

/// 사장님이 먼저 보는 4가지 — key는 프로필 저장 API의 칸 이름
final List<ResumeQuestion> resumeQuestions = [
  (key: 'available_days', label: '일할 수 있는 요일', multi: true, options: {for (final d in _days) d: d}),
  (key: 'desired_period', label: '원하는 기간', multi: false, options: resumePeriods),
  (key: 'has_experience', label: '비슷한 일 경험', multi: false, options: const {1: '해 봤어요', 0: '처음이에요'}),
  (key: 'health_cert', label: '보건증', multi: false, options: const {1: '있어요', 0: '없어요'}),
];

bool resumeBlank(Map<String, dynamic> p, String key) {
  final v = p[key];
  if (key == 'desired_period') return v == null || '$v'.trim().isEmpty;
  if (key != 'available_days') return v == null;
  return v == null || (v is List ? v.isEmpty : '$v'.trim().isEmpty);
}

/// 이력서를 사장님에게 공개했나. 값이 없으면 공개(서버 기본값과 같다)
bool resumeShared(Map<String, dynamic> p) => _flag(p['resume_consent']) != 0;

/// 사장님이 먼저 보는 4가지 중 하나라도 비었는가
bool quickResumeMissing(Map<String, dynamic> p) =>
    resumeQuestions.any((q) => resumeBlank(p, q.key));

/// 지원 직전 한 번. 비어 있는 게 없거나 프로필을 못 읽으면 시트 없이 true.
/// 시트를 그냥 닫으면 false(지원 취소). 저장이 실패해도 true — 지원은 막지 않는다.
/// [load]·[save]는 테스트용으로 바꿔 끼운다.
Future<bool> ensureQuickResume(
  BuildContext context, {
  Future<Map<String, dynamic>?> Function()? load,
  Future<void> Function(Map<String, dynamic> chosen)? save,
  VoidCallback? onShown,
  VoidCallback? onOptionsOpen,
}) async {
  final profile = await (load ?? loadResumeProfile)();
  if (profile == null || !resumeShared(profile) || !quickResumeMissing(profile) || !context.mounted) {
    return true;
  }
  onShown?.call();

  final days = <String>{
    for (final d
        in (profile['available_days'] is List
            ? profile['available_days'] as List
            : '${profile['available_days'] ?? ''}'.split(',')))
      if ('$d'.trim().isNotEmpty) '$d'.trim(),
  };
  String? period = profile['desired_period']?.toString();
  int? exp = _flag(profile['has_experience']);
  int? cert = _flag(profile['health_cert']);
  final (days0, period0, exp0, cert0) = ({...days}.join(), period, exp, cert);

  bool expanded = false;
  final ok = await showAppSheet(
    context,
    title: '지금 지원할까요?',
    message: '추가 정보를 입력하지 않아도 바로 지원할 수 있어요.',
    confirmLabel: '이대로 지원하기',
    child: StatefulBuilder(
      builder: (ctx, set) {
        Widget row(String title, List<Widget> chips) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.body1.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: chips),
            ],
          ),
        );
        if (!expanded) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('내 정보 추가하기 (선택)'),
              onPressed: () {
                set(() => expanded = true);
                onOptionsOpen?.call();
              },
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('선택한 내용은 지원할 때 내 프로필에도 저장돼요.'),
            if (resumeBlank(profile, 'available_days')) row('일할 수 있는 요일', [
              for (final d in _days)
                AppFilterPill(
                  d,
                  selected: days.contains(d),
                  onTap: () => set(
                    () => days.contains(d) ? days.remove(d) : days.add(d),
                  ),
                ),
            ]),
            if (resumeBlank(profile, 'desired_period')) row('얼마나 일하고 싶어요?', [
              for (final e in resumePeriods.entries)
                AppFilterPill(
                  e.value,
                  selected: period == e.key,
                  onTap: () => set(() => period = e.key),
                ),
            ]),
            if (resumeBlank(profile, 'has_experience')) row('비슷한 일 해 봤어요?', [
              AppFilterPill(
                '해 봤어요',
                selected: exp == 1,
                onTap: () => set(() => exp = 1),
              ),
              AppFilterPill(
                '처음이에요',
                selected: exp == 0,
                onTap: () => set(() => exp = 0),
              ),
            ]),
            if (resumeBlank(profile, 'health_cert')) row('보건증', [
              AppFilterPill(
                '있어요',
                selected: cert == 1,
                onTap: () => set(() => cert = 1),
              ),
              AppFilterPill(
                '없어요',
                selected: cert == 0,
                onTap: () => set(() => cert = 0),
              ),
            ]),
          ],
        );
      },
    ),
  );
  if (!ok) return false;

  // 새로 고른 것만 보낸다. 건드리지 않은 칸·이미 있던 값은 그대로 둔다
  final chosen = <String, dynamic>{
    if (days.isNotEmpty && days.join() != days0) 'available_days': _days.where(days.contains).join(','),
    if (period != null && period != period0) 'desired_period': period,
    if (exp != null && exp != exp0) 'has_experience': exp,
    if (cert != null && cert != cert0) 'health_cert': cert,
  };
  if (chosen.isNotEmpty) {
    try {
      await (save ?? saveQuickResume)(chosen);
    } catch (_) {} // 저장 실패가 지원을 막지 않는다
  }
  return true;
}

int? _flag(Object? v) => v == null ? null : ('$v' == '1' || v == true ? 1 : 0);

Future<Map<String, dynamic>?> loadResumeProfile() async {
  try {
    final res = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/worker/profile'),
    ).timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) return null;
    final raw = jsonDecode(res.body);
    return Map<String, dynamic>.from(
      raw is Map && raw['data'] is Map ? raw['data'] as Map : raw as Map,
    );
  } catch (_) {
    return null;
  }
}

Future<void> saveQuickResume(Map<String, dynamic> chosen) async {
  final id = (await SharedPreferences.getInstance()).getInt('userId');
  if (id == null) return;
  await AuthenticatedHttpClient.postJson(
    Uri.parse('$baseUrl/api/worker/update-profile'),
    body: {'workerId': id, 'id': id, ...chosen},
  ).timeout(const Duration(seconds: 5)); // 저장이 늦어도 지원은 나간다
}
