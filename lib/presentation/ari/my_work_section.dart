import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import 'ari_assignment_screen.dart';
import 'arrival_prompt.dart';
import 'ari_attendance_ui.dart';
import '../contract/contract_change_screen.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/services/attendance_checkin.dart';
import '../../data/services/work_confirmation_service.dart';
import '../chat/checkin_request_sheet.dart';
import '../widgets/albailju_common.dart';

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

/// 시간 범위 — 밤샘은 '22:00–다음 날 06:00'(12-08 대표)
String _span(Map slot) {
  final s = '${slot['start_time'] ?? '—'}', e = '${slot['end_time'] ?? '—'}';
  return e != '—' && e.compareTo(s) <= 0 ? '$s–다음 날 $e' : '$s–$e';
}

/// 앞 근무 끝 → 다음 근무 시작 사이(분). 겹치면 음수, 순서가 거꾸로이거나 시간을 모르면 null
int? shiftGap(Map before, Map after) {
  DateTime? at(Map s, String k) => DateTime.tryParse('${s['work_date']}T${s[k]}:00Z');
  final b0 = at(before, 'start_time'), a0 = at(after, 'start_time');
  var b1 = at(before, 'end_time');
  if (b0 == null || a0 == null || b1 == null || a0.isBefore(b0)) return null;
  if (!b1.isAfter(b0)) b1 = b1.add(const Duration(days: 1));
  return a0.difference(b1).inMinutes;
}

/// 가게 이름 + 현장 — 단기를 여러 곳 다니면 어느 가게인지 헷갈린다(12-08 대표)
String _shop(Map a) => [a['company_name'] ?? '가게', a['site_name']]
    .where((s) => s != null && '$s'.isNotEmpty)
    .join(' ');

/// 고정(매주 근무표·장기 공고) / 하루(단기) — 서버 term, 옛 서버면 근무표 유무로
bool _isFixed(Map a) =>
    a['term'] == 'fixed' ||
    (a['term'] == null && (a['slot'] as Map?)?['schedule_id'] != null);
String _date(Map a) => '${(a['slot'] as Map?)?['work_date'] ?? ''}';

/// 내일 근무에 답했나 — 채용 근무는 근무 약속 상태로(배정 answer는 채용 때 이미 yes)
bool _answered(Map a) =>
    a['confirmation_id'] != null
        ? !const {'accepted', 'scheduled'}.contains(a['work_status'])
        : a['answer'] == 'yes';

/// 내 근무 화면의 지금 — 시험에서만 고정한다(자정 무렵에 돌리면 23시간 일한 것으로 찍혔다)
@visibleForTesting
DateTime Function() myWorkNow = DateTime.now;

/// 한 근무의 상태: ok 확정 · waiting 확인 중 · missing 퇴근 빠짐 · check 확인 필요 · working 일하는 중
/// · ask 내일 답해 주세요 · plan 예정 · none 기록 없음(회색 — 결근으로 단정하지 않는다)
String _kindOf(Map a) {
  final r = a['record'] as Map? ?? const {};
  final st = r['state'];
  if (st == 'confirmed') return 'ok';
  if (st == 'needs_check') {
    if (r['in_at'] != null && r['out_at'] == null) return 'missing';
    if (r['in_at'] == null && r['out_at'] == null) return 'none';
    return 'check';
  }
  if (st == 'disputed') return 'check';
  if (st == 'waiting') return 'waiting';
  if (st == 'working') return 'working';
  final tomorrow = ariYmd(
    myWorkNow().toUtc().add(const Duration(hours: 9, days: 1)),
  );
  if (_date(a) == tomorrow && !_answered(a)) return 'ask';
  return 'plan';
}

/// 상태별 (기록 줄 이름, 바탕, 글자, 테두리) — 시안 design/2026-12-08-my-work-heavy
const _green = (Color(0xFFE8F7F0), Color(0xFF0B7A55));
const _orange = (Color(0xFFFDF1DF), Color(0xFFB45309));
(String, Color, Color, Color?) _look(String kind) => switch (kind) {
  'ok' => ('확정', _green.$1, _green.$2, null),
  'working' => ('일하는 중', _green.$1, _green.$2, null),
  // 상태 칩은 회색·초록·주황만 — 파랑은 누르는 것처럼 보였다(DESIGN 상태 칩, 12-15 디자인 점검)
  'waiting' => ('확인 중', AppColors.bgMuted, AppColors.textBody, null),
  'missing' => ('퇴근 기록 없음', _orange.$1, _orange.$2, const Color(0xFFFFD9B5)),
  'check' => ('확인 필요', _orange.$1, _orange.$2, const Color(0xFFFFD9B5)),
  'ask' => ('답해 주세요', Colors.white, _orange.$2, _orange.$2),
  'plan' => ('예정', Colors.white, AppColors.textSecondary, AppColors.border),
  _ => ('기록 없음', const Color(0xFFF2F3F6), const Color(0xFF6B7684), null),
};
const _kindOrder = ['missing', 'check', 'ask', 'waiting', 'working', 'plan', 'ok', 'none'];

/// 알바생 내 근무 — 많이 일해도 한눈에(12-08 대표 승인 시안)
/// 근무표는 선택한 날의 일정과 변경 요청을 먼저, 매주 반복하는 조건은 아래에 둔다.
class MyWorkSection extends StatefulWidget {
  final List<Map<String, dynamic>> assignments;
  final Map week;
  final Future<void> Function() onChanged;
  final Future<Map<String, dynamic>> Function(DateTime month)? loadMonth;

  /// 서버 /api/ari/me streak{count, week_days} — 연속 기록(12-07)
  final Map streak;

  /// 근무 달력 화면 — 달력만 크게(12-08 대표 "캘린더 확대"). 내 근무에는 한 주만 보인다
  final bool calendarOnly;

  /// 'clock' 출퇴근 · 'plan' 근무표 · 'pay' 급여(12-25 #2265). 고른 달·날짜는 보기를 바꿔도 남는다
  final String view;
  final String? initialDate;
  final String initialTerm;
  const MyWorkSection({
    super.key,
    required this.assignments,
    required this.week,
    required this.onChanged,
    this.loadMonth,
    this.streak = const {},
    this.calendarOnly = false,
    this.view = 'clock',
    this.initialDate,
    this.initialTerm = 'all',
  });

  @override
  State<MyWorkSection> createState() => _MyWorkSectionState();
}

class _MyWorkSectionState extends State<MyWorkSection> {
  bool _busy = false;
  List<Map<String, dynamic>>? _monthAssignments;
  bool _monthLoading = false;
  bool _monthFailed = false;
  int _monthRequest = 0;
  String _term = 'all'; // all · fixed · day
  String? _shopSel; // 가게 하나만 보기
  String _sel = ariTodayYmd(); // 달력에서 고른 날
  final _opened = {'wait': true, 'next': true, 'done': false};
  final _more = <String>{};
  // 가게 색 — 이름 해시(6색)는 겹쳐서 가게 이름 순서대로 나눠 준다
  Map<String, Color> _inks = const {};
  Color _shopInk(Map a) => _inks[_shop(a)] ?? personColor(null, _shop(a)).$1;
  late DateTime _month = DateTime(
    myWorkNow().toUtc().add(const Duration(hours: 9)).year,
    myWorkNow().toUtc().add(const Duration(hours: 9)).month,
  );

