import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../data/services/screen_analytics_service.dart';

/// 홈 맨 위 '새로 생겼어요' 카드 (#576) — 알림·화면에 보이는 기능만 쓰여서, 이미 있는 기능을 한 번 보여 준다.
/// 닫거나 한 줄을 누르면 [prefsKey]를 기억해 다시 안 뜬다. 줄은 (제목, 부제, 누르면)
class WhatsNewCard extends StatefulWidget {
  final String prefsKey;
  final String title;
  final String? body;
  final List<(String, String?, VoidCallback)> rows;
  const WhatsNewCard({super.key, required this.prefsKey, this.title = '새로 생겼어요', this.body, required this.rows});

  @override
  State<WhatsNewCard> createState() => _WhatsNewCardState();
}

class _WhatsNewCardState extends State<WhatsNewCard> {
  bool _show = false;
  bool _open = false; // 처음엔 한 줄로 접어 둔다 — 홈 첫 화면에서 내 공고를 밀어냈다(12-05 디자인 점수)

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      // 한 번 그려지면 _seen을 남겨 다음 실행엔 안 뜬다(30일 1,113명에게 4,477번, 누른 사람 16명)
      if (!mounted || p.getBool(widget.prefsKey) == true || p.getBool('${widget.prefsKey}_seen') == true) return;
      setState(() => _show = true);
      // 실제로 그려진 뒤에 한 번만 기록한다
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        p.setBool('${widget.prefsKey}_seen', true);
        ScreenAnalyticsService.instance.logEvent('whats_new_view', params: {'card': widget.prefsKey});
      });
    });
  }

  Future<void> _dismiss([int? tapped]) async {
    setState(() => _show = false);
    ScreenAnalyticsService.instance.logEvent(
      tapped == null ? 'whats_new_dismiss' : 'whats_new_tap',
      params: {'card': widget.prefsKey, if (tapped != null) 'row': tapped},
    );
    (await SharedPreferences.getInstance()).setBool(widget.prefsKey, true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _open = !_open),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Flexible(child: Text(widget.title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600))),
                      if (!_open && widget.rows.length > 1) Text('  ${widget.rows.length}가지', style: AppTextStyles.body2),
                      Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: AppColors.textTertiary),
                    ]),
                  ),
                ),
              ),
              IconButton(
                tooltip: '닫기',
                onPressed: _dismiss,
                icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textTertiary),
              ),
            ],
          ),
          if (_open && widget.body != null)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 4),
              child: Text(widget.body!, style: AppTextStyles.body2),
            ),
          if (_open)
          for (final (i, r) in widget.rows.indexed)
            InkWell(
              onTap: () {
                _dismiss(i);
                r.$3();
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  border: i == widget.rows.length - 1 ? null : const Border(bottom: BorderSide(color: AppColors.borderSub)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(r.$1, style: AppTextStyles.body1),
                          if (r.$2 != null) Text(r.$2!, style: AppTextStyles.body2),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
