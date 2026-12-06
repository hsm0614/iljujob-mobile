import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../widget/app_ui.dart';
import '../chat/checkin_request_sheet.dart';
import 'ari_assignment_screen.dart';
import 'ari_attendance_ui.dart';

const _ranges = {'today': '오늘', 'week': '이번 주', 'month': '이번 달'};
const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

int _number(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _ymd(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
DateTime? _date(Object? value) => DateTime.tryParse(value?.toString() ?? '');
Object? scheduleIdOf(Map row) => row['schedule_id'] ??
    (row['slot'] is Map ? (row['slot'] as Map)['schedule_id'] : null);
bool canScheduleOff(Map row) =>
    (scheduleIdOf(row) is num
            ? (scheduleIdOf(row) as num).toInt()
            : int.tryParse('${scheduleIdOf(row)}')) !=
        null &&
    row['in_at'] == null &&
    row['out_at'] == null &&
    row['has_record'] != true &&
    row['attendance_id'] == null;
String _duration(Object? value) {
  final min = _number(value);
  if (min <= 0) return '—';
  return '${min ~/ 60}시간 ${min % 60}분';
}

String _money(Object? value) => _number(
  value,
).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');

class AriAttendanceView extends StatefulWidget {
  const AriAttendanceView({super.key});
  @override
  State<AriAttendanceView> createState() => _AriAttendanceViewState();
}

class _AriAttendanceViewState extends State<AriAttendanceView> {
  String _range = 'today';
  String? _dateParam;
  DateTime? _selectedDay;
  String? _filter;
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
      final data = await AriService.attendance(_range, date: _dateParam);
      if (mounted && generation == _generation) {
        setState(() {
          _data = data;
          _error = null;
          final window = data['window'] as Map?;
          final first = _date(window?['first']);
          final last = _date(window?['last']);
          final today = _date(ariTodayYmd());
          if (first != null &&
              last != null &&
              (_selectedDay == null ||
                  _selectedDay!.isBefore(first) ||
                  _selectedDay!.isAfter(last))) {
            _selectedDay =
                today != null && !today.isBefore(first) && !today.isAfter(last)
                    ? today
                    : first;
          }
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = '$e');
    }
  }

  void _navigate(String? date) {
    if (date == null) return;
    setState(() {
      _dateParam = date;
      _selectedDay = null;
      _filter = null;
      _data = null;
    });
    _load();
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _off(Map row) async {
    if (!canScheduleOff(row) || _busy) return;
    final date = row['work_ymd']?.toString() ?? row['work_date']?.toString();
    if (date == null || date.length < 10) return;
    final yes = await showAppSheet(
      context,
      title: '이날 쉬는 날로',
      message:
          '${row['worker_name'] ?? '알바생'}님의 ${date.substring(0, 10)} 근무만 빼요.',
      cancelLabel: '취소',
      confirmLabel: '이날 쉬어요',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    try {
      await AriService.scheduleOff(
        _number(scheduleIdOf(row)),
        date.substring(0, 10),
      );
      if (mounted) _say('이날 근무를 뺐어요.');
    } catch (e) {
      if (mounted) _say('$e');
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _action(Map row, String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      switch (action) {
        case 'request':
          final decision = await showAppChoiceSheet(
            context,
            title: '${row['worker_name'] ?? '알바생'}님 출근 요청',
            confirmLabel: '출근 맞아요',
            cancelLabel: '거절',
          );
          if (decision == null || !mounted) return;
          final reason = decision ? null : await showRejectCheckin(context);
          if (!mounted || (!decision && reason == null)) return;
          await WorkConfirmationService.decideCheckin(
            row['confirmation_id'],
            row['request_id'],
            rejectReason: reason,
          );
          ariAttendanceChanges.value++;
          if (mounted) _say(decision ? '출근으로 남겼어요' : '거절했어요. 알바생에게 이유가 보여요');
        case 'chat':
          final room = row['chat_room_id'];
          if (room == null) return _say('채팅방을 찾지 못했어요.');
          final info = await AriService.chatJobInfo(room);
          if (mounted) {
            await Navigator.of(context, rootNavigator: true).pushNamed(
              '/chat-room',
              arguments: {'chatRoomId': room, 'jobInfo': info},
            );
          }
        case 'edit':
        case 'open':
          final id = _number(row['assignment_id']);
          if (id == 0) return;
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder:
                  (_) => AriAssignmentScreen(id: id,
                    editMissingOut: action == 'edit'),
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

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.lg),
    ),
    child: child,
  );

  Widget _period() => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Row(
      children: [
        for (final entry in _ranges.entries)
          Expanded(
            child: TextButton(
              onPressed: () {
                if (_range == entry.key) return;
                setState(() {
                  _range = entry.key;
                  _dateParam = null;
                  _selectedDay = null;
                  _filter = null;
                  _data = null;
                });
                _load();
              },
              style: TextButton.styleFrom(
                foregroundColor:
                    _range == entry.key
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                backgroundColor:
                    _range == entry.key ? AppColors.bgCard : Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 2),
              ),
              child: Text(
                entry.value,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: AppTextStyles.body2,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _calendar(Map? window, List<Map> shifts, List<Map> todos) {
    final first = _date(window?['first']);
    final last = _date(window?['last']);
    if (first == null || last == null) return const SizedBox.shrink();
    final chosen = _selectedDay ?? first;
    if (_range == 'today') {
      final isToday = _ymd(chosen) == ariTodayYmd();
      return Row(
        children: [
          IconButton(
            onPressed: () => _navigate(window?['prev_date']?.toString()),
            icon: const Icon(Icons.chevron_left),
            tooltip: '이전 날',
          ),
          Expanded(
            child: TextButton(
              onPressed: isToday ? null : () => _navigate(ariTodayYmd()),
              child: Text(
                '${chosen.month}월 ${chosen.day}일(${_weekdays[chosen.weekday - 1]})${isToday ? ' 오늘' : ''}',
                style: AppTextStyles.h3,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          IconButton(
            onPressed: () => _navigate(window?['next_date']?.toString()),
            icon: const Icon(Icons.chevron_right),
            tooltip: '다음 날',
          ),
        ],
      );
    }
    final weekStart = chosen.subtract(Duration(days: chosen.weekday - 1));
    return Column(
      children: [
        if (_range == 'month')
          Row(
            children: [
              IconButton(
                onPressed: () {
                  final before = weekStart.subtract(const Duration(days: 7));
                  if (before.isBefore(first))
                    _navigate(window?['prev_date']?.toString());
                  else
                    setState(() => _selectedDay = before);
                },
                icon: const Icon(Icons.chevron_left),
                tooltip: '이전 주',
              ),
              Expanded(
                child: Text(
                  '${chosen.month}월 ${((chosen.day - 1) ~/ 7) + 1}주',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body2,
                ),
              ),
              IconButton(
                onPressed: () {
                  final after = weekStart.add(const Duration(days: 7));
                  if (after.isAfter(last))
                    _navigate(window?['next_date']?.toString());
                  else
                    setState(() => _selectedDay = after);
                },
                icon: const Icon(Icons.chevron_right),
                tooltip: '다음 주',
              ),
            ],
          ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Builder(
                    builder: (context) {
                      final day = weekStart.add(Duration(days: i));
                      final active = !day.isBefore(first) && !day.isAfter(last);
                      final rows = shifts.where(
                        (r) => r['work_ymd'] == _ymd(day),
                      );
                      final color =
                          rows.any((r) => r['state'] == 'not_in') ||
                                  todos.any(
                                    (r) =>
                                        r['work_ymd'] == _ymd(day) &&
                                        r['kind'] == 'missing_out',
                                  )
                              ? AppColors.error
                              : rows.any((r) => r['state'] == 'late')
                              ? AppColors.badgeUrgent
                              : rows.isNotEmpty
                              ? AppColors.textTertiary
                              : Colors.transparent;
                      return InkWell(
                        onTap:
                            active
                                ? () => setState(() {
                                  _selectedDay = day;
                                  _filter = null;
                                })
                                : null,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color:
                                _ymd(day) == _ymd(chosen)
                                    ? AppColors.primaryLight
                                    : AppColors.bgCard,
                            border: Border.all(
                              color:
                                  _ymd(day) == _ymd(chosen)
                                      ? AppColors.primary
                                      : AppColors.border,
                            ),
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Column(
                            children: [
                              Text(_weekdays[i], style: AppTextStyles.caption),
                              Text('${day.day}', style: AppTextStyles.body1),
                              CircleAvatar(radius: 3, backgroundColor: color),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _counts(Map counts, List<Map> todos) {
    final items = [
      (
        'in',
        '출근',
        _number(counts['on_time']) + _number(counts['late']),
        AppColors.textPrimary,
      ),
      ('late', '지각', _number(counts['late']), AppColors.badgeUrgent),
      ('absent', '안 옴', _number(counts['not_in_yet']), AppColors.error),
      ('todo', '확인할 일', todos.length, AppColors.textPrimary),
    ];
    return Row(
      children: [
        for (final item in items)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                onTap:
                    () => setState(
                      () => _filter = _filter == item.$1 ? null : item.$1,
                    ),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 74),
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.bgCard,
                    border: Border.all(
                      color:
                          _filter == item.$1
                              ? AppColors.textPrimary
                              : AppColors.bgCard,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${item.$3}',
                        style: AppTextStyles.h2.copyWith(color: item.$4),
                      ),
                      Text(
                        item.$2,
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: AppTextStyles.body2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  (String, String, String) _todoText(Map row) => switch (row['kind']) {
    'checkin_request' => ('위치 없이 출근 요청했어요', '보기', 'request'),
    'correction' => ('고친 기록을 확인해 주세요', '보기', 'open'),
    'disputed' => ('출퇴근 기록에 이견이 있어요', '보기', 'open'),
    'same_device' => ('같은 휴대폰에서 다른 계정도 출근했어요', '보기', 'open'),
    'missing_out' => ('퇴근 기록이 비었어요', '퇴근 시간 확인', 'edit'),
    _ => ('시작 시간이 지났는데 아직 안 왔어요', '채팅', 'chat'),
  };

  Widget _ari(Map? top, bool allConfirmed) {
    if (top == null && !allConfirmed) return const SizedBox.shrink();
    final todo = top == null ? null : _todoText(top);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        border: Border.all(color: AppColors.primaryMid),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          const Iljui(size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('아리', style: AppTextStyles.captionBold),
                Text(
                  top == null
                      ? '이날 근무는 모두 확인됐어요'
                      : '${top['worker_name'] ?? '알바생'}님이 ${todo!.$1}',
                  style: AppTextStyles.body2.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (todo != null)
            TextButton(
              onPressed: _busy ? null : () => _action(top!, todo.$3),
              child: Text(todo.$2),
            ),
        ],
      ),
    );
  }

  Widget _todo(Map row) {
    final info = _todoText(row);
    return _card(
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['worker_name'] ?? '알바생'} · ${info.$1}',
                  style: AppTextStyles.body2.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  '예정 ${row['start_time'] ?? '—'}–${row['end_time'] ?? '—'}',
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _busy ? null : () => _action(row, info.$3),
            child: Text(info.$2),
          ),
        ],
      ),
    );
  }

  Widget _shift(Map row) {
    final state = row['state'];
    final late = state == 'late';
    final bad = state == 'not_in';
    final pending = state == 'pending';
    final label =
        pending
            ? '확인 중'
            : late
            ? '지각 ${_number(row['late_min'])}분'
            : bad
            ? '안 옴'
            : state == 'upcoming'
            ? '예정'
            : '정상';
    final color =
        bad
            ? AppColors.error
            : late
            ? AppColors.badgeUrgent
            : AppColors.textSecondary;
    final inAt = ariHm(row['in_at']);
    final outAt = ariHm(row['out_at']);
    final work =
        row['work_min'] == null
            ? (row['in_at'] != null && row['out_at'] == null ? '일하는 중' : '—')
            : _duration(row['work_min']);
    return InkWell(
      onTap: () => _action(row, 'open'),
      onLongPress: canScheduleOff(row) ? () => _off(row) : null,
      child: _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 7,
              runSpacing: 5,
              children: [
                Text('${row['worker_name'] ?? '알바생'}', style: AppTextStyles.h3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color:
                        pending
                            ? AppColors.bgCard
                            : bad
                            ? AppColors.errorLight
                            : late
                            ? AppColors.warningLight
                            : AppColors.bgMuted,
                    border:
                        pending ? Border.all(color: AppColors.border) : null,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Text(
                    label,
                    style: AppTextStyles.captionBold.copyWith(color: color),
                  ),
                ),
                Text(
                  '예정 ${row['start_time'] ?? '—'}–${row['end_time'] ?? '—'}',
                  style: AppTextStyles.body2,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 3,
              children: [
                Text('출근 $inAt', style: AppTextStyles.body2),
                Text('퇴근 $outAt', style: AppTextStyles.body2),
                Text(
                  '쉰 ${row['break_min'] == null ? '—' : '${row['break_min']}분'}',
                  style: AppTextStyles.body2,
                ),
                Text('일한 $work', style: AppTextStyles.body2),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _totals(Map totals) => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '이번 ${_range == 'week' ? '주' : '달'} 일한 시간',
                style: AppTextStyles.body2,
              ),
            ),
            Text(_duration(totals['work_min']), style: AppTextStyles.body1),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Expanded(
              child: Text('예상 인건비(기본급)', style: AppTextStyles.body2),
            ),
            Text('${_money(totals['pay_krw'])}원', style: AppTextStyles.body1),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '시급 × 급여 시간 기준이에요. 연장·야간·주휴 가산은 빠져 있어요.${_number(totals['pay_missing']) > 0 ? ' 시급이 없거나 확인 전인 근무 ${totals['pay_missing']}건은 빼고 셌어요.' : ''}',
          style: AppTextStyles.caption,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final todos = ariAttendanceTodos(data).toList();
    final shifts =
        (data?['shifts'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final day = _selectedDay;
    final dayShifts =
        shifts
        .where((r) => day == null || r['work_ymd'] == _ymd(day))
        .toList();
    final shown =
        dayShifts
            .where(
              (r) => switch (_filter) {
                'in' => r['state'] == 'on_time' || r['state'] == 'late',
                'late' => r['state'] == 'late',
                'absent' => r['state'] == 'not_in',
                _ => true,
              },
            )
            .toList();
    final disabled = data?['enabled'] == false && _error == null;
    return ColoredBox(
      color: AppColors.bgPage,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            if (!disabled) _period(),
            if (_error != null) ...[
              Text(_error!),
              TextButton(onPressed: _load, child: const Text('다시 불러오기')),
            ] else if (disabled)
              const Center(child: Text('아리 시범 가게에서 먼저 열려요'))
            else if (data == null)
              const SizedBox(height: 200, child: AppSkeletonList(rows: 3))
            else ...[
              const SizedBox(height: 10),
              _calendar(data['window'] as Map?, shifts, todos),
              const SizedBox(height: 12),
              _counts((data['counts'] as Map?) ?? const {}, todos),
              const SizedBox(height: 10),
              _ari(data['top'] as Map?, data['all_confirmed'] == true),
              if (_filter == null || _filter == 'todo') ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text('확인할 일', style: AppTextStyles.h3),
                    ),
                    Text('${todos.length}건', style: AppTextStyles.body2),
                  ],
                ),
                for (final row in todos) ...[
                  const SizedBox(height: 6),
                  _todo(row),
                ],
              ],
              if (_filter != 'todo') ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(child: Text('근무', style: AppTextStyles.h3)),
                    Text('${shown.length}명', style: AppTextStyles.body2),
                  ],
                ),
                const SizedBox(height: 7),
                if (shown.isEmpty)
                  _card(const Center(child: Text('이날 잡힌 근무가 없어요'))),
                for (final row in shown) ...[
                  const SizedBox(height: 7),
                  _shift(row),
                ],
              ],
              if (_range != 'today') ...[
                const SizedBox(height: 12),
                _totals((data['totals'] as Map?) ?? const {}),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