  @override
  void initState() {
    super.initState();
    _term = widget.initialTerm;
    final selected = DateTime.tryParse(widget.initialDate ?? '');
    if (selected != null) {
      _month = DateTime(selected.year, selected.month);
      _sel = ariYmd(selected);
    }
    // 기본 목록은 14일 전부터라 이번 달 합계가 모자란다 — 이번 달 전체를 따로 받는다
    _loadMonth(_month);
  }

  /// 이번 달 목록 + 최근·앞으로 목록을 id로 합친다(최근 목록이 더 새것)
  List<Map<String, dynamic>> get _all {
    final byId = <Object?, Map<String, dynamic>>{};
    for (final a in [...?_monthAssignments, ...widget.assignments]) {
      byId[a['id']] = a;
    }
    return byId.values
        .where(
          (a) =>
              a['status'] == 'active' &&
              a['answer'] != 'no' &&
              (a['replaces_id'] == null || a['answer'] == 'yes'),
        )
        .toList();
  }

  bool _keep(Map a) =>
      (_term == 'all' || _isFixed(a) == (_term == 'fixed')) &&
      (_shopSel == null || _shop(a) == _shopSel);

  String get _monthKey =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  Future<void> _loadMonth(DateTime month) async {
    final request = ++_monthRequest;
    setState(() {
      _monthLoading = true;
      _monthFailed = false;
    });
    try {
      final data =
          await (widget.loadMonth?.call(month) ??
              AriService.meSummary(month: month));
      if (mounted && request == _monthRequest) {
        setState(
          () =>
              _monthAssignments =
                  (data['assignments'] as List? ?? [])
                      .whereType<Map>()
                      .map((row) => Map<String, dynamic>.from(row))
                      .toList(),
        );
      }
    } catch (_) {
      if (mounted && request == _monthRequest) setState(() => _monthFailed = true);
    } finally {
      if (mounted && request == _monthRequest) setState(() => _monthLoading = false);
    }
  }

  Future<void> _selectDate(DateTime date) async {
    final month = DateTime(date.year, date.month);
    final changed = month != _month;
    setState(() {
      if (changed) {
        _month = month;
        _monthAssignments = null;
        _shopSel = null;
      }
      _sel = ariYmd(date);
    });
    if (changed) await _loadMonth(month);
  }

  Future<void> _moveMonth(int delta) =>
      _selectDate(DateTime(_month.year, _month.month + delta));

