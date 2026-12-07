import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import 'ari_assignment_screen.dart';
import 'ari_attendance_ui.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/services/attendance_checkin.dart';
import '../../data/services/work_confirmation_service.dart';
import '../chat/checkin_request_sheet.dart';

int _minutes(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _length(Object? value) {
  final minutes = _minutes(value);
  return minutes <= 0 ? '—' : ariMinutes(minutes);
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
      // [갈게요] 뒤에도 남긴다 — [못 가요]가 사라져 못 가게 돼도 알릴 길이 없었다(12-07 퍼널)
      if (a['status'] == 'active' &&
          a['answer'] != 'no' &&
          (a['slot'] as Map?)?['work_date'] == date)
        return a;
    }
    return null;
  }

  Future<void> _answerTomorrow(Map<String, dynamic> a, bool yes) async {
    if (_busy) return;
    // 채용 근무도 여기서 바로 — 채팅엔 이제 전날 확인 버튼이 없다(12-07 대표 "채팅에서는 제안과 수락 이것만")
    final cid = (a['confirmation_id'] as num?)?.toInt();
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
      if (cid != null) {
        await WorkConfirmationService.updateStatus(cid, yes ? 'day_before_confirmed' : 'cancelled');
      } else {
        await AriService.answer(_minutes(a['id']), yes);
      }
      if (yes && mounted)
        showIljuiSnack(context, IljuiMood.fight, '좋아요! 내일 만나요.\n사장님께 알렸어요.');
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
    if (a['checkin_pending'] == true) return;
    // 채용으로 생긴 근무도 여기서 바로 — 채팅으로 넘겨 한 번 더 누르게 했다(12-07 퍼널 06b·07a)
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
    if (a['confirmation_id'] != null) return _checkinHired(a);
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

  /// 채용 근무 출근: 채팅과 같은 위치 확인 → 안 되면 '위치 다시 확인 / 사장님께 출근 요청'
  Future<void> _checkinHired(Map a) async {
    final jobId = ((a['slot'] as Map?)?['job_id'] as num?)?.toInt();
    final cid = (a['confirmation_id'] as num?)?.toInt();
    if (jobId == null || cid == null) return _chat(a);
    void say(String text) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }

    setState(() => _busy = true);
    try {
      while (mounted) {
        final r = await attendanceCheckinHere(jobId: jobId, confirmationId: cid);
        if (!mounted) return;
        if (r.ok) {
          HapticFeedback.lightImpact();
          say('출근으로 남겼어요.');
          break;
        }
        if (r.reason == null) {
          say(r.message ?? '출근을 남기지 못했어요. 다시 눌러 주세요.');
          return;
        }
        final act = await showCheckinFailSheet(context, settings: r.settings);
        if (!mounted || act == null) return;
        if (act == CheckinFailAction.settings) {
          await Geolocator.openAppSettings();
          return;
        }
        if (act == CheckinFailAction.measure) continue;
        await WorkConfirmationService.requestCheckinById(cid, r.reason!);
        say('사장님께 출근 확인을 요청했어요.');
        break;
      }
      await widget.onChanged();
    } catch (e) {
      say(e is WorkConfirmationException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _slotMin(Map slot) {
    int? hm(Object? v) {
      final p = '$v'.split(':');
      if (p.length < 2) return null;
      final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
      return h == null || m == null ? null : h * 60 + m;
    }

    final s = hm(slot['start_time']), e = hm(slot['end_time']);
    if (s == null || e == null) return 0;
    return e > s ? e - s : e + 1440 - s;
  }

  // '0.2시간'과 '10분'이 한 화면에 섞였다 — 시간·분 하나로(12-07 퍼널 09b)
  String _hours(int minutes) => minutes <= 0 ? '0시간' : ariMinutes(minutes);

  List<Map<String, dynamic>> _doneRows() {
    final key = '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
    return _active
        .where(
          (a) =>
              ((a['slot'] as Map?)?['work_date']?.toString() ?? '').startsWith(
                key,
              ) &&
              (a['record'] as Map?)?['out_at'] != null,
        )
        .toList();
  }

  Widget _record(Map a, {required bool first}) {
    final slot = a['slot'] as Map? ?? const {};
    final record = a['record'] as Map? ?? const {};
    final state = record['state'];
    final inAt = record['in_at'], outAt = record['out_at'];
    final missing = inAt != null && outAt == null && state == 'needs_check';
    final bad = missing || state == 'needs_check' || state == 'disputed';
    final past = '${slot['work_date'] ?? ''}'.compareTo(ariTodayYmd()) < 0;
    final (label, tone) =
        missing
            ? ('퇴근 비었어요', AppTone.orange)
            : bad
            ? ('확인 필요', AppTone.orange)
            : state == 'confirmed'
            ? ('확정', AppTone.green)
            : inAt != null && outAt == null
            ? ('일하는 중', AppTone.green)
            : inAt == null && outAt == null
            ? (past ? '기록 없음' : '예정', AppTone.gray)
            : ('확인 중', AppTone.gray);
    final meta =
        inAt == null
            ? '${slot['start_time'] ?? ''}–${slot['end_time'] ?? ''} 예정'
            : outAt == null
            ? '${_hm(inAt)} 출근 · 퇴근 전'
            : '${_hm(inAt)} – ${_hm(outAt)} · ${_length(record['work_min'])}';
    return AppRow(
      divider: !first,
      onTap: () => _open(a, missing: missing),
      leading: SizedBox(
        width: 58,
        child: Text(
          _when(slot['work_date']),
          style: KitText.name.copyWith(fontSize: 13),
        ),
      ),
      title: '${a['company_name'] ?? '가게'}',
      subtitle: meta,
      trailing: AppStatusChip(label, tone: tone),
    );
  }

  Widget _head() {
    final minutes = _doneRows().fold<int>(
      0,
      (n, a) => n + _minutes((a['record'] as Map?)?['work_min']),
    );
    return Row(
      children: [
        IconButton(
          tooltip: '이전 달',
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(),
          onPressed: () => _moveMonth(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                text:
                    '${_month.year}.${_month.month.toString().padLeft(2, '0')}',
                children: const [
                  TextSpan(text: ' ▾', style: TextStyle(fontSize: 12)),
                ],
              ),
              style: KitText.big.copyWith(fontSize: 20),
            ),
          ),
        ),
        IconButton(
          tooltip: '다음 달',
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(),
          onPressed: () => _moveMonth(1),
          icon: const Icon(Icons.chevron_right),
        ),
        const Spacer(),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('이번 달 일한 시간', style: KitText.label),
            Text(_hours(minutes), style: KitText.value.copyWith(fontSize: 16)),
          ],
        ),
      ],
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
    final shown = (_expanded ? records : records.take(4)).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(),
          if (_monthLoading) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          AppSegment<bool>(
            items: const [(false, '달력'), (true, '일한 시간')],
            value: _payTab,
            onChanged: (v) => setState(() => _payTab = v),
          ),
          const SizedBox(height: 12),
          if (!_payTab && next != null) _clockCard(next),
          if (!_payTab && tomorrow != null) _tomorrowCard(tomorrow),
          if (!_payTab) ...[
            Row(
              children: [
                Expanded(
                  child: _stat(
                    '이번 주 일한 시간',
                    _hours(_minutes(widget.week['work_min'])),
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
            AppCard(
              title: '근무 기록',
              trailing: const Text('최근 14일', style: KitText.meta),
              children: [
                for (var i = 0; i < shown.length; i++)
                  _record(shown[i], first: i == 0),
                if (records.length > 4) ...[
                  const SizedBox(height: 6),
                  AppGrayButton(
                    label: _expanded ? '접기' : '전체 기록 보기',
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
                ],
              ],
            ),
          ],
          if (_payTab) _timeSummary(),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  Widget _clockCard(Map<String, dynamic> next) {
    final slot = next['slot'] as Map? ?? const {};
    final record = next['record'] as Map? ?? const {};
    final today = ariTodayYmd();
    final date = slot['work_date'] == today ? '오늘' : _when(slot['work_date']);
    final say = _ariSay(next);
    final action = _actionLabel(next);
    final working = action == '퇴근했어요';
    // 위치 밖 '출근 요청'을 보낸 뒤 — 사장님 답 기다림(12-07 퍼널 06e)
    final waiting = next['checkin_pending'] == true && record['in_at'] == null;
    final state = waiting ? '확인 기다림' : _cardState(next);
    final hasPlace = slot['place'] != null || slot['address'] != null;
    final place = [
      slot['address'] ?? slot['place'],
      slot['contact'],
      slot['memo'],
    ].whereType<String>().join(' · ');
    final meta =
        record['out_at'] != null
            ? '출근 ${_hm(record['in_at'])} · 퇴근 ${_hm(record['out_at'])}'
            : record['in_at'] != null
            ? '출근 ${_hm(record['in_at'])} · 퇴근 예정 ${slot['end_time'] ?? '—'}'
            : '출근 예정 ${slot['start_time'] ?? '—'} · 퇴근 예정 ${slot['end_time'] ?? '—'}';
    // 출근하면 카드가 연한 초록으로 차오른다(12-07 일주이 순간들)
    return AnimatedContainer(
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOut,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: working ? const Color(0xFFECFDF5) : AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (say != null) ...[say, const SizedBox(height: 14)],
          Row(
            children: [
              AppStatusChip(
                state,
                tone: working ? AppTone.green : waiting ? AppTone.orange : AppTone.gray,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${next['company_name'] ?? '가게'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KitText.meta,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (working && record['in_at'] != null)
            _Elapsed(inAt: record['in_at'])
          else
            Text(
              '$date ${slot['start_time'] ?? '—'}–${slot['end_time'] ?? '—'}',
              style: KitText.big.copyWith(fontSize: 24),
            ),
          const SizedBox(height: 2),
          Text(meta, style: KitText.meta),
          const SizedBox(height: 14),
          AppPrimaryButton(
            label: waiting ? '사장님 확인 기다려요' : action == '출근 확인' ? '출근했어요' : action,
            onPressed: _busy || waiting ? null : () => _act(next),
          ),
          if (record['out_at'] != null) ...[
            const SizedBox(height: 8),
            AppGrayButton(label: '시간이 달라요', onPressed: () => _open(next)),
          ],
          if (hasPlace)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '현장 안내 · $place',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KitText.meta,
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (hasPlace) ...[
                Expanded(
                  child: AppGrayButton(
                    label: '길찾기',
                    onPressed: () async {
                      final url = Uri.https('www.google.com', '/maps/dir/', {
                        'api': '1',
                        'destination': '${slot['address'] ?? slot['place']}',
                      });
                      if (!await launchUrl(
                            url,
                            mode: LaunchMode.externalApplication,
                          ) &&
                          mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('지도를 열 수 없어요.')),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: AppGrayButton(label: '채팅', onPressed: () => _chat(next)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tomorrowCard(Map<String, dynamic> tomorrow) {
    final slot = tomorrow['slot'] as Map? ?? const {};
    // 채용 근무는 근무 약속 상태로 답했는지 본다(배정 answer는 채용 때 이미 yes)
    final answered = tomorrow['confirmation_id'] != null
        ? !const {'accepted', 'scheduled'}.contains(tomorrow['work_status'])
        : tomorrow['answer'] == 'yes';
    if (answered) {
      return AppCard(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '내일 ${_when(slot['work_date'])} 가기로 했어요',
                  style: KitText.meta,
                ),
              ),
              AppTextLink(
                '못 가게 됐어요',
                gray: true,
                onPressed: _busy ? null : () => _answerTomorrow(tomorrow, false),
              ),
            ],
          ),
        ],
      );
    }
    return AppCard(
      children: [
        AriSay(
          mood: IljuiMood.normal,
          size: 48,
          text: '내일 ${_when(slot['work_date'])} · 오실 수 있어요?',
        ),
        const SizedBox(height: 10),
        Text(
          '${tomorrow['company_name'] ?? '가게'} · ${slot['start_time'] ?? '—'}–${slot['end_time'] ?? '—'}',
          style: KitText.meta,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AppGrayButton(
                label: '못 가요',
                onPressed:
                    _busy ? null : () => _answerTomorrow(tomorrow, false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppPrimaryButton(
                label: '갈게요',
                onPressed: _busy ? null : () => _answerTomorrow(tomorrow, true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 출근 카드 일주이 한마디: 출근 전 기본 · 일하는 중 화이팅 · 시작 지나 기록 없음 걱정(결근 아님, 혼내지 않는다)
  Widget? _ariSay(Map a) {
    final label = _actionLabel(a);
    if (a['checkin_pending'] == true && (a['record'] as Map?)?['in_at'] == null) {
      return const AriSay(mood: IljuiMood.normal, text: '사장님께 출근 확인을 요청했어요. 확인하면 바로 바뀌어요.');
    }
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

  Widget _calendar() {
    final first = DateTime(_month.year, _month.month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final offset = first.weekday - 1; // 월요일 시작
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
    final shops = rows.map((a) => '${a['company_name'] ?? '가게'}').toSet();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 12),
      children: [
        Row(
          children: [
            for (final d in '월화수목금토일'.split(''))
              Expanded(
                child: Text(
                  d,
                  textAlign: TextAlign.center,
                  style: KitText.label,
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
        if (shops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                for (final s in shops)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppPersonDot(name: s),
                      const SizedBox(width: 4),
                      Text(s, style: KitText.meta),
                    ],
                  ),
              ],
            ),
          ),
      ],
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
        child: Column(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isToday ? AppColors.primary : null,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$day',
                style: KitText.meta.copyWith(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                  color: isToday ? Colors.white : AppColors.textBody,
                ),
              ),
            ),
            for (final a in rows.take(2))
              Builder(
                builder: (_) {
                  final (ink, fill) = personColor(
                    null,
                    '${a['company_name'] ?? '가게'}',
                  );
                  final rec = a['record'] as Map? ?? const {};
                  final min =
                      rec['out_at'] != null
                          ? _minutes(rec['work_min'])
                          : _slotMin(a['slot'] as Map? ?? const {});
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 3),
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    // 칸이 좁아 '3시간 35분'이 '3시간 …'으로 잘렸다(갤럭시 12-07) → 시간·분 두 줄
                    child: Text(
                      min > 0 ? _hours(min).replaceFirst(' ', '\n') : '근무',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  );
                },
              ),
            if (rows.length > 2)
              Text('+${rows.length - 2}', style: KitText.label),
          ],
        ),
      ),
    );
  }

  Widget _timeSummary() {
    final rows = _doneRows();
    final minutes = rows.fold<int>(
      0,
      (n, a) => n + _minutes((a['record'] as Map?)?['work_min']),
    );
    final workDays =
        rows.map((a) => (a['slot'] as Map?)?['work_date']).toSet().length;
    final shops = rows.map((a) => a['company_name']).toSet().length;
    final streak = _minutes(widget.streak['count']);
    // 돈은 사장님 확인·시급 확인된 근무만 서버가 pay_krw로 준다(스위치 꺼져 있으면 늘 비어 있음, 12-07 앱 총괄)
    final paid =
        rows.map((a) => (a['record'] as Map?)?['pay_krw']).whereType<num>();
    final pay = paid.fold<num>(0, (n, v) => n + v).round();
    final waiting =
        rows.where((a) => (a['record'] as Map?)?['owner_ok_at'] == null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 이번 달 정리(12-07 일주이 순간들) — 알바생 화면엔 아직 금액을 안 보여서 시간·날·가게·연속만
        if (rows.isNotEmpty)
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            children: [
              const Center(
                child: Iljui(
                  size: 72,
                  mood: IljuiMood.happy,
                  motion: IljuiMotion.pop,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_month.month}월 정리',
                textAlign: TextAlign.center,
                style: AppTextStyles.body2.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (paid.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '기본급 참고 ${NumberFormat('#,###').format(pay)}원',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h2,
                ),
              ],
              if (waiting > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '$waiting건 사장님 확인 기다리는 중',
                    textAlign: TextAlign.center,
                    style: KitText.meta,
                  ),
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
        _timeList(rows, minutes),
      ],
    );
  }

  Widget _timeList(List<Map<String, dynamic>> rows, int minutes) {
    final byShop = <String, List<Map<String, dynamic>>>{};
    for (final a in rows) {
      byShop.putIfAbsent('${a['company_name'] ?? '가게'}', () => []).add(a);
    }
    return AppCard(
      children: [
        Text('${_month.month}월 · 퇴근 기록이 있는 근무', style: KitText.meta),
        const SizedBox(height: 4),
        Text(_length(minutes), style: KitText.big),
        const SizedBox(height: 6),
        for (final e in byShop.entries)
          AppRow(
            divider: true,
            onTap: () => _open(e.value.first),
            leading: AppPersonAvatar(e.key, size: 32),
            title: e.key,
            trailing: Text(
              '${_hours(e.value.fold<int>(0, (n, a) => n + _minutes((a['record'] as Map?)?['work_min'])))} · ${e.value.map((a) => (a['slot'] as Map?)?['work_date']).toSet().length}일',
              style: KitText.value,
            ),
            chevron: true,
          ),
        if (rows.isEmpty) const Text('아직 퇴근 기록이 없어요.', style: KitText.meta),
      ],
    );
  }

  Widget _stat(String label, String value) => Container(
    constraints: const BoxConstraints(minHeight: 78),
    margin: const EdgeInsets.only(bottom: 10),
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
        return Text(
          m < 60 ? '$m분' : '${m ~/ 60}시간 ${m % 60}분',
          style: KitText.big.copyWith(
            fontSize: 30,
            color: const Color(0xFF047857),
          ),
        );
      },
    );
  }
}
