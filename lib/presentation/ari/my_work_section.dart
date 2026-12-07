import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_ui.dart';
import 'ari_assignment_screen.dart';
import 'ari_attendance_ui.dart';

int _minutes(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _length(Object? value) {
  final minutes = _minutes(value);
  return minutes <= 0 ? '—' : '${minutes ~/ 60}시간 ${minutes % 60}분';
}

String _when(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return '날짜 미정';
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return '${date.month}/${date.day}(${weekdays[date.weekday - 1]})';
}

String _hm(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return '—';
  final kst = date.toUtc().add(const Duration(hours: 9));
  return '${kst.hour.toString().padLeft(2, '0')}:${kst.minute.toString().padLeft(2, '0')}';
}

/// 내 활동 위의 아리 배정. 서버가 준 14일 전~미래 목록만 쓴다.
class MyWorkSection extends StatefulWidget {
  final List<Map<String, dynamic>> assignments;
  final Map week;
  final Future<void> Function() onChanged;
  final Future<Map<String, dynamic>> Function(DateTime month)? loadMonth;
  /// 서버 /api/ari/me streak{count, week_days} — 연속 기록(12-07)
  final Map streak;
  const MyWorkSection({
    super.key,
    required this.assignments,
    required this.week,
    required this.onChanged,
    this.loadMonth,
    this.streak = const {},
  });

  @override
  State<MyWorkSection> createState() => _MyWorkSectionState();
}

class _MyWorkSectionState extends State<MyWorkSection> {
  bool _expanded = false;
  bool _busy = false;
  bool _payTab = false;
  List<Map<String, dynamic>>? _monthAssignments;
  bool _monthLoading = false;
  late DateTime _month = DateTime(
    DateTime.now().toUtc().add(const Duration(hours: 9)).year,
    DateTime.now().toUtc().add(const Duration(hours: 9)).month,
  );

  List<Map<String, dynamic>> get _active =>
      (_monthAssignments ?? widget.assignments)
          .where(
            (a) =>
                a['status'] == 'active' &&
                a['answer'] != 'no' &&
                (a['replaces_id'] == null || a['answer'] == 'yes'),
          )
          .toList();

  Future<void> _moveMonth(int delta) async {
    final month = DateTime(_month.year, _month.month + delta);
    setState(() {
      _month = month;
      _monthLoading = true;
    });
    try {
      final data =
          await (widget.loadMonth?.call(month) ??
              AriService.meSummary(month: month));
      if (mounted && _month == month) {
        setState(
          () =>
              _monthAssignments =
                  (data['assignments'] as List? ?? [])
                      .whereType<Map>()
                      .map((row) => Map<String, dynamic>.from(row))
                      .toList(),
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('달 근무를 불러오지 못했어요. $e')));
    } finally {
      if (mounted && _month == month) setState(() => _monthLoading = false);
    }
  }

  Map<String, dynamic>? get _tomorrow {
    final date = ariYmd(
      DateTime.now().toUtc().add(const Duration(hours: 9, days: 1)),
    );
    for (final a in widget.assignments) {
      if (a['status'] == 'active' &&
          a['answer'] == null &&
          (a['slot'] as Map?)?['work_date'] == date)
        return a;
    }
    return null;
  }

  Future<void> _answerTomorrow(Map<String, dynamic> a, bool yes) async {
    if (_busy) return;
    if (a['confirmation_id'] != null) return _chat(a);
    if (!yes) {
      final ok = await showAriChoiceSheet(
        context,
        title: '못 간다고 할까요?',
        message: '사장님께 알려요. 결근으로 남지 않아요.',
        cancelLabel: '닫기',
        confirmLabel: '못 가요',
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await AriService.answer(_minutes(a['id']), yes);
      if (yes && mounted) showIljuiSnack(context, IljuiMood.fight, '좋아요! 내일 만나요.\n사장님께 알렸어요.');
      await widget.onChanged();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic>? get _next {
    final today = DateTime.now().toUtc().add(const Duration(hours: 9));
    final ymd =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final rows =
        widget.assignments.where((a) {
            final slot = a['slot'] as Map? ?? const {};
            final record = a['record'] as Map? ?? const {};
            return a['status'] == 'active' &&
                a['answer'] != 'no' &&
                (a['replaces_id'] == null || a['answer'] == 'yes') &&
                (slot['work_date']?.toString() ?? '').compareTo(ymd) >= 0 &&
                record['owner_ok_at'] == null;
          }).toList()
          ..sort((a, b) {
            final sa = a['slot'] as Map? ?? const {};
            final sb = b['slot'] as Map? ?? const {};
            return '${sa['work_date']} ${sa['start_time']}'.compareTo(
              '${sb['work_date']} ${sb['start_time']}',
            );
          });
    if (rows.isNotEmpty) return rows.first;
    final recent =
        widget.assignments
            .where((a) => a['status'] == 'active' && a['answer'] != 'no')
            .toList();
    return recent.lastOrNull;
  }

  String _actionLabel(Map a) {
    final record = a['record'] as Map? ?? const {};
    final slot = a['slot'] as Map? ?? const {};
    if (record['out_at'] != null &&
        record['break_min'] == null &&
        ariNeedsBreak(slot))
      return '쉰 시간 답하기';
    if (record['state'] == 'needs_check' || record['state'] == 'disputed')
      return '기록 보기';
    if (record['in_at'] != null && record['out_at'] == null) return '퇴근했어요';
    final now = DateTime.now().toUtc();
    final day = slot['work_date']?.toString() ?? '';
    final start = slot['start_time']?.toString() ?? '';
    final end = slot['end_time']?.toString() ?? '';
    if (record['in_at'] == null &&
        day.isNotEmpty &&
        start.isNotEmpty &&
        end.isNotEmpty) {
      final begins = DateTime.tryParse(
        '${day}T${start}:00Z',
      )?.subtract(const Duration(hours: 9));
      final finishes = DateTime.tryParse(
        '${day}T${end}:00Z',
      )?.subtract(const Duration(hours: 9));
      if (begins != null &&
          finishes != null &&
          !now.isBefore(begins.subtract(const Duration(hours: 2))) &&
          now.isBefore(
            finishes.isAfter(begins)
                ? finishes
                : finishes.add(const Duration(days: 1)),
          ))
        return '출근 확인';
    }
    if (record['out_at'] != null || record['state'] == 'confirmed')
      return '기록 보기';
    return '채팅에서 일정 확인';
  }

  Future<void> _open(Map a, {bool missing = false}) async {
    final id = _minutes(a['id']);
    if (id <= 0) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AriAssignmentScreen(id: id, editMissingOut: missing),
      ),
    );
    await widget.onChanged();
  }

  Future<void> _chat(Map a) async {
    if (!await openAriWorkChat(context, a) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('채팅 목록에서 이 가게 채팅을 열어 주세요.')));
    }
    await widget.onChanged();
  }

  Future<void> _act(Map a) async {
    if (_busy) return;
    final label = _actionLabel(a);
    if (label == '채팅에서 일정 확인') return _chat(a);
    if (label == '기록 보기' || label == '쉰 시간 답하기') return _open(a);
    if (a['confirmation_id'] != null) return _chat(a);
    if (label == '퇴근했어요') {
      setState(() => _busy = true);
      try {
        await showAriClockOut(context, _minutes(a['id']));
        await widget.onChanged();
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    setState(() => _busy = true);
    try {
      await AriService.punch(_minutes(a['id']), 'in', method: 'app');
      HapticFeedback.lightImpact();
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('출근으로 남겼어요.')));
      await widget.onChanged();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _record(Map a) {
    final slot = a['slot'] as Map? ?? const {};
    final record = a['record'] as Map? ?? const {};
    final state = record['state'];
    final missing =
        record['in_at'] != null &&
        record['out_at'] == null &&
        state == 'needs_check';
    final bad = missing || state == 'needs_check' || state == 'disputed';
    final label =
        missing
            ? '퇴근 비었어요'
            : bad
            ? '확인 필요'
            : state == 'confirmed'
            ? '확정'
            : '확인 중';
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: InkWell(
        onTap: () => _open(a, missing: missing),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_when(slot['work_date']), style: AppTextStyles.h3),
                  Text(
                    '${a['company_name'] ?? '가게'}',
                    style: AppTextStyles.body2,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color:
                          bad
                              ? AppColors.errorLight
                              : state == 'confirmed'
                              ? AppColors.bgMuted
                              : AppColors.bgCard,
                      border:
                          !bad && state != 'confirmed'
                              ? Border.all(color: AppColors.border)
                              : null,
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                    ),
                    child: Text(
                      label,
                      style: AppTextStyles.captionBold.copyWith(
                        color: bad ? AppColors.error : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '출퇴근 ${_hm(record['in_at'])}–${_hm(record['out_at'])} · 일한 ${_length(record['work_min'])}',
                style: AppTextStyles.body2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.assignments.isEmpty && _monthAssignments == null) {
      return const SizedBox.shrink();
    }
    final next = _next;
    final records = [...widget.assignments]..sort(
      (a, b) => '${(b['slot'] as Map?)?['work_date'] ?? ''}'.compareTo(
        '${(a['slot'] as Map?)?['work_date'] ?? ''}',
      ),
    );
    final tomorrow = _tomorrow;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('내 근무', style: AppTextStyles.h2),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _tab(
                  '달력',
                  !_payTab,
                  () => setState(() => _payTab = false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _tab(
                  '급여',
                  _payTab,
                  () => setState(() => _payTab = true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_payTab && next != null)
            Builder(
              builder: (context) {
                final slot = next['slot'] as Map? ?? const {};
                final today = DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 9))
                    .toIso8601String()
                    .substring(0, 10);
                final date =
                    slot['work_date'] == today
                        ? '오늘'
                        : _when(slot['work_date']);
                final say = _ariSay(next);
                final working = _actionLabel(next) == '퇴근했어요';
                // 출근하면 카드가 연한 초록으로 차오른다(12-07 일주이 순간들)
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: working ? const Color(0xFFECFDF5) : AppColors.bgCard,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (say != null) ...[say, const SizedBox(height: 14)],
                      Text(
                        '다음 근무 · ${_cardState(next)}',
                        style: AppTextStyles.body2,
                      ),
                      Text(
                        '$date ${slot['start_time'] ?? '—'}–${slot['end_time'] ?? '—'}',
                        style: AppTextStyles.h2,
                      ),
                      Text(
                        '${next['company_name'] ?? '가게'} · ${slot['place'] ?? '장소 확인'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body2,
                      ),
                      if (working) _Elapsed(inAt: (next['record'] as Map?)?['in_at']),
                      const SizedBox(height: 12),
                      if (['출근 확인', '퇴근했어요'].contains(_actionLabel(next)))
                        Center(
                          child: AppPressScale(
                            child: SizedBox.square(
                              dimension: 124,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  shape: const CircleBorder(),
                                  backgroundColor: AppColors.primary,
                                ),
                                onPressed: _busy ? null : () => _act(next),
                                child: Text(
                                  _actionLabel(next),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        AppPrimaryButton(
                          label: _actionLabel(next),
                          onPressed: _busy ? null : () => _act(next),
                        ),
                      if ((next['record'] as Map?)?['out_at'] != null)
                        TextButton(
                          onPressed: () => _open(next),
                          child: const Text('시간이 달라요'),
                        ),
                      if (slot['place'] != null || slot['address'] != null) ...[
                        const SizedBox(height: 12),
                        const Text('현장 안내', style: AppTextStyles.h3),
                        Text(
                          [
                            slot['address'] ?? slot['place'],
                            slot['contact'],
                            slot['memo'],
                          ].whereType<String>().join(' · '),
                        ),
                        TextButton(
                          onPressed: () async {
                            final destination =
                                slot['address'] ?? slot['place'];
                            final url = Uri.https(
                              'www.google.com',
                              '/maps/dir/',
                              {'api': '1', 'destination': '$destination'},
                            );
                            if (!await launchUrl(
                                  url,
                                  mode: LaunchMode.externalApplication,
                                ) &&
                                context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('지도를 열 수 없어요.')),
                              );
                            }
                          },
                          child: const Text('길찾기'),
                        ),
                      ],
                      TextButton(
                        onPressed: () => _chat(next),
                        child: Text('채팅으로 이야기하기 ›', style: AppTextStyles.body2),
                      ),
                    ],
                  ),
                );
              },
            ),
          if (!_payTab && tomorrow != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.bgCard,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AriSay(
                    mood: IljuiMood.normal,
                    size: 48,
                    text: '내일 ${_when((tomorrow['slot'] as Map?)?['work_date'])} · 오실 수 있어요?',
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${tomorrow['company_name'] ?? '가게'} · ${(tomorrow['slot'] as Map?)?['start_time'] ?? '—'}–${(tomorrow['slot'] as Map?)?['end_time'] ?? '—'}',
                    style: AppTextStyles.body2,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed:
                              _busy
                                  ? null
                                  : () => _answerTomorrow(tomorrow, false),
                          child: const Text('못 가요'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed:
                              _busy
                                  ? null
                                  : () => _answerTomorrow(tomorrow, true),
                          child: const Text('갈게요'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (!_payTab) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _stat(
                    '이번 주 일한 시간',
                    _minutes(widget.week['work_min']) == 0
                        ? '0시간 0분'
                        : _length(widget.week['work_min']),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _stat(
                    '사장님 확인 중',
                    '${_minutes(widget.week['waiting'])}건',
                  ),
                ),
              ],
            ),
            _calendar(),
          ],
          if (_payTab) _timeSummary(),
          const SizedBox(height: 14),
          if (!_payTab)
            Row(
              children: [
                const Expanded(child: Text('내 근무 기록', style: AppTextStyles.h3)),
                Text('최근', style: AppTextStyles.body2),
              ],
            ),
          const SizedBox(height: 8),
          if (!_payTab)
            for (final a in (_expanded ? records : records.take(4))) _record(a),
          if (!_payTab && records.length > 4)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded ? '접기' : '전체 기록 보기 ›',
                  style: AppTextStyles.body2,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 출근 카드 일주이 한마디: 출근 전 기본 · 일하는 중 화이팅 · 시작 지나 기록 없음 걱정(결근 아님, 혼내지 않는다)
  Widget? _ariSay(Map a) {
    final label = _actionLabel(a);
    if (label == '퇴근했어요') {
      return const AriSay(mood: IljuiMood.fight, text: '오늘도 화이팅!');
    }
    if (label != '출근 확인') return null;
    final slot = a['slot'] as Map? ?? const {};
    final begins = DateTime.tryParse(
      '${slot['work_date']}T${slot['start_time']}:00Z',
    )?.subtract(const Duration(hours: 9));
    final now = DateTime.now().toUtc();
    if (begins != null && now.isAfter(begins.add(const Duration(minutes: 5)))) {
      return AriSay(
        mood: IljuiMood.worried,
        motion: IljuiMotion.shake,
        text: '${_hm(now.toIso8601String())}인데 출근 기록이 없어요. 도착했으면 눌러 주세요.',
      );
    }
    return const AriSay(mood: IljuiMood.normal, text: '도착하면 눌러 주세요!');
  }

  String _cardState(Map a) {
    final r = a['record'] as Map? ?? const {};
    if (r['out_at'] != null) return '퇴근';
    if (r['in_at'] != null) return '일하는 중';
    return '출근 전';
  }

  Widget _tab(String label, bool selected, VoidCallback onTap) => Material(
    color: selected ? AppColors.bgCard : AppColors.bgMuted,
    borderRadius: BorderRadius.circular(AppRadius.md),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AppTextStyles.body2.copyWith(
            color: selected ? AppColors.primaryDark : AppColors.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    ),
  );

  Widget _calendar() {
    final first = DateTime(_month.year, _month.month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final offset = first.weekday % 7;
    final rows =
        _active
            .where(
              (a) => ((a['slot'] as Map?)?['work_date']?.toString() ?? '')
                  .startsWith(
                    '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                  ),
            )
            .toList();
    final byDate = <int, List<Map<String, dynamic>>>{};
    for (final a in rows) {
      final day = int.tryParse(
        '${(a['slot'] as Map)['work_date']}'.substring(8, 10),
      );
      if (day != null) byDate.putIfAbsent(day, () => []).add(a);
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '이전 달',
                onPressed: () => _moveMonth(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${_month.year}년 ${_month.month}월',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h3,
                ),
              ),
              IconButton(
                tooltip: '다음 달',
                onPressed: () => _moveMonth(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (_monthLoading) const LinearProgressIndicator(),
          Row(
            children: [
              for (final d in '일월화수목금토'.split(''))
                Expanded(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.caption,
                  ),
                ),
            ],
          ),
          for (var start = 0; start < offset + days; start += 7)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _dayCell(
                      start + col - offset + 1,
                      days,
                      byDate[start + col - offset + 1] ?? const [],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          const Text('최근 14일 전부터 받은 근무만 보여요.', style: AppTextStyles.caption),
        ],
      ),
    );
  }

  Widget _dayCell(int day, int maxDay, List<Map<String, dynamic>> rows) {
    if (day < 1 || day > maxDay) return const SizedBox(height: 66);
    final isToday =
        ariYmd(DateTime(_month.year, _month.month, day)) == ariTodayYmd();
    return InkWell(
      onTap: rows.isEmpty ? null : () => _open(rows.first),
      child: Container(
        constraints: const BoxConstraints(minHeight: 66),
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 1),
        decoration: BoxDecoration(
          color: isToday ? AppColors.bgMuted : null,
          border: const Border(top: BorderSide(color: AppColors.borderSub)),
        ),
        child: Column(
          children: [
            Text('$day', style: AppTextStyles.captionBold),
            for (final a in rows.take(2))
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 3),
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.bgSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  '${(a['slot'] as Map?)?['start_time'] ?? '근무'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                ),
              ),
            if (rows.length > 2)
              Text('+${rows.length - 2}', style: AppTextStyles.caption),
          ],
        ),
      ),
    );
  }

  Widget _timeSummary() {
    final key = '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
    final rows =
        _active
            .where(
              (a) =>
                  ((a['slot'] as Map?)?['work_date']?.toString() ?? '')
                      .startsWith(key) &&
                  (a['record'] as Map?)?['out_at'] != null,
            )
            .toList();
    final minutes = rows.fold<int>(
      0,
      (n, a) => n + _minutes((a['record'] as Map?)?['work_min']),
    );
    final workDays = rows.map((a) => (a['slot'] as Map?)?['work_date']).toSet().length;
    final shops = rows.map((a) => a['company_name']).toSet().length;
    final streak = _minutes(widget.streak['count']);
    // 돈은 사장님 확인·시급 확인된 근무만 서버가 pay_krw로 준다(스위치 꺼져 있으면 늘 비어 있음, 12-07 앱 총괄)
    final paid = rows.map((a) => (a['record'] as Map?)?['pay_krw']).whereType<num>();
    final pay = paid.fold<num>(0, (n, v) => n + v).round();
    final waiting = rows.where((a) => (a['record'] as Map?)?['owner_ok_at'] == null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 이번 달 정리(12-07 일주이 순간들) — 알바생 화면엔 아직 금액을 안 보여서 시간·날·가게·연속만
        if (rows.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            decoration: BoxDecoration(
              color: AppColors.bgCard,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Column(
              children: [
                const Iljui(size: 72, mood: IljuiMood.happy, motion: IljuiMotion.pop),
                const SizedBox(height: 6),
                Text('${_month.month}월 정리', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
                if (paid.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('기본급 참고 ${NumberFormat('#,###').format(pay)}원', style: AppTextStyles.h2),
                ],
                if (waiting > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('$waiting건 사장님 확인 기다리는 중', style: AppTextStyles.caption),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _stat('일한 날', '$workDays일')),
                    const SizedBox(width: 7),
                    Expanded(child: _stat('가게', '$shops곳')),
                    if (streak > 0) ...[
                      const SizedBox(width: 7),
                      Expanded(child: _stat('연속 약속', '$streak번')),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        _timeList(rows, minutes),
      ],
    );
  }

  Widget _timeList(List<Map<String, dynamic>> rows, int minutes) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_month.month}월 일한 시간', style: AppTextStyles.h3),
          const SizedBox(height: 8),
          Text(_length(minutes), style: AppTextStyles.h2),
          const Text('퇴근 기록이 있는 근무 기준 · 선택한 달 기록', style: AppTextStyles.body2),
          const SizedBox(height: 12),
          for (final a in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${a['company_name'] ?? '가게'} · ${_when((a['slot'] as Map?)?['work_date'])}',
              ),
              subtitle: Text(
                '일한 시간 ${_length((a['record'] as Map?)?['work_min'])}',
              ),
              onTap: () => _open(a),
            ),
          if (rows.isEmpty)
            const Text('아직 퇴근 기록이 없어요.', style: AppTextStyles.body2),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Container(
    constraints: const BoxConstraints(minHeight: 78),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Column(
      children: [
        Text(value, textAlign: TextAlign.center, style: AppTextStyles.h3),
        Text(label, textAlign: TextAlign.center, style: AppTextStyles.body2),
      ],
    ),
  );
}

/// 일하는 중 경과 — 1분마다 한 번 바뀐다(계속 움직이는 게 아니라 숫자만)
class _Elapsed extends StatelessWidget {
  final Object? inAt;
  const _Elapsed({required this.inAt});

  @override
  Widget build(BuildContext context) {
    final start = DateTime.tryParse(inAt?.toString() ?? '');
    if (start == null) return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: Stream<void>.periodic(const Duration(minutes: 1)),
      builder: (_, __) {
        final m = DateTime.now().difference(start).inMinutes.clamp(0, 24 * 60);
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '일한 지 ${m < 60 ? '$m분' : '${m ~/ 60}시간 ${m % 60}분'}',
            style: AppTextStyles.h3.copyWith(color: const Color(0xFF047857)),
          ),
        );
      },
    );
  }
}