  Widget _retryMonth() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(children: [
      const Expanded(child: Text('일부 근무가 빠졌을 수 있어요.', style: KitText.meta)),
      TextButton(onPressed: () => _loadMonth(_month), child: const Text('다시 시도')),
    ]),
  );

  /// 기록이 바뀌면 최근 목록과 보고 있는 달을 같이 새로
  Future<void> _changed() async {
    await widget.onChanged();
    if (mounted) await _loadMonth(_month);
  }


  Iterable<Map<String, dynamic>> get _tomorrow sync* {
    final date = ariYmd(
      myWorkNow().toUtc().add(const Duration(hours: 9, days: 1)),
    );
    for (final a in widget.assignments) {
      // [갈게요] 뒤에도 남긴다 — [못 가요]가 사라져 못 가게 돼도 알릴 길이 없었다(12-07 퍼널)
      if (a['status'] == 'active' &&
          a['answer'] != 'no' &&
          a['time_mismatch'] != true &&
          (a['slot'] as Map?)?['work_date'] == date) {
        yield a;
      }
    }
  }

  Future<void> _depart(Map a) async {
    if (_busy || arrivalPrompt(a) != '출발해요') return;
    setState(() => _busy = true);
    try {
      await WorkConfirmationService.updateStatus((a['confirmation_id'] as num).toInt(), 'day_of_confirmed');
      if (mounted) showIljuiSnack(context, IljuiMood.fight, '출발을 알렸어요. 도착하면 출근도 기록해 주세요.');
      if (mounted) await _changed();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answerTomorrow(Map<String, dynamic> a, bool yes) async {
    if (_busy) return;
    // 채용 근무도 여기서 바로 — 채팅엔 이제 전날 확인 버튼이 없다(12-07 대표 "채팅에서는 제안과 수락 이것만")
    final cid = (a['confirmation_id'] as num?)?.toInt();
    if (!yes) {
      final ok = await showAriChoiceSheet(
        context,
        title: '못 간다고 할까요?',
        // 채용 확정 근무는 확정 뒤 취소라 감점이 있다 — 근무표 직원 답변만 감점 없음(12-16)
        message: cid != null
            ? '사장님께 알려요. 수락 뒤 취소하면 매너 점수 3점, 활동 점수 15점이 깎여요.'
            : '사장님께 알려요. 결근으로 남지 않아요.',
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
      await _changed();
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
    final today = myWorkNow().toUtc().add(const Duration(hours: 9));
    final ymd =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    // 밤을 넘기는 근무(전날 시작, 아직 일하는 중)도 '다음 근무'로 잡아야 [퇴근했어요]가 보인다
    final yesterday = ariYmd(today.subtract(const Duration(days: 1)));
    final rows =
        widget.assignments.where((a) {
            final slot = a['slot'] as Map? ?? const {};
            final record = a['record'] as Map? ?? const {};
            final working = record['in_at'] != null && record['out_at'] == null;
            // 어제 퇴근을 안 찍은 기록은 '내가 할 일'에 있다 — 오늘 근무 자리를 빼앗지 않는다(12-25 Codex)
            return a['status'] == 'active' &&
                !(_kindOf(a) == 'missing' && _date(a).compareTo(ymd) < 0) &&
                a['answer'] != 'no' &&
                (a['replaces_id'] == null || a['answer'] == 'yes') &&
                (slot['work_date']?.toString() ?? '').compareTo(working ? yesterday : ymd) >= 0 &&
                record['owner_ok_at'] == null;
          }).toList()
          ..sort((a, b) {
            final sa = a['slot'] as Map? ?? const {};
            final sb = b['slot'] as Map? ?? const {};
            return '${sa['work_date']} ${sa['start_time']}'.compareTo(
              '${sb['work_date']} ${sb['start_time']}',
            );
          });
    // 같은 날 두 곳: 앞 근무를 퇴근했으면 아직 안 끝난 다음 현장이 먼저다(사장님 확인 전인 앞 근무가 카드를 잡고 있었다)
    // 지금 일하는 근무(밤샘 포함) → 오늘 남은 근무 → 오늘 퇴근이 빠진 근무 순
    final notOut = rows.where((a) => (a['record'] as Map?)?['out_at'] == null);
    final open = notOut.where((a) => _kindOf(a) == 'working').firstOrNull ??
        notOut.where((a) => _kindOf(a) != 'missing').firstOrNull ??
        notOut.firstOrNull;
    if (open != null && (_date(open) == ymd || _kindOf(open) == 'working')) return open;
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
    final now = myWorkNow().toUtc();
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
    await _changed();
  }

  Future<void> _chat(Map a, {String? draft}) async {
    if (!await openAriWorkChat(context, a, draft: draft) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('채팅 목록에서 이 가게 채팅을 열어 주세요.')));
    }
    await _changed();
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
        await _changed();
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
      await _changed();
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
      await _changed();
    } catch (e) {
      say(e is WorkConfirmationException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // '0.2시간'과 '10분'이 한 화면에 섞였다 — 시간·분 하나로(12-07 퍼널 09b)
  String _hours(int minutes) => minutes <= 0 ? '0시간' : ariMinutes(minutes);

  @override
  Widget build(BuildContext context) {
    if (widget.assignments.isEmpty && _monthAssignments == null) {
      return const SizedBox.shrink();
    }
    final all = _all;
    final names = all.map(_shop).toSet().toList()..sort();
    _inks = {
      for (var i = 0; i < names.length; i++)
        names[i]: personPalette[i % personPalette.length].$1,
    };
    final today = ariTodayYmd();
    final next = _next;
    final showNow =
        next != null &&
        (_date(next) == today || _kindOf(next) == 'working');
    final tomorrow = _tomorrow;
    final mixed = all.any(_isFixed) && all.any((a) => !_isFixed(a));
    final view = all.where(_keep).toList();
    final clock = !widget.calendarOnly && widget.view == 'clock', pay = !widget.calendarOnly && widget.view == 'pay';
    final plan = !clock && !pay;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (clock) ...[
            if (showNow) ...[_clockCard(next), ..._otherToday(next, all)],
            _todo(all),
            for (final shift in tomorrow.where(_answered)) _tomorrowCard(shift),
            if (!showNow) _restDay(all),
            _groups(all, const ['wait', 'done']),
          ],
          if (pay) ..._pay(all),
          if (plan && (mixed || _term != 'all')) ...[
            AppSegment<String>(
              items: const [('all', '전체'), ('fixed', '고정 근무'), ('day', '하루 근무')],
              value: _term,
              onChanged: (v) => setState(() {
                _term = v;
                _shopSel = null;
              }),
            ),
            const SizedBox(height: 10),
          ],
          if (plan) ...[
            if (widget.calendarOnly && !_monthFailed && !_monthLoading) _sum(view),
            _calendar(view, all),
            if (!widget.calendarOnly) _groups(view.where((a) => _date(a) != _sel).toList(), const ['next']),
            if (_term != 'day' && !widget.calendarOnly && !_monthFailed && !_monthLoading) ..._fixedCards(view),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  // 반복 근무 한 건의 변경 요청이 여러 날짜에 걸쳐 있어도 한 번만 제시한다.
  List<Widget> _changeRequests(List<Map<String, dynamic>> rows, {bool selectedDay = false}) {
    final seen = <int>{};
    final items = <Widget>[];
    for (final a in rows) {
      final id = int.tryParse('${a['contract_change_id'] ?? ''}');
      if (id == null || !seen.add(id)) continue;
      items.add(_todoItem(a, '근무시간 변경 요청',
          selectedDay ? '서명 전엔 기존 시간대로 일해요' : '${_long(_date(a))} · 서명 전엔 지금 시간 그대로예요', [
        AppHeadPill('확인하기', onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ContractChangeScreen(id: id, onChat: () => _chat(a)),
          ));
          if (mounted) await _changed();
        }),
      ]));
    }
    return items;
  }

  Widget _todo(List<Map<String, dynamic>> all) {
    final items = <Widget>[];
    final fix = all.where((a) {
      final k = _kindOf(a);
      return k == 'missing' ||
          k == 'check' ||
          (k == 'waiting' && (a['record'] as Map?)?['next'] == 'worker');
    }).toList()..sort((a, b) => _date(a).compareTo(_date(b)));
    for (final a in fix) {
      final slot = a['slot'] as Map? ?? const {};
      final missing = _kindOf(a) == 'missing';
      items.add(
        _todoItem(
          a,
          missing ? '${_long(_date(a))} 퇴근이 비었어요' : '${_long(_date(a))} 기록을 확인해 주세요',
          missing ? '${_span(slot)} · 적으면 사장님이 확인해요' : _span(slot),
          [AppHeadPill(missing ? '퇴근 시간 적기' : '확인하기', onPressed: () => _open(a, missing: missing))],
        ),
      );
    }
    items.addAll(_changeRequests(all));
    for (final a in all) {
      if (a['time_mismatch'] == true && a['status'] == 'active') {
        items.add(_todoItem(a, '근무 시간을 확인해 주세요', '약속과 근무표가 달라요. 사장님과 먼저 확인해 주세요.', [
          AppHeadPill('일정 확인', onPressed: () => _open(a)),
        ]));
      } else if (arrivalPrompt(a) == '출발해요') {
        items.add(_todoItem(a, '오늘 출발하셨나요?', '${_span(a['slot'] as Map)} · 도착하면 출근도 기록해 주세요.', [
          AppHeadPill('출발해요', onPressed: _busy ? null : () => _depart(a)),
        ]));
      }
    }
    for (final t in _tomorrow.where((row) => !_answered(row))) {
      items.add(
        _todoItem(
          t,
          '내일 오실 수 있어요?',
          '${_long(_date(t))} · ${_span(t['slot'] as Map? ?? const {})}',
          [
            AppHeadPill('못 가요', filled: false, onPressed: _busy ? null : () => _answerTomorrow(t, false)),
            const SizedBox(width: 6),
            AppHeadPill('갈게요', onPressed: _busy ? null : () => _answerTomorrow(t, true)),
          ],
        ),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E8),
        border: Border.all(color: const Color(0xFFFFD9B5), width: 1.5),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Iljui(size: 30, mood: IljuiMood.normal, motion: IljuiMotion.pop),
              const SizedBox(width: 8),
              Text(
                '내가 할 일 ${items.length}개',
                style: KitText.name.copyWith(color: const Color(0xFFC2410C), fontWeight: FontWeight.w700),
              ),
            ],
          ),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFFBE3CC)),
            items[i],
          ],
        ],
      ),
    );
  }

  Widget _todoItem(Map a, String text, String small, List<Widget> buttons) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _shopName(a, style: KitText.label.copyWith(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
        const SizedBox(height: 2),
        Text(keepWords(text), style: KitText.name),
        Text(small, maxLines: 2, overflow: TextOverflow.ellipsis, style: KitText.meta),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        // 좁은 화면·큰 글씨: 버튼 옆에서 날짜가 꺾이고 설명이 잘려 버튼을 아랫줄로
        builder: (context, box) => box.maxWidth < 300
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [body, const SizedBox(height: 8), Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons)],
              )
            : Row(children: [Expanded(child: body), const SizedBox(width: 8), ...buttons]),
      ),
    );
  }

  /// 가게 색 점 + 이름(+ 고정/하루 표)
  Widget _shopName(Map a, {TextStyle style = KitText.name, bool tag = false, bool shrink = false}) => Row(
    mainAxisSize: shrink ? MainAxisSize.min : MainAxisSize.max,
    children: [
      Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(right: 6),
        decoration: BoxDecoration(color: _shopInk(a), shape: BoxShape.circle),
      ),
      Flexible(child: Text(_shop(a), maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
      if (tag) ...[const SizedBox(width: 6), _tag(_isFixed(a))],
    ],
  );

  Widget _tag(bool fixed) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F3F6), // 보라는 금지 색(12-15 디자인 점검) — 고정은 글자 진하기로만 구분
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      fixed ? '고정' : '하루',
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: fixed ? AppColors.textPrimary : AppColors.textSecondary,
      ),
    ),
  );

  String _long(String ymd) {
    final d = DateTime.tryParse(ymd);
    if (d == null) return '날짜 미정';
    return '${d.month}월 ${d.day}일(${'월화수목금토일'[d.weekday - 1]})';
  }

  // ── 고정 근무: 가게마다 카드 한 장(규칙 · 이번 달 몇 번 · 확정 시간 · 다음 날짜) ──
  List<Widget> _fixedCards(List<Map<String, dynamic>> all) {
    final byShop = <String, List<Map<String, dynamic>>>{};
    for (final a in all.where(_isFixed)) {
      byShop.putIfAbsent(_shop(a), () => []).add(a);
    }
    final today = ariTodayYmd();
    return [
      for (final rows in byShop.values)
        Builder(
          builder: (_) {
            rows.sort((a, b) => _date(a).compareTo(_date(b)));
            final mo = rows.where((a) => _date(a).startsWith(_monthKey));
            final okMin = mo.where((a) => _kindOf(a) == 'ok').fold<int>(0, (n, a) => n + _workMin(a));
            final nx = rows.where((a) => _date(a).compareTo(today) >= 0 && (a['record'] as Map?)?['in_at'] == null).firstOrNull;
            final rule = rows.reversed.map(_rule).whereType<String>().firstOrNull ?? '장기 근무';
            return AppCard(
              margin: const EdgeInsets.only(bottom: 10),
              children: [
                _shopName(rows.first, style: KitText.name.copyWith(fontSize: 15, fontWeight: FontWeight.w700), tag: true),
                const SizedBox(height: 4),
                Text(rule, style: AppTextStyles.body2),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
                  child: Row(
                    children: [
                      _fs('${_month.month}월', '${mo.length}번'),
                      _fs('확정', _hours(okMin)),
                      _fs('다음', nx == null ? '—' : _when(_date(nx))),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
    ];
  }

  Widget _fs(String label, String value) => Expanded(
    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Column(
      children: [
        Text(label, style: KitText.label),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, maxLines: 1, style: KitText.value.copyWith(fontSize: 15))),
      ],
    )),
  );

  String? _rule(Map a) {
    final s = a['schedule'] as Map?;
    if (s == null) return null;
    final days = '${s['weekdays']}'
        .split(',')
        .map(int.tryParse)
        .whereType<int>()
        .where((d) => d >= 1 && d <= 7)
        .map((d) => '월화수목금토일'[d - 1])
        .join('·');
    if (days.isEmpty) return null;
    final since = DateTime.tryParse('${s['starts_on']}');
    return '매주 $days ${_span(s)}${since == null ? '' : ' · ${since.month}월 ${since.day}일부터'}';
  }

  int _workMin(Map a) {
    final r = a['record'] as Map? ?? const {};
    return r['out_at'] == null ? 0 : _minutes(r['work_min']);
  }

  // ── 숫자 한 줄: 이번 달 일한 시간 + 확정 · 확인 중 · 빠짐 ──
  Widget _sum(List<Map<String, dynamic>> view) {
    final inM = view.where((a) => _date(a).startsWith(_monthKey)).toList();
    final minutes = inM.fold<int>(0, (n, a) => n + _workMin(a));
    final okMin = inM.where((a) => _kindOf(a) == 'ok').fold<int>(0, (n, a) => n + _workMin(a));
    final waiting = view.where((a) => _kindOf(a) == 'waiting').length;
    final missing = view.where((a) => _kindOf(a) == 'missing').length;
    // 돈은 사장님 확인·시급 확인된 근무만 서버가 pay_krw로 준다(스위치 꺼져 있으면 늘 비어 있음)
    final paid = inM.map((a) => (a['record'] as Map?)?['pay_krw']).whereType<num>();
    final what = _term == 'fixed' ? '고정 근무 ' : _term == 'day' ? '하루 근무 ' : '';
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_month.month}월 $what일한 시간', style: AppTextStyles.body2),
                  Text(_hours(minutes), style: KitText.big.copyWith(fontSize: 20)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 5,
                runSpacing: 4,
                children: [
                  if (okMin > 0) _pill('확정 ${_hours(okMin)}', _green.$1, _green.$2),
                  if (waiting > 0) _pill('확인 중 $waiting', AppColors.bgMuted, AppColors.textBody),
                  if (missing > 0) _pill('빠짐 $missing', _orange.$1, _orange.$2),
                ],
              ),
            ),
          ],
        ),
        if (paid.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '기본급 참고 ${NumberFormat('#,###').format(paid.fold<num>(0, (n, v) => n + v).round())}원',
              style: KitText.meta,
            ),
          ),
      ],
    );
  }

  // ── 급여: 사장님이 확인한 근무만 더하고, 빠진 근무는 까닭과 함께 바로 그 기록으로 ──
  List<Widget> _pay(List<Map<String, dynamic>> all) {
    final rows = all.where((a) => _date(a).startsWith(_monthKey)).toList()
      ..sort((a, b) => '${_date(a)} ${(a['slot'] as Map?)?['start_time']}'.compareTo('${_date(b)} ${(b['slot'] as Map?)?['start_time']}'));
    num? payOf(Map a) => _kindOf(a) == 'ok' ? ((a['record'] as Map?)?['pay_krw'] as num?) : null;
    final ok = rows.where((a) => _kindOf(a) == 'ok').toList();
    final paid = ok.map(payOf).whereType<num>();
    final won = NumberFormat('#,###');
    int hours(Iterable<Map> l) => l.fold<int>(0, (n, a) => n + _workMin(a));
    String? why(Map a) {
      if (_date(a).compareTo(ariTodayYmd()) > 0) return null;
      final r = a['record'] as Map? ?? const {};
      return switch (_kindOf(a)) {
        'missing' => '눌러서 퇴근 시간을 적어 주세요',
        'check' => r['state'] == 'disputed' ? '시간을 고치는 중이에요' : '기록을 확인해 주세요',
        'waiting' => r['next'] == 'worker' ? '내가 확인할 차례예요' : '사장님 확인 중이에요',
        'none' => '기록이 없어요',
        'ok' when paid.isNotEmpty && payOf(a) == null => '시급이 정해지지 않아 금액은 뺐어요',
        _ => null,
      };
    }

    final out = [for (final a in rows) if (why(a) != null) a];
    final byShop = <String, List<Map<String, dynamic>>>{};
    for (final a in ok) {
      byShop.putIfAbsent(_shop(a), () => []).add(a);
    }
    return [
      AppCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 14),
        children: [
          _monthMover(),
          if (_monthLoading) const LinearProgressIndicator(minHeight: 2),
          if (_monthFailed) _retryMonth(),
          if (!_monthFailed && !_monthLoading) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (paid.isNotEmpty) ...[
                  const Text('기본급 참고', style: AppTextStyles.body2),
                  Text('${won.format(paid.fold<num>(0, (n, v) => n + v).round())}원', style: KitText.big),
                  Text('확인된 시간 ${_hours(hours(ok))}', style: KitText.meta),
                ] else ...[
                  const Text('확인된 시간', style: AppTextStyles.body2),
                  Text(_hours(hours(ok)), style: KitText.big),
                ],
                for (final e in byShop.entries) ...[
                  const Divider(height: 24, color: AppColors.border),
                  _shopName(e.value.first, tag: true),
                  const SizedBox(height: 2),
                  Text(
                    [
                      '${e.value.length}번 · ${_hours(hours(e.value))}',
                      if (e.value.map(payOf).whereType<num>() case final p when p.isNotEmpty) '${won.format(p.fold<num>(0, (n, v) => n + v).round())}원',
                    ].join(' · '),
                    style: KitText.meta,
                  ),
                ],
                const SizedBox(height: 12),
                Text(keepWords(paid.isEmpty ? '사장님이 확인한 근무만 더해요.' : '수당·공제 전 금액이에요. 실제 입금액은 사장님께 확인해 주세요.'), style: KitText.meta),
              ],
            ),
          ),
        ],
      ),
      if (out.isNotEmpty)
        AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          children: [
            Text('아직 더하지 않은 ${out.length}건', style: KitText.cardTitle),
            for (final (i, a) in out.indexed) _record(a, first: i == 0, note: why(a)),
          ],
        ),
    ];
  }

  Widget _monthMover() => Row(
    children: [
      IconButton(tooltip: '이전 달', onPressed: () => _moveMonth(-1), icon: const Icon(Icons.chevron_left)),
      Expanded(
        child: Text('${_month.year}년 ${_month.month}월', textAlign: TextAlign.center, style: KitText.value.copyWith(fontSize: 17)),
      ),
      IconButton(tooltip: '다음 달', onPressed: () => _moveMonth(1), icon: const Icon(Icons.chevron_right)),
    ],
  );

  /// 출퇴근 보기에서 오늘 근무가 없을 때 — 다음 근무만 한 줄
  Widget _restDay(List<Map<String, dynamic>> all) {
    final today = ariTodayYmd();
    final nx = (all.where((a) => _date(a).compareTo(today) > 0).toList()..sort((a, b) => '${_date(a)} ${(a['slot'] as Map?)?['start_time']}'.compareTo('${_date(b)} ${(b['slot'] as Map?)?['start_time']}'))).firstOrNull;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      children: [
        const Text('오늘은 근무가 없어요', style: KitText.cardTitle),
        const SizedBox(height: 4),
        Text(
          keepWords(nx == null ? '새 근무가 잡히면 여기에 나와요.' : '다음 근무 ${_when(_date(nx))} ${_span(nx['slot'] as Map? ?? const {})} · ${_shop(nx)}'),
          style: KitText.meta,
        ),
      ],
    );
  }

  Widget _pill(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
    child: Text(text, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
  );

  // ── 달력: 칸 색 = 상태, 칸 아래 점 = 그날 간 가게. 날을 누르면 바로 아래에 그날 근무 ──
  Widget _calendar(List<Map<String, dynamic>> view, List<Map<String, dynamic>> all) {
    final first = DateTime(_month.year, _month.month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final offset = first.weekday - 1; // 월요일 시작
    final byDate = <int, List<Map<String, dynamic>>>{};
    for (final a in view.where((a) => _date(a).startsWith(_monthKey))) {
      final day = int.tryParse(_date(a).substring(8, 10));
      if (day != null) byDate.putIfAbsent(day, () => []).add(a);
    }
    final shops = <String, Map>{};
    for (final a in all.where((a) => _date(a).startsWith(_monthKey) && (_term == 'all' || _isFixed(a) == (_term == 'fixed')))) {
      shops.putIfAbsent(_shop(a), () => a);
    }
    final full = widget.calendarOnly;
    // 달 경계에서도 일주일을 다 보인다. 이웃 달을 고르면 그 달의 전체 근무를 요청한다.
    final selected = DateTime.parse(_sel);
    final monday = DateTime(selected.year, selected.month, selected.day - selected.weekday + 1);
    DateTime weekDate(int i) => DateTime(monday.year, monday.month, monday.day + i);
    void shiftWeek(int offset) => _selectDate(DateTime(selected.year, selected.month, selected.day + 7 * offset));
    final selRows = view.where((a) => _date(a) == _sel).toList()
      ..sort((a, b) => '${(a['slot'] as Map?)?['start_time']}'.compareTo('${(b['slot'] as Map?)?['start_time']}'));
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
      children: [
        if (full)
          _monthMover()
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 0, 6),
            child: Row(
              children: [
                Expanded(child: Text('${_month.month}월 근무 달력', style: KitText.value.copyWith(fontSize: 16))),
                AppTextLink('크게 보기', icon: Icons.chevron_right_rounded, onPressed: _openCalendar),
              ],
            ),
          ),
        if (!full)
          Row(children: [
            IconButton(
              tooltip: '이전 주',
              onPressed: () => shiftWeek(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(child: Text(
              '${monday.month}/${monday.day} – ${weekDate(6).month}/${weekDate(6).day}',
              textAlign: TextAlign.center, style: KitText.name,
            )),
            TextButton(
              onPressed: () => _selectDate(DateTime.parse(ariTodayYmd())),
              child: const Text('오늘'),
            ),
            IconButton(
              tooltip: '다음 주',
              onPressed: () => shiftWeek(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ]),
        if (_monthLoading) const LinearProgressIndicator(minHeight: 2),
        if (_monthFailed) _retryMonth(),
        Row(
          children: [
            for (final d in '월화수목금토일'.split(''))
              Expanded(child: Text(d, textAlign: TextAlign.center, style: KitText.label)),
          ],
        ),
        const SizedBox(height: 4),
        if (!full)
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: _dayCell(
                weekDate(i).day, 31,
                view.where((a) => _date(a) == ariYmd(weekDate(i))).toList(),
                date: weekDate(i),
              )),
          ]),
        if (full)
          for (var start = 0; start < offset + days; start += 7)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: _dayCell(start + col - offset + 1, days, byDate[start + col - offset + 1] ?? const []),
                ),
            ],
          ),
        if (full && (shops.length > 1 || _shopSel != null))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in shops.entries)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() => _shopSel = _shopSel == e.key ? null : e.key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _shopSel == e.key ? AppColors.textPrimary : AppColors.border),
                      ),
                      child: _shopName(
                        e.value,
                        shrink: true,
                        style: KitText.label.copyWith(
                          fontSize: 11.5,
                          color: _shopSel == e.key ? AppColors.textPrimary : AppColors.textSecondary,
                          fontWeight: _shopSel == e.key ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (full)
          Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final k in ['ok', 'waiting', 'missing', 'plan'])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _swatch(k),
                    const SizedBox(width: 4),
                    Text(k == 'missing' ? '빠짐' : _look(k).$1, style: KitText.label),
                  ],
                ),
            ],
          ),
        ),
        const Divider(height: 24, color: AppColors.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${_long(_sel)}${_sel == ariTodayYmd() ? ' · 오늘' : ''}', style: KitText.name.copyWith(fontSize: 13)),
              if (selRows.isEmpty && !_monthLoading && !_monthFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_term != 'all' || _shopSel != null
                      ? '이날은 선택한 조건에 맞는 근무가 없어요.' : '이날은 근무가 없어요.', style: KitText.meta),
                ),
              ..._changeRequests(selRows, selectedDay: true),
              for (var i = 0; i < selRows.length; i++) _record(selRows[i], first: i == 0, selectedDay: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _swatch(String kind) {
    final (_, bg, _, border) = _look(kind);
    return Container(
      width: 14,
      height: 10,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
        border: border == null ? null : Border.all(color: border),
      ),
    );
  }

  Widget _dayCell(int day, int maxDay, List<Map<String, dynamic>> rows, {DateTime? date}) {
    if (day < 1 || day > maxDay) return const SizedBox(height: 60);
    final target = date ?? DateTime(_month.year, _month.month, day);
    final ymd = ariYmd(target);
    final isToday = ymd == ariTodayYmd();
    Widget? chip;
    if (rows.isNotEmpty) {
      final kinds = rows.map(_kindOf).toSet();
      final pri = _kindOrder.firstWhere(kinds.contains);
      final mins = rows.fold<int>(0, (n, a) => n + _workMin(a));
      final text =
          rows.length > 1
              ? '${rows.length}건'
              : switch (pri) {
                'ok' || 'waiting' || 'working' => mins <= 0 ? '근무' : mins < 60 ? '$mins분' : '${(mins / 60).toStringAsFixed(mins % 60 == 0 ? 0 : 1)}시간',
                'missing' => '빠짐',
                'check' => '확인',
                'ask' => '답변',
                'plan' => '예정',
                _ => '없음',
              };
      final (_, bg, fg, border) = _look(pri);
      chip = Container(
        height: 18,
        constraints: const BoxConstraints(minWidth: 30),
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(5),
          border: border == null ? null : Border.all(color: border),
        ),
        child: Text(text, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg, height: 1.0)),
      );
    }
    final shops = <String, Map>{for (final a in rows) _shop(a): a};
    return Semantics(
      button: true,
      selected: ymd == _sel,
      label: '${_long(ymd)}${rows.isEmpty ? '' : ' 근무 ${rows.length}건'}',
      excludeSemantics: true,
      onTap: () => _selectDate(target),
      child: GestureDetector(
        key: ValueKey('my-work-day-$ymd'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectDate(target),
        child: Container(
          height: 60,
          margin: const EdgeInsets.all(1),
          padding: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            color: ymd == _sel ? AppColors.primaryLight : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: isToday ? AppColors.primaryDark : null, shape: BoxShape.circle),
                child: Text(
                  '$day',
                  style: KitText.meta.copyWith(
                    fontSize: 12,
                    fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
                    color: isToday ? Colors.white : AppColors.textBody,
                  ),
                ),
              ),
              if (chip != null) ...[
                const SizedBox(height: 2),
                FittedBox(fit: BoxFit.scaleDown, child: chip),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final a in shops.values.take(3))
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(color: _shopInk(a), shape: BoxShape.circle),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCalendar() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: AppColors.bgPage,
          appBar: const AlbailjuAppBar(title: '근무 달력'),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              MyWorkSection(
                assignments: widget.assignments,
                week: widget.week,
                onChanged: widget.onChanged,
                loadMonth: widget.loadMonth,
                streak: widget.streak,
                calendarOnly: true,
                initialDate: _sel,
                initialTerm: _term,
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) await _changed();
  }

  // ── 기록 접기: 사장님 확인 중(펼침) · 다가오는 근무(3건) · 끝난 근무(접힘) ──
  Widget _groups(List<Map<String, dynamic>> view, List<String> keys) {
    final today = ariTodayYmd();
    int asc(Map a, Map b) => '${_date(a)} ${(a['slot'] as Map?)?['start_time']}'.compareTo('${_date(b)} ${(b['slot'] as Map?)?['start_time']}');
    final wait = view.where((a) => _kindOf(a) == 'waiting').toList()..sort(asc);
    final next = view.where((a) => _date(a).compareTo(today) > 0 && _kindOf(a) != 'ask').toList()..sort(asc);
    final done = view.where((a) => _date(a).compareTo(today) < 0 && _kindOf(a) == 'ok').toList()..sort((a, b) => asc(b, a));
    final groups = [
      if (keys.contains('wait')) _group('wait', '사장님 확인 중', wait, wait.length),
      if (keys.contains('next')) _group('next', '다가오는 근무', next, 3, moreLabel: '${next.length - 3}건 더 보기'),
      if (keys.contains('done')) _group('done', '끝난 근무', done, 5, moreLabel: '전체 기록 보기 (${done.length}건)'),
    ].whereType<Widget>().toList();
    if (groups.isEmpty) return const SizedBox.shrink();
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.border),
          groups[i],
        ],
      ],
    );
  }

  Widget? _group(String key, String title, List<Map<String, dynamic>> rows, int limit, {String moreLabel = ''}) {
    if (rows.isEmpty) return null;
    final open = _opened[key] ?? false;
    final shown = _more.contains(key) ? rows : rows.take(limit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _opened[key] = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Text(title, style: KitText.value.copyWith(fontSize: 15)),
                const SizedBox(width: 6),
                Text('${rows.length}건', style: KitText.meta.copyWith(fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                const Spacer(),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.expand_more, color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ),
        if (open) ...[
          for (var i = 0; i < shown.length; i++) _record(shown[i], first: i == 0),
          if (shown.length < rows.length)
            TextButton(
              onPressed: () => setState(() => _more.add(key)),
              child: Text(moreLabel, style: KitText.meta.copyWith(fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  /// 기록 한 줄: 날짜 | 가게 점·이름·[고정]/[하루] / 시간 | 상태
  Widget _record(Map a, {required bool first, String? note, bool selectedDay = false}) {
    final slot = a['slot'] as Map? ?? const {};
    final record = a['record'] as Map? ?? const {};
    final kind = _kindOf(a);
    final (look, bg, fg, _) = _look(kind);
    final label = note != null && kind == 'ok' ? '시간 확정' : look; // 금액이 빠진 줄에 '확정'만 있으면 돈까지 정해진 것으로 읽힌다
    final inAt = record['in_at'], outAt = record['out_at'];
    final meta = switch (kind) {
      'missing' => '출근 ${_hm(inAt)} · 퇴근 기록 없음',
      'working' => '${_hm(inAt)} 출근 · 퇴근 전',
      _ when inAt != null && outAt != null => '${_hm(inAt)}–${_hm(outAt)} · ${_length(record['work_min'])}',
      _ => _span(slot),
    };
    return InkWell(
      onTap: () => _open(a, missing: kind == 'missing'),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: AppColors.border)),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final date = Text(_when(_date(a)), maxLines: 1, style: KitText.name.copyWith(fontSize: 13));
            final body = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _shopName(a, tag: true),
                Text(note == null ? meta : keepWords(note), maxLines: 2, overflow: TextOverflow.ellipsis, style: KitText.meta),
              ],
            );
            final status = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: bg == Colors.white ? const Color(0xFFF2F3F6) : bg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: bg == Colors.white ? AppColors.textSecondary : fg),
              ),
            );
            // 좁은 화면·큰 글씨: 가게·종류·상태 한 줄, 날짜와 까닭은 다음 줄. 이름이 길면 상태가 내려가고 이름은 줄이지 않는다
            if (box.maxWidth < 300) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [_shopName(a, tag: true, shrink: true), status],
                  ),
                  const SizedBox(height: 4),
                  Text(selectedDay ? meta : '${_when(_date(a))} · ${note == null ? meta : keepWords(note)}', style: KitText.meta),
                ],
              );
            }
            return Row(
              children: [
                if (!selectedDay) ...[
                  SizedBox(width: 62, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: date)),
                  const SizedBox(width: 6),
                ],
                Expanded(child: body),
                const SizedBox(width: 8),
                status,
              ],
            );
          },
        ),
      ),
    );
  }

  /// 오늘 출퇴근 카드(12-08 대표 승인 시안 design/2026-12-08-clock-card)
  /// 일주이 얼굴 + 가게 → 큰 숫자 하나(출근까지·늦음·일한 시간) → 출근·퇴근·사장님 확인 세 칸 → 버튼 → 현장 한 줄
  Widget _clockCard(Map<String, dynamic> next) {
    final slot = next['slot'] as Map? ?? const {};
    final record = next['record'] as Map? ?? const {};
    final date = slot['work_date'] == ariTodayYmd() ? '오늘' : _when(slot['work_date']);
    final action = _actionLabel(next);
    final inAt = DateTime.tryParse('${record['in_at'] ?? ''}');
    final outAt = DateTime.tryParse('${record['out_at'] ?? ''}');
    final working = inAt != null && outAt == null;
    // 위치 밖 '출근 요청'을 보낸 뒤 — 사장님 답 기다림(12-07 퍼널 06e)
    final waiting = next['checkin_pending'] == true && inAt == null;
    final begins = DateTime.tryParse('${slot['work_date']}T${slot['start_time']}:00Z')?.subtract(const Duration(hours: 9));
    var ends = DateTime.tryParse('${slot['work_date']}T${slot['end_time']}:00Z')?.subtract(const Duration(hours: 9));
    if (begins != null && ends != null && !ends.isAfter(begins)) ends = ends.add(const Duration(days: 1));
    final hasPlace = slot['place'] != null || slot['address'] != null;
    final place = '${slot['address'] ?? slot['place'] ?? ''}';
    var placeSub = [slot['contact'], slot['memo']].whereType<String>().join(' · ');
    final placeMain = hasPlace ? place : placeSub.isNotEmpty ? placeSub : '현장 안내가 아직 없어요';
    if (!hasPlace) placeSub = '';
    return _EveryMinute(
      builder: (now) {
        final late = inAt == null && outAt == null && begins != null && now.isAfter(begins.add(const Duration(minutes: 5)));
        final (String label, int mins, String suffix, String sub, IljuiMood mood) = switch (0) {
          _ when outAt != null => (
            '오늘 일한 시간',
            _workMin(next) > 0 ? _workMin(next) : outAt.difference(inAt ?? outAt).inMinutes,
            '',
            action == '쉰 시간 답하기'
                ? '쉰 시간을 알려 주세요'
                : record['state'] == 'confirmed'
                ? '사장님이 확인했어요'
                : '사장님이 확인하면 기록이 끝나요',
            IljuiMood.happy,
          ),
          _ when working => (
            '출근부터 지금까지',
            now.difference(inAt).inMinutes,
            '',
            ends == null
                ? '퇴근할 때 눌러 주세요'
                : now.isBefore(ends)
                ? '퇴근까지 ${ariMinutes((ends.difference(now).inSeconds / 60).ceil())} · ${slot['end_time']}'
                : '퇴근 시간 ${slot['end_time']}이 지났어요',
            IljuiMood.wink,
          ),
          _ when waiting => ('출근 확인 요청', 0, '', '사장님께 출근 확인을 요청했어요. 확인하면 바로 바뀌어요.', IljuiMood.normal),
          _ when late => ('출근 시간이 지났어요', now.difference(begins).inMinutes, ' 지남', '도착했으면 지금 눌러 주세요', IljuiMood.worried),
          _ => (
            '출근까지',
            begins == null ? 0 : (begins.difference(now).inSeconds / 60).ceil(),
            '',
            '도착하면 눌러 주세요', // 언제부터 누르는지는 버튼이 말한다
            IljuiMood.normal,
          ),
        };
        final ink = late ? _orange.$2 : working ? const Color(0xFF047857) : AppColors.textPrimary;
        final shift = begins != null && ends != null ? ends.difference(begins).inMinutes : 0;
        final fill = outAt != null ? 1.0 : working && shift > 0 ? (now.difference(inAt).inMinutes / shift).clamp(0.0, 1.0) : 0.0;
        // 출근 2시간 전까진 누를 게 없다 — '채팅에서 일정 확인'(눌러도 채팅방이 없으면 안 열림) 대신 언제부터인지(12-08 대표)
        final early = action == '채팅에서 일정 확인' && begins != null && now.isBefore(begins);
        final opens = early ? _hm(begins.subtract(const Duration(hours: 2)).toIso8601String()) : '';
        return AnimatedContainer(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOut,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(
            color: working ? const Color(0xFFECFDF5) : AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: late ? Border.all(color: AppColors.warningBorder, width: 1.5) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Iljui(key: ValueKey(mood), size: 52, mood: mood, motion: late ? IljuiMotion.shake : IljuiMotion.pop),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _shopName(next, style: KitText.name.copyWith(fontSize: 16, fontWeight: FontWeight.w800), tag: true),
                        const SizedBox(height: 2),
                        Text('$date ${_span(slot)}', style: KitText.meta),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(label, style: KitText.meta.copyWith(fontWeight: FontWeight.w700, color: late ? ink : null)),
              if (!waiting)
                Text.rich(
                  ariBigTime(mins, suffix, ink),
                  maxLines: 1,
                ),
              const SizedBox(height: 2),
              Text(sub, style: KitText.meta.copyWith(fontSize: 14)),
              const SizedBox(height: 18),
              ariTrack(
                ('출근', inAt != null ? _hm(record['in_at']) : '${slot['start_time'] ?? ''}', inAt != null ? 'done' : late ? 'late' : 'now'),
                ('퇴근', outAt != null ? _hm(record['out_at']) : '${slot['end_time'] ?? ''}', outAt != null ? 'done' : working ? 'now' : ''),
                ('사장님 확인', outAt == null ? '' : record['state'] == 'confirmed' ? '' : '기다리는 중', record['state'] == 'confirmed' ? 'done' : outAt != null ? 'now' : ''),
                fill,
                record['state'] == 'confirmed' ? 1.0 : 0.0,
              ),
              const SizedBox(height: 18),
              AppPrimaryButton(
                label: waiting
                    ? '사장님 확인 기다려요'
                    : early
                    ? '$opens부터 출근을 누를 수 있어요'
                    : action == '출근 확인'
                    ? '출근했어요'
                    : action,
                onPressed: _busy || waiting || early ? null : () => _act(next),
              ),
              if (outAt != null) ...[
                const SizedBox(height: 8),
                AppGrayButton(label: '시간이 달라요', onPressed: () => _open(next)),
              ],
              const SizedBox(height: 14),
              const Divider(height: 1, color: AppColors.borderSub),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(9)),
                    child: const Icon(Icons.place_outlined, size: 17, color: AppColors.textSecondary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          placeMain,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KitText.meta.copyWith(color: placeMain != '현장 안내가 아직 없어요' ? AppColors.textPrimary : null),
                        ),
                        if (placeSub.isNotEmpty)
                          Text(placeSub, maxLines: 1, overflow: TextOverflow.ellipsis, style: KitText.label),
                      ],
                    ),
                  ),
                  if (hasPlace) AppHeadPill('길찾기', filled: false, onPressed: () => _directions(place)),
                  const SizedBox(width: 6),
                  AppHeadPill('채팅', filled: false, onPressed: () => _chat(next)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// 오늘 다른 현장 — 카드가 하나만 보여 두 번째 근무를 놓쳤다. 앞 근무 중에도 길찾기·늦는다고 말하기를 열어 둔다
  List<Widget> _otherToday(Map now, List<Map<String, dynamic>> all) {
    final rows = all
        .where((a) => a['id'] != now['id'] && _date(a) == ariTodayYmd() && (a['record'] as Map?)?['in_at'] == null)
        .toList()
      ..sort((a, b) => '${(a['slot'] as Map)['start_time']}'.compareTo('${(b['slot'] as Map)['start_time']}'));
    return [
      for (final a in rows)
        Builder(builder: (_) {
          final slot = a['slot'] as Map, before = now['slot'] as Map? ?? const {};
          final gap = shiftGap(before, slot);
          final place = '${slot['address'] ?? slot['place'] ?? ''}';
          return AppCard(
            title: '오늘 다른 근무',
            margin: const EdgeInsets.only(bottom: 10),
            children: [
              _shopName(a, style: KitText.name, tag: true),
              const SizedBox(height: 2),
              Text(
                [
                  _span(slot),
                  if (gap != null) gap < 0 ? '앞 근무와 ${ariMinutes(-gap)} 겹쳐요' : gap == 0 ? '앞 근무가 끝나면 바로' : '앞 근무 끝나고 ${ariMinutes(gap)} 뒤',
                ].join(' · '),
                style: KitText.meta.copyWith(color: gap != null && gap < 0 ? _orange.$2 : null),
              ),
              if (place.isNotEmpty) Text(place, style: KitText.meta),
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  if (place.isNotEmpty) Expanded(child: AppGrayButton(label: '길찾기', height: 48, onPressed: () => _directions(place))),
                  Expanded(
                    child: AppGrayButton(
                      label: '늦을 것 같아요',
                      height: 48,
                      // 글만 채운다 — 보내기는 본인이. 출근 시각과 기록은 그대로
                      onPressed: () => _chat(a, draft: '안녕하세요. ${slot['start_time']} 근무에 조금 늦을 것 같아요. 도착 예정 시각을 다시 알려드릴게요.'),
                    ),
                  ),
                ],
              ),
            ],
          );
        }),
    ];
  }

  Future<void> _directions(String address) async {
    final url = Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': address});
    if (!await launchUrl(url, mode: LaunchMode.externalApplication) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('지도를 열 수 없어요.')));
    }
  }

  /// 내일 근무에 답한 뒤 한 줄 — 답하기 버튼은 '내가 할 일'에 있다(12-08)
  Widget _tomorrowCard(Map<String, dynamic> tomorrow) => AppCard(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              '내일 ${_when(_date(tomorrow))} ${_shop(tomorrow)} 가기로 했어요',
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

/// 1분마다 다시 그린다(숫자만 바뀐다 — 계속 움직이는 게 아니라)
class _EveryMinute extends StatelessWidget {
  final Widget Function(DateTime now) builder;
  const _EveryMinute({required this.builder});

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: Stream<void>.periodic(const Duration(minutes: 1)),
    builder: (_, __) => builder(myWorkNow().toUtc()),
  );
}

