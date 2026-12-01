import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';

/// 가입 직후 "알바일주를 어디서 알게 되셨어요?" 한 번 누르기(12-01 대표).
/// iPhone 설치는 애플이 사람 단위 출처를 주지 않아 자기신고로 메운다.
/// 키는 서버 lib/acquisition.js REFERRAL_SOURCES와 같다(utm_source 이름).
const _pendingKey = 'referral_ask_pending_v1';

const _sources = <(String, String)>[
  ('instagram', '인스타그램'),
  ('youtube', '유튜브'),
  ('threads', '스레드'),
  ('naver_blog', '네이버 블로그'),
  ('community', '네이버 카페·커뮤니티'),
  ('web_search', '네이버·구글 검색'),
  ('store_search', '앱스토어·플레이 검색'),
  ('friend', '지인 소개'),
  ('sms', '문자·알림톡'),
  ('offline', '현수막·전단'),
  ('owner_link', '사장님이 보낸 링크'), // 알바생만
  ('etc', '기타'),
];

/// 가입 완료 지점에서 부른다. 시트는 홈에 처음 도착했을 때 띄운다(가입 흐름을 막지 않게).
Future<void> markReferralAskPending() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingKey, true);
  } catch (_) {}
}

/// 홈에서 부른다. 가입 직후 한 번만. 띄웠으면 true(시트가 닫힐 때까지 기다린다).
Future<bool> maybeShowReferralAsk(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool(_pendingKey) ?? false)) return false;
  final role = prefs.getString('userType');
  if (role != 'worker' && role != 'client') return false;
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
  prefs.remove(_pendingKey); // 기다리지 않는다 — 아래 context 사용 전에 비동기 틈을 두지 않기 위해

  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bgCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
    ),
    builder: (ctx) => _ReferralAskBody(isWorker: role == 'worker'),
  );
  ScreenAnalyticsService.instance.logEvent(
    'referral_ask',
    params: {'answer': picked ?? 'skip'},
  );
  if (picked != null) {
    final path = role == 'worker' ? 'worker' : 'client';
    try {
      await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/$path/referral'),
        body: {'source': picked},
      );
    } catch (_) {} // 실패는 조용히 — 다시 묻지 않는다
  }
  return true;
}

class _ReferralAskBody extends StatelessWidget {
  final bool isWorker;
  const _ReferralAskBody({required this.isWorker});

  @override
  Widget build(BuildContext context) {
    final items = _sources.where((s) => isWorker || s.$1 != 'owner_link');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text('알바일주를 어디서 알게 되셨어요?', style: AppTextStyles.h2),
            const SizedBox(height: 6),
            Text(
              '하나만 눌러 주세요. 더 좋은 곳에 알바일주를 알리는 데 써요.',
              style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in items)
                  Material(
                    color: AppColors.bgMuted,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                      onTap: () => Navigator.pop(context, s.$1),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          s.$2,
                          style: AppTextStyles.body2.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  '건너뛰기',
                  style: AppTextStyles.body2.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
