import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../widgets/albailju_common.dart';
import '../screens/worker_calendar_screen.dart';
import 'ari_ask_sheet.dart';
import 'my_work_section.dart';

/// 알바생 '내 근무' 탭(12-08 승인 시안) — 옛 캘린더 탭과 내 활동 위 근무 칸을 합쳤다.
/// 아리 근무가 있으면 근무 칸(지금 할 일·달력·기록·이번 달 합계), 없으면 개인 근무 캘린더.
class WorkerWorkTab extends StatefulWidget {
  final VoidCallback? onGoHome;
  final VoidCallback? onGoApply;
  const WorkerWorkTab({super.key, this.onGoHome, this.onGoApply});

  @override
  State<WorkerWorkTab> createState() => _WorkerWorkTabState();
}

class _WorkerWorkTabState extends State<WorkerWorkTab> {
  // 탭을 오갈 때 빈 화면이 깜빡이지 않게 지난 답을 먼저 쓴다
  // ponytail: 앱 실행 동안만 기억, 계정 바꾸면 다음 불러오기 전 잠깐 옛 칸
  static Map<String, dynamic>? _last;
  Map<String, dynamic>? _data = _last;
  bool _loaded = _last != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await AriService.meSummary();
      if (mounted) setState(() => _data = _last = data);
    } catch (_) {
      // 구버전 서버·통신 오류면 개인 캘린더로
    }
    if (mounted) setState(() => _loaded = true);
  }

  List<Map<String, dynamic>> get _assignments =>
      ((_data?['assignments'] as List?) ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(backgroundColor: AppColors.bgPage, body: AppSkeletonList());
    }
    final assignments = _assignments;
    if (assignments.isEmpty) {
      return WorkerCalendarScreen(onGoHome: widget.onGoHome, onGoActivity: widget.onGoApply);
    }
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AlbailjuAppBar(
        title: '내 근무',
        brand: true,
        actions: [
          IconButton(tooltip: '새로고침', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // 알바생 아리(12-08 F): 내 근무·이번 달 시간·내 지원·노무(참고) 묻기 — 시범 가게 직원만 보인다
            const AriAskBar(worker: true, margin: EdgeInsets.fromLTRB(16, 12, 16, 0)),
            MyWorkSection(
              assignments: assignments,
              week: (_data?['week'] as Map?) ?? const {},
              streak: (_data?['streak'] as Map?) ?? const {},
              onChanged: _load,
            ),
            // 아리 근무 밖에서 직접 남긴 개인 근무 기록(옛 캘린더)
            Center(
              child: AppTextLink(
                '내가 남긴 근무 기록 보기 ›',
                gray: true,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const WorkerCalendarScreen()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
