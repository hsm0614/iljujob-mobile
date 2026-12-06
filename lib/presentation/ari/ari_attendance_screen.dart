import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../widget/app_ui.dart';
import '../chat/checkin_request_sheet.dart';
import 'ari_assignment_screen.dart';

const _ranges = {'today': '오늘', 'yesterday': '어제', 'week': '이번 주'};
const _states = {
  'on_time': ('출근', AppColors.success),
  'late': ('지각 출근', AppColors.badgeUrgent),
  'not_in': ('미출근', AppColors.error),
  'upcoming': ('예정', AppColors.textTertiary),
  'pending': ('확인 대기', AppColors.badgeUrgent),
};
const _methods = {'gps': '위치 확인', 'owner': '사장님 확인', 'qr': 'QR', 'link': '링크', 'app': '앱'};

class AriAttendanceView extends StatefulWidget {
  const AriAttendanceView({super.key});
  @override
  State<AriAttendanceView> createState() => _AriAttendanceViewState();
}

class _AriAttendanceViewState extends State<AriAttendanceView> {
  String _range = 'today';
  Map<String, dynamic>? _data;
  String? _error;
  int _generation = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final data = await AriService.attendance(_range);
      if (mounted && generation == _generation) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = '$e');
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _action(Map row, String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      switch (action) {
        case 'approve':
        case 'reject':
          final reject = action == 'reject';
          final reason = reject ? await showRejectCheckin(context) : null;
          if (!mounted || (reject && reason == null)) return;
          await WorkConfirmationService.decideCheckin(
            row['confirmation_id'],
            row['request_id'],
            rejectReason: reason,
          );
          if (mounted) {
            _say(
              reject
                  ? '거절했어요. 알바생에게 이유가 보여요'
                  : '${row['worker_name']}님 ${ariHm(row['requested_at'])} 출근으로 남겼어요',
            );
          }
        case 'chat':
          final room = row['chat_room_id'];
          if (room == null) return _say('채팅방을 찾지 못했어요.');
          final info = await AriService.chatJobInfo(room);
          if (mounted) {
            await Navigator.of(
              context,
              rootNavigator: true,
            ).pushNamed('/chat-room', arguments: {'chatRoomId': room, 'jobInfo': info});
          }
        case 'call':
          final detail = await AriService.detail(row['assignment_id']);
          final phone = detail['staff']?['phone']?.toString() ?? '';
          if (!mounted) return;
          if (!RegExp(r'^\+?[0-9 -]{7,}$').hasMatch(phone)) {
            return _say('등록된 전화번호가 없어요.');
          }
          if (!await launchUrl(Uri(scheme: 'tel', path: phone)) && mounted) {
            _say('전화 앱을 열 수 없어요');
          }
        case 'edit':
        case 'open':
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AriAssignmentScreen(id: row['assignment_id'], editMissingOut: action == 'edit'),
            ),
          );
      }
    } catch (e) {
      if (mounted) _say('$e');
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  String _time(Map r) {
    final date = DateTime.parse(r['work_ymd']);
    final today = DateTime.parse(ariTodayYmd());
    final prefix =
        _range == 'today' && date == today
            ? ''
            : (_range == 'today' && date == today.subtract(const Duration(days: 1))
                ? '어제 '
                : '${date.month}/${date.day} ');
    return '$prefix${r['start_time']}~${r['end_time']}';
  }

  Future<void> _detail(Map r) async {
    final pending = r['state'] == 'pending';
    final request =
        (_data?['todos'] as List)
            .whereType<Map>()
            .where((t) => t['kind'] == 'checkin_request' && t['assignment_id'] == r['assignment_id'])
            .firstOrNull;
    final fields = {
      '근무': _time(r),
      '상태': _states[r['state']]!.$1,
      '출근': pending && request != null ? '요청 ${ariHm(request['requested_at'])}' : ariHm(r['in_at']),
      '퇴근': ariHm(r['out_at']),
      '찍은 방법': pending ? '사장님 확인 대기' : _methods[r['in_method']] ?? '—',
    };
    final open = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder:
          (sheet) => AppSheetFrame(
            title: r['worker_name'],
            body: Column(
              children: [
                for (final f in fields.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Text(f.key, style: AppTextStyles.body2),
                        const SizedBox(width: 12),
                        Expanded(child: Text(f.value, textAlign: TextAlign.end)),
                      ],
                    ),
                  ),
              ],
            ),
            bottom: AppSheetFrame.actions(
              cancelLabel: '닫기',
              onCancel: () => Navigator.pop(sheet),
              confirmLabel: '근무 화면 열기',
              onConfirm: () => Navigator.pop(sheet, true),
            ),
          ),
    );
    if (mounted && open == true) await _action(r, 'open');
  }

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(color: AppColors.bgCard, borderRadius: BorderRadius.circular(AppRadius.lg)),
    child: child,
  );

  Widget _counts(Map c) => _card(
    Column(
      children: [
        Row(
          children: [
            for (final item in [
              ('on_time', '출근', AppColors.textPrimary),
              ('late', '지각 출근', AppColors.badgeUrgent),
              ('not_in_yet', '미출근', AppColors.error),
              ('upcoming', '예정', AppColors.textPrimary),
            ])
              Expanded(
                child: Column(
                  children: [
                    Text('${c[item.$1]}', style: AppTextStyles.h1.copyWith(color: item.$3)),
                    DefaultTextStyle(style: AppTextStyles.caption, child: oneLine(item.$2)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('${_ranges[_range]} 근무 ${c['total']}건 · 숫자는 근무 건 기준', style: AppTextStyles.caption),
      ],
    ),
  );

  Widget _todo(Map r) {
    final (tag, message, left, leftAction, right, rightAction, color, bg) = switch (r['kind']) {
      'checkin_request' => (
        '출근 요청',
        '${ariHm(r['requested_at'])}에 출근했다고 요청했어요 · ${r['reason']}',
        '거절',
        'reject',
        '출근 맞아요',
        'approve',
        AppColors.badgeUrgent,
        AppColors.warningLight,
      ),
      'missing_out' => (
        '퇴근 누락',
        '${ariHm(r['in_at'])} 출근 뒤 퇴근 기록이 없어요',
        '채팅',
        'chat',
        '퇴근 시간 적기',
        'edit',
        AppColors.error,
        AppColors.errorLight,
      ),
      'same_device' => (
        '같은 휴대폰',
        r['peer_name'] == '다른 계정'
            ? '같은 휴대폰으로 다른 계정도 출근했어요'
            : '같은 휴대폰으로 ${r['peer_name']}님도 출근했어요',
        '채팅',
        'chat',
        '근무 화면 열기',
        'open',
        AppColors.badgeUrgent,
        AppColors.warningLight,
      ),
      _ => (
        '미출근',
        '시작 시간이 지났는데 출근 기록이 없어요',
        '채팅',
        'chat',
        '전화하기',
        'call',
        AppColors.textSecondary,
        AppColors.bgMuted,
      ),
    };
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text(r['worker_name'], style: AppTextStyles.h3),
                Text(_time(r), style: AppTextStyles.caption),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.xs)),
                    child: Text(tag, style: AppTextStyles.captionBold.copyWith(color: color)),
                  ),
                ),
                TextSpan(text: ' $message'),
              ],
            ),
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: _busy ? null : () => _action(r, leftAction),
                  child: oneLine(left),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: AppPrimaryButton(
                  height: 44,
                  label: right,
                  onPressed: _busy ? null : () => _action(r, rightAction),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _shift(Map r) {
    final (label, color) = _states[r['state']]!;
    final summary = [
      _time(r),
      if (r['in_at'] != null) '출근 ${ariHm(r['in_at'])}',
      if (r['out_at'] != null) '퇴근 ${ariHm(r['out_at'])}',
    ].join(' · ');
    return InkWell(
      onTap: () => _detail(r),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            CircleAvatar(radius: 4, backgroundColor: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r['worker_name'], style: AppTextStyles.h3),
                  Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: AppTextStyles.captionBold.copyWith(color: color)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final date = DateTime.parse(ariTodayYmd());
    final todos = (data?['todos'] as List? ?? []).whereType<Map>().where(
      (r) => const {'checkin_request', 'missing_out', 'not_in', 'same_device'}.contains(r['kind']),
    );
    final shifts = (data?['shifts'] as List? ?? []).whereType<Map>();
    final disabled = data?['enabled'] == false && _error == null;
    return ColoredBox(
      color: AppColors.bgPage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!disabled)
            Container(
              color: AppColors.bgCard,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('출퇴근', style: AppTextStyles.h2),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final entry in _ranges.entries)
                        TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: _range == entry.key ? AppColors.textPrimary : AppColors.bgMuted,
                            foregroundColor: _range == entry.key ? AppColors.bgCard : AppColors.textSecondary,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            if (_range == entry.key) return;
                            setState(() {
                              _range = entry.key;
                              _data = null;
                              _error = null;
                            });
                            _load();
                          },
                          child: oneLine(entry.key == 'today' ? '오늘 ${date.month}/${date.day}' : entry.value),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                children: [
                  if (_error != null) ...[
                    Text(_error!),
                    TextButton(onPressed: _load, child: oneLine('다시 불러오기')),
                  ] else if (disabled)
                    const Center(child: Text('아리 시범 가게에서 먼저 열려요'))
                  else if (data == null)
                    const SizedBox(height: 200, child: AppSkeletonList(rows: 3))
                  else ...[
                    _counts(data['counts']),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('확인할 일', style: AppTextStyles.h3),
                        if (todos.isNotEmpty) Text('${todos.length}건', style: AppTextStyles.caption),
                      ],
                    ),
                    if (todos.isEmpty) ...[
                      const SizedBox(height: 8),
                      _card(const Center(child: Text('확인할 일이 없어요'))),
                    ],
                    for (final todo in todos) ...[const SizedBox(height: 8), _todo(todo)],
                    const SizedBox(height: 16),
                    const Text('근무 목록', style: AppTextStyles.h3),
                    const SizedBox(height: 8),
                    _card(
                      shifts.isEmpty
                          ? const Center(child: Text('근무가 없어요'))
                          : Column(
                            children: [
                              for (final (i, r) in shifts.indexed) ...[
                                if (i > 0) const Divider(height: 1, color: AppColors.borderSub),
                                _shift(r),
                              ],
                            ],
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
