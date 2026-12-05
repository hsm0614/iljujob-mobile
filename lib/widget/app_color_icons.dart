import 'package:flutter/material.dart';

import '../config/app_theme.dart';

// 토스형 색 아이콘 (#719, 대표 12-02 승인 시안 A): 연한 원 + 진한 아이콘 두 겹.
// 회색 외곽선 아이콘 대신 줄마다 색 — flutter_svg 없이 Material 아이콘으로.
// 12-05 교차 검토 #12: 줄마다 다른 색이면 빨강(신고·선물)이 장식처럼 읽힌다 → 일반 메뉴는 중립색,
// 색은 뜻이 있는 것만(즉시 게시·AI 파랑, 긴급 빨강, 구독 노랑, 돈 초록, 관심 하트).
const _red = Color(0xFFF04452);
const _amber = Color(0xFFE09B00);
const _green = Color(0xFF15C47E);

class AppColorIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const AppColorIcon(this.icon, this.color, {super.key, this.size = 28});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
    child: Icon(icon, size: size * 0.6, color: color),
  );

  // 사장님 마이
  static const instant = AppColorIcon(Icons.bolt_rounded, AppColors.primary);
  static const urgent = AppColorIcon(Icons.notifications_active_rounded, _red);
  static const aiManager = AppColorIcon(Icons.auto_awesome_rounded, AppColors.primary);
  static const labor = AppColorIcon(Icons.balance_rounded, AppColors.textBody);
  static const subscribe = AppColorIcon(Icons.workspace_premium_rounded, _amber);
  static const referral = AppColorIcon(Icons.card_giftcard_rounded, AppColors.textBody);
  static const notice = AppColorIcon(Icons.notifications_rounded, AppColors.textBody);
  static const support = AppColorIcon(Icons.headset_mic_rounded, AppColors.textBody);
  static const announce = AppColorIcon(Icons.campaign_rounded, AppColors.textBody);
  static const event = AppColorIcon(Icons.celebration_rounded, AppColors.textBody);
  static const report = AppColorIcon(Icons.flag_rounded, AppColors.textBody);
  static const block = AppColorIcon(Icons.block_rounded, AppColors.textBody);
  static const terms = AppColorIcon(Icons.description_rounded, AppColors.textBody);

  // 공고 관리 시트
  static const applicants = AppColorIcon(Icons.people_alt_rounded, AppColors.primary);
  static const edit = AppColorIcon(Icons.edit_rounded, AppColors.textBody);
  static const detail = AppColorIcon(Icons.article_rounded, AppColors.textBody);
  static const regulars = AppColorIcon(Icons.replay_rounded, AppColors.textBody);
  static const share = AppColorIcon(Icons.ios_share_rounded, AppColors.textBody);
  static const rescue = AppColorIcon(Icons.auto_fix_high_rounded, AppColors.primary);
  static const aiReply = AppColorIcon(Icons.smart_toy_rounded, AppColors.primary);
  static const recommend = AppColorIcon(Icons.person_search_rounded, AppColors.primary);
  static const insight = AppColorIcon(Icons.bar_chart_rounded, AppColors.textBody);
  static const wage = AppColorIcon(Icons.payments_rounded, _green);

  static const store = AppColorIcon(Icons.storefront_rounded, AppColors.textBody, size: 48);

  // 알바생 마이
  static const person = AppColorIcon(Icons.person_rounded, AppColors.primary, size: 48);
  static const photo = AppColorIcon(Icons.photo_camera_rounded, AppColors.primary);
  static const trust = AppColorIcon(Icons.verified_user_rounded, AppColors.primary);
  static const bookmark = AppColorIcon(Icons.favorite_rounded, _red);

  // 이용권 구매·구독 관리
  static const instant7 = AppColorIcon(Icons.bolt_rounded, Color(0xFF2B4C7E));
  static const crown = AppColorIcon(Icons.workspace_premium_rounded, _amber, size: 44);
  static const calendar = AppColorIcon(Icons.event_rounded, AppColors.textBody);
  static const clock = AppColorIcon(Icons.schedule_rounded, AppColors.textBody);
  static const appStore = AppColorIcon(Icons.storefront_rounded, AppColors.textBody);
  static const restore = AppColorIcon(Icons.sync_rounded, AppColors.textBody);
  static const mail = AppColorIcon(Icons.mail_rounded, AppColors.textBody);
  static const info = AppColorIcon(Icons.info_rounded, AppColors.textSecondary);
  static const done = AppColorIcon(Icons.check_circle_rounded, AppColors.primary);
}
