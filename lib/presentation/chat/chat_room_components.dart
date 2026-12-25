// lib/presentation/chat/chat_room_components.dart
//
// ChatRoomScreen에서 사용하는 독립 위젯 컴포넌트 모음.
// - CancelApplicationDialog   : 지원 취소 확인 다이얼로그
// - ChatImageBubble           : 채팅 이미지 버블 (Hero 전환 포함)
// - AlbailjuChatAppBarTitle   : 앱바 타이틀 (상태 칩 + 이름 + 공고명)
// - AriChatBand               : 아리가 먼저 묻는 동안 방 맨 위 띠

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:iljujob/presentation/chat/chat_image_screen.dart';
import '../../config/app_theme.dart';
import '../../widget/app_motion.dart';
import '../../widget/app_ui.dart' show Iljui, keepWords;
import '../../utils/chat_stage.dart' show ChatStage;

// ─────────────────────────────────────────────
// 채팅 이미지 버블
// ─────────────────────────────────────────────

class ChatImageBubble extends StatelessWidget {
  final String imageUrl;
  final String heroTag;
  final String? localPath;

  const ChatImageBubble({
    this.localPath,
    super.key,
    required this.imageUrl,
    required this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    if (localPath case final p?) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(
          File(p), width: 200, height: 200, cacheWidth: 600, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            width: 200, height: 200, alignment: Alignment.center, color: AppColors.border,
            child: const Icon(Icons.broken_image),
          ),
        ),
      );
    }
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
  /// 사장님에게만: 이름 옆 작은 상태 칩(대화 중·제안 보냄·근무 확정…) — 공고 줄 단계 바 대신(12-16 시안)
  final ChatStage? stage;

  const AlbailjuChatAppBarTitle({
    super.key,
    required this.name,
    required this.userType,
    required this.status,
    required this.jobTitle,
    this.summary,
    this.stage,
  });

  @override
  Widget build(BuildContext context) {
    // 평소엔 이름만, 차단일 때만 한 줄. 대기·취소는 공고 줄·취소 띠가 이미 말한다(12-06 대표 "난잡해" — 같은 말 4번)
    final String? note = status == 'blocked' ? '차단된 채팅' : null;

    // 좁은 폭에서는 칩이 상대 이름을 밀어냈다('답장 5시간째' 320, 12-25) — 이름은 온전히, 상태는 아랫줄에
    final narrow = MediaQuery.sizeOf(context).width < 360;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h3.copyWith(fontSize: AppFontSize.buttonLg),
              ),
            ),
            if (stage case final st? when !narrow) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: st.color == AppColors.textSecondary ? AppColors.bgMuted : st.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  st.label,
                  maxLines: 1,
                  style: AppTextStyles.caption.copyWith(color: st.color, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
        if (note != null)
          Text(
            note,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          )
        else if (stage case final st? when narrow)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(st.label, maxLines: 1, style: AppTextStyles.caption.copyWith(color: st.color, fontWeight: FontWeight.w700)),
              if (summary != null)
                Flexible(
                  child: Text(
                    ' · $summary', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(color: AppColors.textBody),
                  ),
                ),
            ],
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
  const AriChatBand({super.key, required this.isClient});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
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
                  ? '아리가 먼저 물어봐요 · 사장님이 답하면 아리는 멈춰요'
                  : '사장님이 이 답을 보고 골라요 · 두 가지만 답하면 돼요'),
              style: AppTextStyles.caption.copyWith(
                fontSize: AppFontSize.meta,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
