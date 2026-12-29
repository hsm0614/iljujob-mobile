import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../widgets/albailju_common.dart';
import '../screens/worker_calendar_screen.dart';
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
  // 다른 계정이나 새 탭 인스턴스에 이전 사람의 일정이 표시되지 않게 한다.
  Map<String, dynamic>? _data;
  bool _failed = false;
  int _request = 0;

  // 근무표·출퇴근·급여를 바로 오간다(12-25 #2265). 보기마다 보던 자리를 기억한다
  static const _views = [('clock', '출퇴근'), ('plan', '근무표'), ('pay', '급여')];
  String _view = 'clock';
  final _scroll = ScrollController();
  final _offsets = <String, double>{};

  void _show(String v) {
    if (v == _view) return;
    if (_scroll.hasClients) _offsets[_view] = _scroll.offset;
    setState(() => _view = v);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo((_offsets[v] ?? 0).clamp(0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('worker_my_work');
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final data = await AriService.meSummary();
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  Widget _retry() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(children: [
      Expanded(child: Text(
        _data == null ? '근무를 불러오지 못했어요.' : '새로고침이 안 돼 이전 근무를 보여 드려요.',
        style: KitText.name,
      )),
      TextButton(onPressed: _load, child: const Text('다시 시도')),
    ]),
  );

  List<Map<String, dynamic>> get _assignments =>
      ((_data?['assignments'] as List?) ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

  @override
  Widget build(BuildContext context) {
    if (_failed && _data == null) {
      return Scaffold(
        appBar: AlbailjuAppBar(title: '내 근무', brand: true),
        body: ListView(children: [
          _retry(),
          Center(child: AppTextLink(
            '내가 남긴 근무 기록 보기 ›',
            gray: true,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const WorkerCalendarScreen()),
            ),
          )),
        ]),
      );
    }
    if (_data == null) {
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
      body: Column(children: [
        if (_failed) _retry(),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: AppSegment<String>(items: _views, value: _view, height: 44, onChanged: _show),
        ),
        Expanded(child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            MyWorkSection(
              assignments: assignments,
              week: (_data?['week'] as Map?) ?? const {},
              streak: (_data?['streak'] as Map?) ?? const {},
              onChanged: _load,
              view: _view,
            ),
            // 아리 근무 밖에서 직접 남긴 개인 근무 기록(옛 캘린더)
            if (_view == 'plan') Center(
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
      )),
      ]),
    );
  }
}
