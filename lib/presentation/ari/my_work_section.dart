import 'package:flutter/material.dart';

import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_board_service.dart';
import 'work_tab/work_colors.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_ui.dart';
import 'ari_assignment_screen.dart';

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
  const MyWorkSection({
    super.key,
    required this.assignments,
    required this.week,
    required this.onChanged,
  });

  @override
  State<MyWorkSection> createState() => _MyWorkSectionState();
}

class _MyWorkSectionState extends State<MyWorkSection> {
  bool _expanded = false;
  bool _busy = false;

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
    if (widget.assignments.isEmpty) return const SizedBox.shrink();
    final next = _next;
    final records = [...widget.assignments]..sort(
      (a, b) => '${(b['slot'] as Map?)?['work_date'] ?? ''}'.compareTo(
        '${(a['slot'] as Map?)?['work_date'] ?? ''}',
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (next != null)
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
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.bgCard,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('다음 근무', style: AppTextStyles.body2),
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
          _calendarAndPay(),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(child: Text('내 근무 기록', style: AppTextStyles.h3)),
              Text('최근', style: AppTextStyles.body2),
            ],
          ),
          const SizedBox(height: 8),
          for (final a in (_expanded ? records : records.take(4))) _record(a),
          if (records.length > 4)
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

  Widget _calendarAndPay() {
    final today = DateTime.parse(ariTodayYmd());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final active = widget.assignments.where(
      (a) =>
          a['status'] == 'active' &&
          a['answer'] != 'no' &&
          (a['replaces_id'] == null || a['answer'] == 'yes'),
    );
    final month =
        active.where((a) {
          final date = a['slot']['work_date'] as String? ?? '';
          return date.startsWith(ariYmd(today).substring(0, 7)) &&
              date.compareTo(ariYmd(today)) <= 0;
        }).toList();
    final amounts =
        month
            .map((a) => confirmedBase(a['record'] ?? {}))
            .whereType<int>()
            .toList();
    final sites = active.map((a) => a['slot']['place']).toSet().toList();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('이번 주', style: AppTextStyles.h3),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 7; i++)
                  Builder(
                    builder: (_) {
                      final date = monday.add(Duration(days: i)),
                          rows = active.where(
                            (a) => a['slot']['work_date'] == ariYmd(date),
                          );
                      return SizedBox(
                        width: 62,
                        child: Column(
                          children: [
                            Text(
                              "${'월화수목금토일'[i]} ${date.day}",
                              style: AppTextStyles.body2,
                            ),
                            if (rows.isEmpty)
                              const Text('쉼', style: AppTextStyles.caption),
                            for (final a in rows)
                              Container(
                                margin: const EdgeInsets.all(2),
                                padding: const EdgeInsets.all(3),
                                color:
                                    workFills[(a['slot']['color_idx'] ??
                                            sites.indexOf(a['slot']['place'])) %
                                        4],
                                child: Text(
                                  a['slot']['place'] ??
                                      a['company_name'] ??
                                      '근무',
                                  style: AppTextStyles.caption,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('이번 달 기본급 참고', style: AppTextStyles.h3),
          if (today.day > 15)
            const Text('최근 14일 전부터 조회한 기록 기준', style: AppTextStyles.body2),
          Text(
            [
              "일한 날 ${month.where((a) => a['record']?['in_at'] != null || _minutes(a['record']?['work_min']) > 0).map((a) => a['slot']['work_date']).toSet().length}일",
              ariMinutes(
                month.fold<int>(
                  0,
                  (n, a) => n + _minutes(a['record']?['work_min']),
                ),
              ),
              if (amounts.isNotEmpty)
                "${NumberFormat('#,###').format(amounts.fold<int>(0, (a, b) => a + b))}원",
              '계산 안 된 ${month.length - amounts.length}건',
            ].join(' · '),
            style: AppTextStyles.body2,
          ),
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
