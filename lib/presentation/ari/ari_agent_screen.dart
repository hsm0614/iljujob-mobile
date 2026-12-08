import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_ask_service.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../widgets/albailju_common.dart';

/// 아리에게 맡기기(12-08 대표 "진행해도 돼") — 아리가 대신 챙길 일과 단계.
/// 지금 되는 것: 저녁 하루 정리 · 빠진 퇴근 챙기기(앱 알림만, 무료). 전화 두 가지는 준비 중.
/// 시안: design/2026-12-08-ari-agent/index.html
class AriAgentScreen extends StatefulWidget {
  const AriAgentScreen({super.key});

  @override
  State<AriAgentScreen> createState() => _AriAgentScreenState();
}

class _AriAgentScreenState extends State<AriAgentScreen> {
  Map<String, dynamic>? _s;
  String? _error;
  List<Map<String, dynamic>>? _done; // 아리가 한 일(12-08 B)

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await AriService.agent();
      if (mounted) setState(() => (_s = s, _error = null));
      final done = await AriAskService.actions().catchError((_) => <Map<String, dynamic>>[]);
      if (mounted) setState(() => _done = done);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _set(String job, String level) async {
    final before = _s;
    setState(() => _s = {...?_s, job: level}); // 바로 바꿔 보이고, 실패하면 되돌린다
    try {
      final s = await AriService.setAgent(job, level);
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (!mounted) return;
      setState(() => _s = before);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  static const _missingHelp = {
    'off': '아리가 묻지 않아요. 근무 칸에 "퇴근 기록 없음"만 보여요.',
    'ask': '근무 칸에 [아리가 물어보기]가 떠요. 누르시면 그때 알바생에게 물어요.',
    'auto': '끝나고 2시간이 지나도 퇴근이 없으면 아리가 먼저 물어요. 결과는 근무 칸에서 보세요.',
  };

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final available = s?['available'] == true;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: const AlbailjuAppBar(title: '아리에게 맡기기'),
      body: s == null
          ? (_error == null
                ? const AppSkeletonList()
                : Center(child: AppTextLink('불러오지 못했어요 · 다시 불러오기', onPressed: _load, gray: true)))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                AriSay(
                  mood: IljuiMood.happy,
                  motion: IljuiMotion.wave,
                  blue: true,
                  text: available
                      ? '제가 대신 챙길 일을 골라 주세요. 돈 드는 건 없어요.'
                      : '지금은 시범 가게에서만 써요. 곧 모든 사장님께 열려요.',
                ),
                const SizedBox(height: 16),
                _job(
                  icon: Icons.nightlight_outlined,
                  title: '저녁 하루 정리',
                  body: '밤 9시에 오늘 근무·확인할 기록·내일 근무를 한 번에 알려 드려요.',
                  enabled: available,
                  control: AppSegment<String>(
                    items: const [('off', '안 해요'), ('auto', '받을게요')],
                    value: s['evening'] == 'off' ? 'off' : 'auto',
                    onChanged: (v) => _set('evening', v),
                  ),
                ),
                _job(
                  icon: Icons.schedule_outlined,
                  title: '빠진 퇴근 챙기기',
                  body: '퇴근을 안 찍은 알바생에게 몇 시에 끝났는지 물어요. 적은 시간은 사장님이 확인해야 기록이 돼요.',
                  enabled: available,
                  control: AppSegment<String>(
                    items: const [('off', '안 해요'), ('ask', '묻고 해요'), ('auto', '하고 알려요')],
                    value: '${s['missing'] ?? 'ask'}',
                    onChanged: (v) => _set('missing', v),
                  ),
                  help: _missingHelp['${s['missing'] ?? 'ask'}'],
                ),
                _job(
                  icon: Icons.wb_sunny_outlined,
                  title: '아침 근무 브리핑',
                  body: '아침 8시에 오늘 근무·답 없는 분·못 오는 분을 한 번에 알려 드려요.',
                  enabled: available,
                  control: AppSegment<String>(
                    items: const [('off', '안 해요'), ('auto', '받을게요')],
                    value: s['morning'] == 'off' ? 'off' : 'auto',
                    onChanged: (v) => _set('morning', v),
                  ),
                ),
                _job(icon: Icons.call_outlined, title: '전화 지원 대신 받기', body: '바쁠 때 아리가 전화를 받아 이름·되는 날·경험을 정리해요.'),
                _job(icon: Icons.phone_forwarded_outlined, title: '내일 근무 확인 전화', body: '앱이 없는 알바생에게 "내일 오시죠?"를 전화로 물어요.'),
                const SizedBox(height: 8),
                Text(
                  '아리가 하지 않는 일 — 채용 확정·거절, 근무 시간 확정, 돈 보내기, 사장님 이름으로 약속하기',
                  style: AppTextStyles.caption.copyWith(color: AppColors.textTertiary),
                ),
                if (available) ...[const SizedBox(height: 24), _doneList()],
              ],
            ),
    );
  }

  static const _kindIcon = {
    'evening': Icons.nightlight_outlined,
    'morning': Icons.wb_sunny_outlined,
    'ask_missing': Icons.schedule_outlined,
  };

  /// 아리가 한 일 — 아리가 보낸 질문·정리, 사장님이 확인 카드로 한 일. 되돌릴 수 있는 건 [취소]
  Widget _doneList() {
    final list = _done;
    return AppCard(
      title: '아리가 한 일',
      margin: EdgeInsets.zero,
      children: [
        if (list == null)
          const Text('불러오는 중…', style: AppTextStyles.body2)
        else if (list.isEmpty)
          const Text('아직 없어요. 아리에게 부탁하거나 맡기면 여기에 남아요.', style: AppTextStyles.body2)
        else
          for (final (i, a) in list.indexed)
            AppRow(
              divider: i < list.length - 1,
              leading: Icon(_kindIcon[a['kind']] ?? Icons.check_circle_outline, size: 20,
                  color: a['status'] == 'cancelled' ? AppColors.textTertiary : AppColors.primary),
              title: '${a['summary'] ?? ''}',
              titleColor: a['status'] == 'cancelled' ? AppColors.textTertiary : null,
              subtitle: '${_when(a['created_at'])}${a['status'] == 'cancelled' ? ' · 취소함' : ''}',
              trailing: a['undo'] == null ? null : AppTextLink('취소', gray: true, onPressed: () => _undo(a)),
            ),
      ],
    );
  }

  static String _when(Object? iso) {
    final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (t == null) return '';
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return t.year == now.year && t.month == now.month && t.day == now.day ? '오늘 $hm' : '${t.month}/${t.day} $hm';
  }

  Future<void> _undo(Map<String, dynamic> a) async {
    final ok = await showAppSheet(context, title: '되돌릴까요?', message: '${a['summary']}', confirmLabel: '되돌리기', cancelLabel: '그대로 두기');
    if (!ok || !mounted) return;
    try {
      await AriAskService.undo(a);
      final done = await AriAskService.actions();
      if (mounted) setState(() => _done = done);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// [control]이 없으면 '준비 중'
  Widget _job({
    required IconData icon,
    required String title,
    required String body,
    Widget? control,
    String? help,
    bool enabled = true,
  }) => AppCard(
    margin: const EdgeInsets.only(bottom: 12),
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: control == null ? AppColors.textTertiary : AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: AppTextStyles.body1.copyWith(
                          fontWeight: FontWeight.w700,
                          color: control == null ? AppColors.textSecondary : AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (control == null) ...[const SizedBox(width: 8), const AppStatusChip('준비 중')],
                  ],
                ),
                const SizedBox(height: 4),
                Text(body, style: AppTextStyles.body2),
              ],
            ),
          ),
        ],
      ),
      if (control != null) ...[
        const SizedBox(height: 12),
        IgnorePointer(ignoring: !enabled, child: Opacity(opacity: enabled ? 1 : 0.4, child: control)),
        if (help != null) ...[
          const SizedBox(height: 8),
          Text(help, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
        ],
      ],
    ],
  );
}
