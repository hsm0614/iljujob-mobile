import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_ask_service.dart';
import '../../widget/app_ui.dart';
import 'ari_ask_sheet.dart';

/// 아리가 챙길 일이 새로 생기면 채팅 탭 위에 5초 떴다 사라지는 작은 말풍선(12-11 대표 "채팅탭처럼 좀 작게") — 그 뒤엔 빨간 숫자만 남는다.
/// 홈의 파란 아리 버튼·아리 상자는 없앴다. 홈에서만, 하루 한 번(12-11 저녁 대표 "있어도 좋긴 할 것 같은데" — 난잡하지 않게). 메인 화면 body의 Stack 맨 위에 얹는다(채팅 탭은 다섯 칸 중 넷째라 꼬리가 70%).
class AriTodoBubble extends StatefulWidget {
  final bool worker;
  final bool Function(String route, Map<String, dynamic> args)? onOpen;
  const AriTodoBubble({super.key, this.worker = false, this.onOpen});

  static const _shownFor = Duration(seconds: 5);
  static const _dayKey = 'ari_bubble_day';

  @override
  State<AriTodoBubble> createState() => _AriTodoBubbleState();
}

class _AriTodoBubbleState extends State<AriTodoBubble> {
  Timer? _timer;
  String? _text;

  @override
  void initState() {
    super.initState();
    AriAskService.todoCount.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    AriAskService.todoCount.removeListener(_check);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    final todos = AriAskService.todos;
    if (AriAskService.todoCount.value == 0 || todos.isEmpty) return setState(() => _text = null);
    final today = DateTime.now().toString().substring(0, 10);
    if (p.getString(AriTodoBubble._dayKey) == today) return;
    p.setString(AriTodoBubble._dayKey, today);
    setState(() => _text = todos.first['text'] as String?);
    _timer?.cancel();
    _timer = Timer(AriTodoBubble._shownFor, () => mounted ? setState(() => _text = null) : null);
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) return const SizedBox.shrink();
    return Semantics(
      button: true,
      liveRegion: true,
      label: '아리가 알려요. $text',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          setState(() => _text = null);
          showAriAskSheet(context, worker: widget.worker, onOpen: widget.onOpen);
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // 꼬리
            const Positioned(
              bottom: -6,
              left: 0,
              right: 0,
              child: Align(alignment: Alignment(0.42, 0), child: _Tail()),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              decoration: BoxDecoration(
                color: AppColors.bgCard,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.border),
                boxShadow: AppShadows.cardElevated,
              ),
              child: Row(
                children: [
                  const Iljui(size: 30, mood: IljuiMood.happy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tail extends StatelessWidget {
  const _Tail();

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: 0.785,
    child: Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: AppColors.bgCard, border: Border.all(color: AppColors.border)),
    ),
  );
}