/// 큰 숫자(내 근무 출퇴근 카드·내 출퇴근 화면 같이 씀): '3시간 12분' — 숫자는 크게, 단위는 작게
TextSpan ariBigTime(int mins, String suffix, Color ink) {
  final m = mins.clamp(0, 24 * 60);
  final big = TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -1, color: ink);
  final unit = big.copyWith(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 0);
  return TextSpan(
    children: [
      if (m >= 60) ...[TextSpan(text: '${m ~/ 60}', style: big), TextSpan(text: '시간 ', style: unit)],
      if (m < 60 || m % 60 > 0) ...[TextSpan(text: '${m % 60}', style: big), TextSpan(text: '분', style: unit)],
      if (suffix.isNotEmpty) TextSpan(text: suffix, style: unit),
    ],
  );
}

/// 출근 → 퇴근 → 사장님 확인. 출근~퇴근 선은 일한 만큼 초록으로 차오른다(DESIGN.md '출근 카드 단계 차오름')
Widget ariTrack((String, String, String) a, (String, String, String) b, (String, String, String) c, double fill1, double fill2) {
  Widget step((String, String, String) s, CrossAxisAlignment align) {
    final (name, time, st) = s;
    final done = st == 'done', late = st == 'late', now = st == 'now';
    return SizedBox(
      width: 72,
      child: Column(
        crossAxisAlignment: align,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? const Color(0xFF10B981) : late ? AppColors.warningLight : Colors.white,
              border: Border.all(
                width: 2.5,
                color: done ? const Color(0xFF10B981) : late ? _orange.$2 : now ? AppColors.textPrimary : const Color(0xFFD1D6DB),
              ),
            ),
            child: done ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
          ),
          const SizedBox(height: 5),
          Text(
            name,
            style: KitText.label.copyWith(
              fontWeight: done || now || late ? FontWeight.w700 : FontWeight.w600,
              color: late ? _orange.$2 : done || now ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
          if (time.isNotEmpty) Text(time, style: KitText.label.copyWith(color: done ? AppColors.textSecondary : AppColors.textTertiary)),
        ],
      ),
    );
  }

  Widget line(double f) => Expanded(
    child: Padding(
      padding: const EdgeInsets.only(top: 9),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFE5E8EB))),
              TweenAnimationBuilder<double>(
                tween: Tween(end: f),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOut,
                builder: (_, v, __) => FractionallySizedBox(widthFactor: v, child: const ColoredBox(color: Color(0xFF10B981))),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      step(a, CrossAxisAlignment.start),
      line(fill1),
      step(b, CrossAxisAlignment.center),
      line(fill2),
      step(c, CrossAxisAlignment.end),
    ],
  );
}
