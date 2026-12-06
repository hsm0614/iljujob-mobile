// lib/presentation/chat/chat_room_components.dart
//
// ChatRoomScreen에서 사용하는 독립 위젯 컴포넌트 모음.
// - CancelApplicationDialog   : 지원 취소 확인 다이얼로그
// - ChatImageBubble           : 채팅 이미지 버블 (Hero 전환 포함)
// - AlbailjuChatAppBarTitle   : 앱바 타이틀 (상태 칩 + 이름 + 공고명)
// - AriChatBand               : 아리가 응대 중일 때 방 맨 위 띠

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:iljujob/presentation/chat/chat_image_screen.dart';
import '../../config/app_theme.dart';
import '../../widget/app_motion.dart';
import '../../widget/app_ui.dart' show Iljui, keepWords;

// ─────────────────────────────────────────────
// 지원 취소 확인 다이얼로그
// ─────────────────────────────────────────────

class CancelApplicationDialog extends StatelessWidget {
  const CancelApplicationDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 아이콘 + 타이틀
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFE4E4),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_rounded,
                    color: AppColors.error,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '지원 취소하시겠어요?',
                        style: TextStyle(
                          fontSize: AppFontSize.buttonLg,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '이 공고에 대한 지원이 취소되며,\n'
                        '다시 지원하려면 새로 지원해야 할 수 있어요.',
                        style: TextStyle(
                          fontSize: AppFontSize.body2,
                          height: 1.4,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 서브 설명 박스
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.bgPage,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 16, color: AppColors.textTertiary),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '취소 이후에는 채팅만 남고,\n'
                      '해당 공고와의 매칭은 해제됩니다.',
                      style: TextStyle(
                        fontSize: AppFontSize.meta,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 버튼 2개
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text(
                      '네, 지원을 취소할게요'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text(
                      '그냥 둘게요',
                      style: TextStyle(
                        fontSize: AppFontSize.button,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 채팅 이미지 버블
// ─────────────────────────────────────────────

class ChatImageBubble extends StatelessWidget {
  final String imageUrl;
  final String heroTag;

  const ChatImageBubble({
    super.key,
    required this.imageUrl,
    required this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatImageScreen(
              imageUrl: imageUrl,
              heroTag: heroTag,
            ),
          ),
        );
      },
      child: Hero(
        tag: heroTag,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: imageUrl,
            width: 200,
            height: 200,
            memCacheWidth: 600, // 200pt × 3배 화면. 채팅방 사진을 원본 크기로 디코드하고 있었다
            fit: BoxFit.cover,
            placeholder: (_, __) => const AppShimmer(width: 200, height: 200),
            errorWidget: (_, __, ___) => Container(
              width: 200,
              height: 200,
              alignment: Alignment.center,
              color: AppColors.border,
              child: const Icon(Icons.broken_image),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 앱바 타이틀
// ─────────────────────────────────────────────

class AlbailjuChatAppBarTitle extends StatelessWidget {
  final String name;
  final String userType;
  final String status;
  final String jobTitle;
  /// 사장님에게만: 'A등급 · 출근 5번 · 프로필 보기' (시안 BQvB3zzVYLBcMNbGP6Kznk 5번)
  final String? summary;

  const AlbailjuChatAppBarTitle({
    super.key,
    required this.name,
    required this.userType,
    required this.status,
    required this.jobTitle,
    this.summary,
  });

  @override
  Widget build(BuildContext context) {
    final bool isPending = status == 'pending';
    final bool isBlocked = status == 'blocked';
    final bool isCancelled = status == 'cancelled' || status == 'canceled';

    // 2026-10: 거의 모든 방이 '채팅중'이라 초록 칩은 정보가 없었다 → 평소엔 이름만,
    // 대기·취소·차단처럼 메시지를 못 보낼 때만 한 줄. 공고 제목은 바로 아래 공고 줄과 중복이라 뺐다
    final String? note =
        isPending
            ? '수락 기다리는 중'
            : isCancelled
            ? '지원이 취소된 채팅'
            : isBlocked
            ? '차단된 채팅'
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.h3.copyWith(fontSize: AppFontSize.buttonLg),
        ),
        if (note != null)
          Text(
            note,
            style: AppTextStyles.caption.copyWith(
              color: isPending ? AppColors.badgeUrgent : AppColors.textSecondary,
            ),
          )
        else if (summary != null)
          Text(
            summary!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(color: AppColors.textBody),
          ),
      ],
    );
  }
}
// ─────────────────────────────────────────────
// 아리 응대 중 띠 — 아리 카드와 같은 연파랑(12-06 대표 "아리 채팅과 사장님·알바생 채팅이 구분이 안 돼")
// ─────────────────────────────────────────────

class AriChatBand extends StatelessWidget {
  final bool isClient;
  /// 사장님만: [멈추기]
  final VoidCallback? onStop;
  const AriChatBand({super.key, required this.isClient, this.onStop});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 40),
      padding: EdgeInsets.fromLTRB(16, 6, onStop == null ? 16 : 4, 6),
      decoration: const BoxDecoration(
        color: AppColors.primaryLight,
        border: Border(bottom: BorderSide(color: AppColors.primaryMid)),
      ),
      child: Row(
        children: [
          const Iljui(size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              keepWords(isClient
                  ? '아리가 대신 묻고 있어요 · 사장님이 쓰시면 아리는 멈춰요'
                  : '아리(자동 안내)가 먼저 몇 가지 여쭤봐요'),
              style: AppTextStyles.caption.copyWith(
                fontSize: AppFontSize.meta,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          if (onStop != null) TextButton(onPressed: onStop, child: const Text('멈추기')),
        ],
      ),
    );
  }
}
