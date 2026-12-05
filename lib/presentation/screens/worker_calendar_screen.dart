import 'package:iljujob/widget/app_ui.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:iljujob/widget/picker_sheets.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/widget/app_color_icons.dart';
import 'package:iljujob/widget/app_toss.dart';
import 'package:flutter/services.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';
import '../../config/constants.dart';
import '../../data/models/job.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/screen_analytics_service.dart';
import '../widgets/albailju_common.dart';
import '../../config/messages.dart';
import '../../config/app_theme.dart';
import '../../utils/apply_stage.dart';
import 'worker_screen/job_detail_screen.dart';

// =====================
// 색상 팔레트
// =====================
const kBrandBlue = AppColors.primary;
const kBg = AppColors.bgPage;
const kCard = Colors.white;
const kBorder = AppColors.border;
const kMuted = AppColors.textSecondary;
const kText = AppColors.textPrimary;

// =====================
// 상태 상수
// =====================
const _kScheduled = 'scheduled';
const _kCompleted = 'completed';
const _kCancelled = {'cancelled', 'canceled'};

// =====================
// 날짜 선택 바텀시트 (앱 전역 공용)
// =====================
Future<DateTime?> showCalendarBottomPicker(
  BuildContext context, {
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) async {
  DateTime focused = DateTime(
    initialDate.year,
    initialDate.month,
    initialDate.day,
  );
  DateTime? picked;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder: (ctx, setSt) {
            return SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppSheetHeader('날짜 선택'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: TableCalendar(
                    firstDay: firstDate ?? DateTime(2020),
                    lastDay: lastDate ?? DateTime(2035, 12, 31),
                    focusedDay: focused,
                    locale: 'ko_KR',
                    startingDayOfWeek: StartingDayOfWeek.monday,
                    availableGestures: AvailableGestures.all,
                    headerStyle: HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                      titleTextStyle: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: kText,
                      ),
                      titleTextFormatter:
                          (date, locale) =>
                              DateFormat('yyyy년 M월', locale).format(date),
                      leftChevronIcon: const Icon(
                        Icons.chevron_left_rounded,
                        color: kText,
                      ),
                      rightChevronIcon: const Icon(
                        Icons.chevron_right_rounded,
                        color: kText,
                      ),
                    ),
                    daysOfWeekStyle: const DaysOfWeekStyle(
                      weekdayStyle: TextStyle(
                        color: kMuted,
                        fontWeight: FontWeight.w800,
                      ),
                      weekendStyle: TextStyle(
                        color: kMuted,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    selectedDayPredicate:
                        (day) => picked != null && isSameDay(day, picked!),
                    calendarStyle: CalendarStyle(
                      todayDecoration: BoxDecoration(
                        color: kBrandBlue.withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                      ),
                      selectedDecoration: const BoxDecoration(
                        color: kBrandBlue,
                        shape: BoxShape.circle,
                      ),
                      selectedTextStyle: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                      todayTextStyle: const TextStyle(
                        color: kBrandBlue,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    onDaySelected: (selectedDay, focusedDay) {
                      setSt(() {
                        picked = DateTime(
                          selectedDay.year,
                          selectedDay.month,
                          selectedDay.day,
                        );
                        focused = focusedDay;
                      });
                      Navigator.pop(ctx);
                    },
                    onPageChanged: (f) => setSt(() => focused = f),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
  );
  return picked;
}

// =====================
// WorkerCalendarScreen
// =====================
class WorkerCalendarScreen extends StatefulWidget {
  final DateTime? initialFocusDay;
  /// 빈 달력에서 다음 행동으로 — 탭 안에서만 넘어온다 (단독 화면이면 null)
  final VoidCallback? onGoHome;
  final VoidCallback? onGoActivity;
  const WorkerCalendarScreen({
    super.key,
    this.initialFocusDay,
    this.onGoHome,
    this.onGoActivity,
  });

  @override
  State<WorkerCalendarScreen> createState() => _WorkerCalendarScreenState();
}

class _WorkerCalendarScreenState extends State<WorkerCalendarScreen> {
  late DateTime _focusedDay;
  DateTime? _selectedDay;

  bool _loading = true;
  String? _error;

  // ── raw 아이템 목록
  List<Map<String, dynamic>> _items = [];

  // ── 캐시: _items 변경 시만 재계산
  Map<DateTime, List<Map<String, dynamic>>>? _indexCache;
  Map<DateTime, Map<String, int>>? _sumsCache;
  int? _scheduledTotalCache;
  int? _completedTotalCache;

  // ── 진행 중인 fetch를 취소하기 위한 토큰
  int _fetchGeneration = 0;

  // ── 지원했지만 아직 안 끝난 공고 (근무일이 있는 것만 달력에 흐리게)
  // 직접 기록하는 사람은 90일에 15명뿐이라, 지원만으로도 달력이 차게 한다 (2026-10)
  final Map<DateTime, List<(Job, ApplyStage)>> _appliedByDay = {};
  int _waitingCount = 0;
  bool _showBreakdown = false; // 공고별 정산 펼침

  // ──────────────────────────────────────────
  // 초기화
  // ──────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('worker_calendar');
    _focusedDay = _dateOnly(widget.initialFocusDay ?? DateTime.now());
    _selectedDay = _dateOnly(_focusedDay);
    _fetchMonth(_focusedDay);
    _loadApplied();
  }

  Future<void> _loadApplied() async {
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/applications/my-jobs'),
      );
      if (res.statusCode != 200) return;
      final byDay = <DateTime, List<(Job, ApplyStage)>>{};
      var waiting = 0;
      for (final r in (jsonDecode(res.body) as List).whereType<Map>()) {
        final row = Map<String, dynamic>.from(r);
        final stage = applyStageOf(
          jobStatus: '${row['status'] ?? ''}',
          workStatus: row['work_status'] as String?,
          isConfirmed: '${row['is_confirmed']}' == '1',
          isCompleted: '${row['is_completed']}' == '1',
          clientReplied: '${row['client_replied']}' == '1',
          appliedAt: DateTime.tryParse('${row['applied_at']}'),
        );
        if (stage.group == 'done') continue;
        if (stage.group == 'waiting') waiting++;
        final job = Job.fromJson(row);
        final start = job.startDate;
        if (start == null) continue;
        final first = _dateOnly(start);
        final last = _dateOnly(job.endDate ?? start);
        // 장기 공고의 긴 기간은 달력을 덮는다 — 2주까지만
        for (var d = first;
            !d.isAfter(last) && d.difference(first).inDays < 14;
            d = d.add(const Duration(days: 1))) {
          (byDay[d] ??= []).add((job, stage));
        }
      }
      _safeSetState(() {
        _appliedByDay
          ..clear()
          ..addAll(byDay);
        _waitingCount = waiting;
      });
    } catch (_) {}
  }

  // ──────────────────────────────────────────
  // tiny helpers
  // ──────────────────────────────────────────
  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  void _safeSetState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  String _sourceOf(Map<String, dynamic> it) {
    final raw = (it['source'] ?? '').toString().trim();
    if (raw.isNotEmpty) return raw;
    if (it.containsKey('job_id') || it.containsKey('jobId')) return 'job';
    return 'manual';
  }

  bool _isJobSource(Map<String, dynamic> it) {
    final s = _sourceOf(it);
    return s == 'job' || s == 'confirmation';
  }

  dynamic _idOf(Map<String, dynamic> it) =>
      it['id'] ??
      it['session_id'] ??
      it['worker_session_id'] ??
      it['job_id'] ??
      it['jobId'];

  bool _isCancelled(Map<String, dynamic> it) =>
      _kCancelled.contains((it['status'] ?? '').toString());

  int _amount(Map<String, dynamic> it) {
    final raw = (it['pay'] ?? 0).toString();
    // "120000.0" 같은 소수점 케이스도 안전하게 처리
    return (double.tryParse(raw) ?? 0).toInt();
  }

  DateTime _asDate(dynamic v) {
    final str = (v ?? '').toString().trim();
    final parsed = DateTime.tryParse(str);
    if (parsed != null) return _dateOnly(parsed);

    if (str.length >= 10) {
      final parts = str.substring(0, 10).split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) return DateTime(y, m, d);
      }
    }
    return _dateOnly(DateTime.now());
  }

  TimeOfDay _parseTime(
    dynamic s, {
    TimeOfDay fallback = const TimeOfDay(hour: 9, minute: 0),
  }) {
    final str = (s ?? '').toString().trim();
    if (str.isEmpty) return fallback;
    final parts = str.split(':');
    if (parts.length >= 2) {
      final h = int.tryParse(parts[0]) ?? fallback.hour;
      final m = int.tryParse(parts[1]) ?? fallback.minute;
      return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
    }
    return fallback;
  }

  // ──────────────────────────────────────────
  // 캐시 관리
  // ──────────────────────────────────────────
  void _invalidateCache() {
    _indexCache = null;
    _sumsCache = null;
    _scheduledTotalCache = null;
    _completedTotalCache = null;
  }

  /// 날짜 → 아이템 인덱스 (O(1) 조회용)
  Map<DateTime, List<Map<String, dynamic>>> get _index {
    if (_indexCache != null) return _indexCache!;
    final map = <DateTime, List<Map<String, dynamic>>>{};
    for (final it in _items) {
      final key = _asDate(it['work_date']);
      (map[key] ??= []).add(it);
    }
    // 각 날짜의 아이템을 start_time 기준 정렬
    for (final list in map.values) {
      list.sort((a, b) {
        final aT = (a['start_time'] ?? a['start_at'] ?? '').toString();
        final bT = (b['start_time'] ?? b['start_at'] ?? '').toString();
        return aT.compareTo(bT);
      });
    }
    return _indexCache = map;
  }

  /// 날짜별 금액 합계 - 완료/예정 구분 (캘린더 마커용)
  Map<DateTime, Map<String, int>> get _sumByDay {
    if (_sumsCache != null) return _sumsCache!;
    final map = <DateTime, Map<String, int>>{};
    for (final it in _items) {
      if (_isCancelled(it)) continue;
      final key = _asDate(it['work_date']);
      final status = (it['status'] ?? '').toString();
      final bucket = map[key] ??= {'scheduled': 0, 'completed': 0};
      if (status == _kCompleted) {
        bucket['completed'] = (bucket['completed'] ?? 0) + _amount(it);
      } else if (status == _kScheduled) {
        bucket['scheduled'] = (bucket['scheduled'] ?? 0) + _amount(it);
      }
    }
    return _sumsCache = map;
  }

  /// scheduled 상태만 합계
  int get _scheduledTotal {
    if (_scheduledTotalCache != null) return _scheduledTotalCache!;
    int sum = 0;
    for (final it in _items) {
      if ((it['status'] ?? '').toString() == _kScheduled) sum += _amount(it);
    }
    return _scheduledTotalCache = sum;
  }

  /// completed 상태만 합계
  int get _completedTotal {
    if (_completedTotalCache != null) return _completedTotalCache!;
    int sum = 0;
    for (final it in _items) {
      if ((it['status'] ?? '').toString() == _kCompleted) sum += _amount(it);
    }
    return _completedTotalCache = sum;
  }

  /// title별 월 금액 합계 (취소 제외, 금액 내림차순)
  List<MapEntry<String, int>> get _jobBreakdown {
    final map = <String, int>{};
    for (final it in _items) {
      if (_isCancelled(it)) continue;
      final title = (it['title'] ?? '').toString().trim();
      final key = title.isEmpty ? '기타' : title;
      map[key] = (map[key] ?? 0) + _amount(it);
    }
    final sorted =
        map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted;
  }

  List<Map<String, dynamic>> get _activeItems =>
      _items.where((it) => !_isCancelled(it)).toList();

  int get _completedSessionCount =>
      _activeItems
          .where((it) => (it['status'] ?? '').toString() == _kCompleted)
          .length;

  int get _scheduledSessionCount =>
      _activeItems
          .where((it) => (it['status'] ?? '').toString() == _kScheduled)
          .length;

  int get _overdueScheduledCount {
    final today = _dateOnly(DateTime.now());
    return _activeItems.where((it) {
      final status = (it['status'] ?? '').toString();
      return status == _kScheduled && _asDate(it['work_date']).isBefore(today);
    }).length;
  }

  Map<String, dynamic>? get _nextScheduledItem {
    final today = _dateOnly(DateTime.now());
    final upcoming =
        _activeItems.where((it) {
            final status = (it['status'] ?? '').toString();
            return status == _kScheduled &&
                !_asDate(it['work_date']).isBefore(today);
          }).toList()
          ..sort((a, b) {
            final dateCompare = _asDate(
              a['work_date'],
            ).compareTo(_asDate(b['work_date']));
            if (dateCompare != 0) return dateCompare;
            final aTime = (a['start_time'] ?? a['start_at'] ?? '').toString();
            final bTime = (b['start_time'] ?? b['start_at'] ?? '').toString();
            return aTime.compareTo(bTime);
          });
    return upcoming.isEmpty ? null : upcoming.first;
  }

  List<Map<String, dynamic>> _itemsOf(DateTime day) =>
      _index[_dateOnly(day)] ?? const [];

  // ── 토큰 캐시 (앱 세션 동안 재사용)
  String? _cachedToken;

  // ──────────────────────────────────────────
  // auth
  // ──────────────────────────────────────────
  Future<String> _token() async {
    if (_cachedToken != null) return _cachedToken!;
    _cachedToken = await AuthenticatedHttpClient.accessToken();
    return _cachedToken!;
  }

  /// 로그아웃 등으로 토큰이 바뀔 때 호출
  // ignore: unused_element
  void _clearTokenCache() => _cachedToken = null;

  // ──────────────────────────────────────────
  // fetch
  // ──────────────────────────────────────────
  Future<void> _fetchMonth(DateTime day) async {
    final generation = ++_fetchGeneration;

    _safeSetState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = await _token();
      if (!mounted || generation != _fetchGeneration) return;

      if (token.isEmpty) {
        _safeSetState(() {
          _items = [];
          _invalidateCache();
          _error = '로그인이 필요해요';
        });
        return;
      }

      final result = await _fetchMonthRaw(day);
      if (!mounted || generation != _fetchGeneration) return;

      _safeSetState(() {
        _items = result.ok ? result.items : [];
        _invalidateCache();
        _error = result.ok ? null : (result.errorMessage ?? '조회가 실패했어요');
      });
    } finally {
      if (mounted && generation == _fetchGeneration) {
        _safeSetState(() => _loading = false);
      }
    }
  }

  Future<_FetchMonthResult> _fetchMonthRaw(DateTime day) async {
    final uri = Uri.parse('$baseUrl/api/worker-sessions/month').replace(
      queryParameters: {'year': '${day.year}', 'month': '${day.month}'},
    );

    try {
      final resp = await AuthenticatedHttpClient.get(uri);
      if (resp.statusCode != 200) {
        return _FetchMonthResult(
          ok: false,
          items: const [],
          errorMessage: '조회 실패: ${resp.statusCode}',
        );
      }

      final decoded = jsonDecode(resp.body);
      final List rawList =
          (decoded is Map && decoded['items'] is List)
              ? decoded['items'] as List
              : (decoded is List ? decoded : const []);

      final items =
          rawList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

      return _FetchMonthResult(ok: true, items: items);
    } catch (_) {
      return _FetchMonthResult(
        ok: false,
        items: const [],
        errorMessage: '네트워크 오류가 났어요',
      );
    }
  }

  // ──────────────────────────────────────────
  // API helpers
  // ──────────────────────────────────────────
  Future<_ApiResult> _patchBySource({
    required String source,
    required dynamic id,
    required Map<String, dynamic> body,
  }) async {
    final uri = Uri.parse('$baseUrl/api/worker-sessions/$source/$id');
    try {
      final resp = await AuthenticatedHttpClient.patchJson(uri, body: body);
      return _ApiResult(
        ok: resp.statusCode == 200,
        statusCode: resp.statusCode,
        body: resp.body,
      );
    } catch (e) {
      return _ApiResult(ok: false, statusCode: null, body: '$e');
    }
  }

  Future<_ApiResult> _deleteBySource({
    required String source,
    required dynamic id,
  }) async {
    final uri = Uri.parse('$baseUrl/api/worker-sessions/$source/$id');
    try {
      final resp = await AuthenticatedHttpClient.delete(uri);
      return _ApiResult(
        ok: resp.statusCode == 200 || resp.statusCode == 204,
        statusCode: resp.statusCode,
        body: resp.body,
      );
    } catch (e) {
      return _ApiResult(ok: false, statusCode: null, body: '$e');
    }
  }

  Future<_ApiResult> _completeBySource({
    required String source,
    required dynamic id,
  }) async {
    final uri = Uri.parse('$baseUrl/api/worker-sessions/$source/$id/complete');
    try {
      final resp = await AuthenticatedHttpClient.patchJson(uri);
      return _ApiResult(
        ok: resp.statusCode == 200 || resp.statusCode == 204,
        statusCode: resp.statusCode,
        body: resp.body,
      );
    } catch (e) {
      return _ApiResult(ok: false, statusCode: null, body: '$e');
    }
  }

  Future<bool> _createManualSession(Map<String, dynamic> body) async {
    final uri = Uri.parse('$baseUrl/api/worker-sessions/manual');
    try {
      final resp = await AuthenticatedHttpClient.postJson(uri, body: body);
      return resp.statusCode == 200 || resp.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  // ──────────────────────────────────────────
  // actions
  // ──────────────────────────────────────────
  // ── 액션 진행 중 플래그 (연타 방지)
  bool _actionInProgress = false;

  Future<void> _markCompleted(Map<String, dynamic> it) async {
    if (_actionInProgress) return;
    if (_isCancelled(it)) {
      _snack('취소된 일정은 완료 처리 대신 삭제만 할 수 있어요');
      return;
    }
    final id = _idOf(it);
    if (id == null) {
      _snack('이 일정은 지금 완료 처리할 수 없어요. 새로고침 후 다시 시도해 주세요');
      return;
    }
    if ((it['status'] ?? '').toString() == _kCompleted) {
      _snack('이미 완료된 일정이에요');
      return;
    }

    final source = _sourceOf(it);
    _actionInProgress = true;
    try {
      final r1 = await _completeBySource(source: source, id: id);
      if (r1.ok) {
        _snack('완료 처리됐어요');
        await _fetchMonth(_focusedDay);
        return;
      }

      final r2 = await _patchBySource(
        source: source,
        id: id,
        body: {'status': _kCompleted},
      );
      if (r2.ok) {
        _snack('완료 처리됐어요');
        await _fetchMonth(_focusedDay);
      } else {
        _snack('완료 처리하지 못했어요. 잠시 후 다시 시도해 주세요');
      }
    } finally {
      _actionInProgress = false;
    }
  }

  Future<void> _deleteSession(Map<String, dynamic> it) async {
    if (_actionInProgress) return;
    final id = _idOf(it);
    if (id == null) {
      _snack('이 일정은 지금 삭제할 수 없어요. 새로고침 후 다시 시도해 주세요');
      return;
    }

    final source = _sourceOf(it);
    final sure = await _confirm(
      title: '삭제할까요?',
      message:
          source == 'job'
              ? '공고에서 들어온 일정이에요.\n삭제하면 달력에서만 사라져요.'
              : '삭제한 일정은 복구가 어려워요',
      okText: '삭제',
      danger: true,
    );
    if (sure != true) return;

    _actionInProgress = true;
    try {
      final result = await _deleteBySource(source: source, id: id);
      if (result.ok) {
        _snack('삭제됐어요');
        await _fetchMonth(_focusedDay);
      } else {
        _snack('삭제하지 못했어요. 잠시 후 다시 시도해 주세요');
      }
    } finally {
      _actionInProgress = false;
    }
  }

  Future<void> _openEditSheet({
    Map<String, dynamic>? item,
    DateTime? forceDate,
  }) async {
    final token = await _token();
    if (token.isEmpty) {
      _snack(Msg.loginRequired);
      return;
    }
    if (item != null && _isJobSource(item)) {
      _snack('공고로 등록된 일정은 수정할 수 없어요\n(완료/삭제만 가능해요)');
      return;
    }

    final isEdit = item != null;
    final initDate =
        forceDate ??
        (isEdit
            ? _asDate(item['work_date'])
            : (_selectedDay ?? _dateOnly(DateTime.now())));

    String normalizedStatus = (item?['status'] ?? _kScheduled).toString();
    if (_kCancelled.contains(normalizedStatus)) normalizedStatus = _kScheduled;

    final init = SessionEditInitial(
      id: isEdit ? _idOf(item) : null,
      workDate: initDate,
      title: (item?['title'] ?? '').toString(),
      company: (item?['company'] ?? item?['company_name'] ?? '').toString(),
      payText: (item?['pay'] ?? '').toString(),
      start: _parseTime(
        item?['start_time'] ?? item?['start_at'],
        fallback: const TimeOfDay(hour: 9, minute: 0),
      ),
      end: _parseTime(
        item?['end_time'] ?? item?['end_at'],
        fallback: const TimeOfDay(hour: 18, minute: 0),
      ),
      status: normalizedStatus,
    );

    int batchCreatedCount = 0;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      builder:
          (_) => SessionEditSheet(
            brandBlue: kBrandBlue,
            isEdit: isEdit,
            initial: init,
            onSave: (payload) async {
              if (!isEdit) return await _createManualSession(payload);

              final source = _sourceOf(item);
              final id = _idOf(item);
              if (id == null) {
                _snack('이 일정은 지금 저장할 수 없어요. 새로고침 후 다시 시도해 주세요');
                return false;
              }

              if ((payload['status'] ?? '').toString() == _kCompleted) {
                final r1 = await _completeBySource(source: source, id: id);
                if (r1.ok) return true;
              }
              final r = await _patchBySource(
                source: source,
                id: id,
                body: payload,
              );
              if (!r.ok) _snack('저장이 실패했어요');
              return r.ok;
            },
            onSaveBatch:
                !isEdit
                    ? (payloads) async {
                      int ok = 0;
                      for (final p in payloads) {
                        if (await _createManualSession(p)) ok++;
                      }
                      batchCreatedCount = ok;
                      return ok > 0;
                    }
                    : null,
            onDelete:
                isEdit
                    ? () async {
                      final source = _sourceOf(item);
                      final id = _idOf(item);
                      if (id == null) return false;

                      final sure = await _confirm(
                        title: '삭제할까요?',
                        message: '삭제한 일정은 복구가 어려워요',
                        okText: '삭제',
                        danger: true,
                      );
                      if (sure != true) return false;

                      final r = await _deleteBySource(source: source, id: id);
                      if (!r.ok) _snack('삭제가 실패했어요');
                      return r.ok;
                    }
                    : null,
          ),
    );

    if (saved == true) {
      await _fetchMonth(_focusedDay);
      if (mounted && batchCreatedCount > 1) {
        _snack('$batchCreatedCount개 일정이 추가됐어요');
      }
    }
  }

  // ──────────────────────────────────────────
  // build — 토스형 (#719, 대표 12-02 시안): 요약·근무 관리·공고별 정산 카드 3장 → 카드 하나(큰 합계 + 숫자 칸 +
  // 다음 근무/완료 처리 필요 줄, 공고별 정산은 머리글 링크로 접음). 둥근 + 버튼 → 고른 날 카드 머리 '+ 근무 기록'
  // ──────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final bottomSystem = MediaQuery.of(context).padding.bottom;
    final total = _scheduledTotal + _completedTotal;

    return Scaffold(
      backgroundColor: kBg,
      appBar: AlbailjuAppBar(
        title: '캘린더',
        brand: true,
        actions: [
          IconButton(
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _fetchMonth(_focusedDay),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomSystem),
          child:
              _loading
                  ? const AppSkeletonList(rows: 4)
                  : SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 4, bottom: 24),
                    child: Column(
                      children: [
                        if (_error != null) _warningBox(_error!),
                        if (_items.where((it) => !_isCancelled(it)).isEmpty)
                          _buildEmptyMonth()
                        else
                          _buildSummaryCard(total),
                        _buildCalendar(),
                        _buildDayPanel(_selectedDay),
                      ],
                    ),
                  ),
        ),
      ),
    );
  }

  // ──────────────────────────────────────────
  // 섹션 위젯
  // ──────────────────────────────────────────

  /// 이번 달 기록이 없을 때. 예전엔 0원 타일 3개 + 0% 막대 + 빈 안내가 화면 절반이었다
  Widget _buildEmptyMonth() {
    return TossCard(
      title: '이번 달 근무 기록이 없어요',
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Text(
            '일한 날을 기록하면 번 돈이 자동으로 계산돼요',
            style: TextStyle(fontSize: 15, color: AppColors.textBody, height: 1.4),
          ),
        ),
        if (_waitingCount > 0 && widget.onGoActivity != null)
          TossRow(
            icon: AppColorIcon.applicants,
            label: '답장 기다리는 지원',
            trailing: tossValue('$_waitingCount건'),
            onTap: widget.onGoActivity,
          ),
        // 반반 버튼 — 칸이 모자라면 줄바꿈 대신 글자를 줄인다 (FittedBox)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(
            children: [
              // 안내문이 '기록하면 계산돼요'인데 진한 버튼은 '근처 공고 보기'였다 → 캘린더의 일(기록)을 주 버튼으로(12-05 디자인 점수)
              Expanded(
                child: FilledButton(
                  onPressed:
                      () => _openEditSheet(
                        forceDate: _selectedDay ?? _dateOnly(DateTime.now()),
                      ),
                  child: const FittedBox(child: Text('근무 기록하기', maxLines: 1)),
                ),
              ),
              if (widget.onGoHome != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.onGoHome,
                    child: const FittedBox(child: Text('근처 공고 보기', maxLines: 1)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 이달 합계 큰 숫자 + 숫자 칸(일한 금액·일할 예정·근무 건수) + 다음 근무(지난 근무 미완료가 있으면 '완료 처리 필요')
  Widget _buildSummaryCard(int total) {
    final won = NumberFormat('#,###');
    final next = _nextScheduledItem;
    final overdue = _overdueScheduledCount;
    final breakdown = _jobBreakdown;
    return TossCard(
      title: '${_focusedDay.month}월에 버는 돈',
      action: breakdown.isEmpty
          ? null
          : TossHeaderLink(
              _showBreakdown ? '접기' : '공고별 정산',
              onTap: () => _safeSetState(() => _showBreakdown = !_showBreakdown),
            ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: AppCountUp(
            key: ValueKey('${_focusedDay.year}-${_focusedDay.month}'),
            value: total,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.textPrimary, letterSpacing: -0.6),
          ),
        ),
        TossStats([
          TossStat.text('일한 금액', '${won.format(_completedTotal)}원'),
          TossStat.text('일할 예정', '${won.format(_scheduledTotal)}원'),
          TossStat.text('근무', '${_scheduledSessionCount + _completedSessionCount}건'),
        ]),
        const SizedBox(height: 4),
        // 할 일이 있을 때만 — 예정 근무만 있는데 '정리 완료'(완료율 0%)는 말이 안 됐다(11-15)
        if (overdue > 0)
          TossRow(
            icon: AppColorIcon.done,
            label: '완료 처리 필요',
            trailing: tossValue('$overdue건', color: AppColors.primary),
            onTap: _showOverdueSheet,
          )
        else if (next != null)
          TossRow(
            icon: AppColorIcon.calendar,
            label: '다음 근무',
            trailing: tossValue(DateFormat('M월 d일 (E)', 'ko_KR').format(_asDate(next['work_date']))),
            onTap: () {
              final d = _asDate(next['work_date']);
              _safeSetState(() => _selectedDay = d);
            },
          ),
        if (_showBreakdown && breakdown.isNotEmpty) ...[
          tossDivider,
          const SizedBox(height: 4),
          for (final e in breakdown)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(children: [
                Expanded(
                  child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, color: AppColors.textPrimary)),
                ),
                const SizedBox(width: 8),
                Text('${won.format(e.value)}원', style: tossValueStyle),
              ]),
            ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildCalendar() {
    Widget dot(Color c) => Container(
      margin: const EdgeInsets.symmetric(horizontal: 1),
      width: 5,
      height: 5,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return TossCard(
      children: [
        TableCalendar(
          firstDay: DateTime(2020, 1, 1),
          lastDay: DateTime(2035, 12, 31),
          focusedDay: _focusedDay,
          locale: 'ko_KR',
          startingDayOfWeek: StartingDayOfWeek.monday,
          availableGestures: AvailableGestures.all,
          headerStyle: HeaderStyle(
            formatButtonVisible: false,
            titleCentered: false,
            headerPadding: const EdgeInsets.fromLTRB(20, 10, 4, 6),
            titleTextStyle: AppTextStyles.h3,
            titleTextFormatter:
                (date, locale) => DateFormat('yyyy년 M월', locale).format(date),
            leftChevronIcon: const Icon(Icons.chevron_left_rounded, color: AppColors.textTertiary),
            rightChevronIcon: const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
          ),
          daysOfWeekStyle: const DaysOfWeekStyle(
            weekdayStyle: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            weekendStyle: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          selectedDayPredicate: (day) => isSameDay(day, _selectedDay),
          onDaySelected: (selectedDay, focusedDay) {
            _safeSetState(() {
              _selectedDay = _dateOnly(selectedDay);
              _focusedDay = _dateOnly(focusedDay);
            });
          },
          onPageChanged: (focusedDay) {
            final today = _dateOnly(DateTime.now());
            final isCurrentMonth =
                focusedDay.year == today.year && focusedDay.month == today.month;
            _safeSetState(() {
              _focusedDay = _dateOnly(focusedDay);
              _selectedDay = isCurrentMonth ? today : null;
            });
            _fetchMonth(_focusedDay);
          },
          // 고른 날만 파란 원, 오늘은 파란 굵은 글자
          calendarStyle: const CalendarStyle(
            todayDecoration: BoxDecoration(shape: BoxShape.circle),
            todayTextStyle: TextStyle(color: kBrandBlue, fontWeight: FontWeight.w800),
            selectedDecoration: BoxDecoration(color: kBrandBlue, shape: BoxShape.circle),
            selectedTextStyle: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          calendarBuilders: CalendarBuilders(
            // 예정 = 파란 점 · 완료 = 초록 점 · 지원만 한 날 = 회색 점 (확정 전이라 돈으로 안 셈)
            markerBuilder: (context, day, _) {
              final bucket = _sumByDay[_dateOnly(day)];
              final scheduled = (bucket?['scheduled'] ?? 0) > 0;
              final completed = (bucket?['completed'] ?? 0) > 0;
              final applied = _appliedByDay.containsKey(_dateOnly(day));
              if (!scheduled && !completed && !applied) return const SizedBox.shrink();
              final selected = isSameDay(day, _selectedDay);
              return Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (scheduled) dot(selected ? Colors.white : kBrandBlue),
                      if (completed) dot(selected ? Colors.white : AppColors.badgeSameDay),
                      if (!scheduled && !completed) dot(selected ? Colors.white : AppColors.textTertiary),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildDayPanel(DateTime? day) {
    // 빈 달이면 위 안내 카드가 이미 할 일을 말한다 — 고른 날도 비었으면 '일정이 없어요'를 또 말하지 않는다
    final monthEmpty = _items.where((it) => !_isCancelled(it)).isEmpty;
    if (monthEmpty &&
        (day == null ||
            (_itemsOf(day).isEmpty &&
                (_appliedByDay[_dateOnly(day)] ?? const []).isEmpty))) {
      return const SizedBox.shrink();
    }
    final list = day == null ? const <Map<String, dynamic>>[] : _itemsOf(day);
    final applied = day == null ? const <(Job, ApplyStage)>[] : (_appliedByDay[_dateOnly(day)] ?? const []);
    return TossCard(
      title: day == null ? '날짜를 골라 주세요' : DateFormat('M월 d일 (E)', 'ko_KR').format(day),
      action: TossHeaderLink(
        '+ 근무 기록',
        blue: true,
        onTap: () => _openEditSheet(forceDate: day ?? _dateOnly(DateTime.now())),
      ),
      children: [
        if (day != null && list.isEmpty && applied.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 2, 20, 14),
            child: Text('일정이 없어요', style: TextStyle(fontSize: 15, color: AppColors.textBody)),
          ),
        for (final it in list) _buildSessionCard(it),
        // 지원만 한 공고 (근무 기록이 없는 날)
        if (list.isEmpty)
          for (final (job, stage) in applied)
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Row(
                  children: [
                    _timeColumn(
                      job.workingHours.split('~').first.trim(),
                      job.workingHours.contains('~') ? job.workingHours.split('~').last.trim() : '',
                    ),
                    Expanded(
                      child: Text(job.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _rowTitle),
                    ),
                    const SizedBox(width: 8),
                    TossBadge(stage.label, tone: _toneOf(stage.color)),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 4),
      ],
    );
  }

  static const _rowTitle = TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.textPrimary, letterSpacing: -0.2);

  static TossBadgeTone _toneOf(Color c) => switch (c) {
    AppColors.badgeUrgent => TossBadgeTone.orange,
    AppColors.primary => TossBadgeTone.blue,
    AppColors.badgeSameDay => TossBadgeTone.green,
    AppColors.error => TossBadgeTone.red,
    _ => TossBadgeTone.neutral,
  };

  /// 왼쪽 시간 칸 — 시작 굵게 / 끝 회색
  Widget _timeColumn(String start, String end) => SizedBox(
    width: 52,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(start.isEmpty ? '--:--' : start,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary,
                fontFeatures: [FontFeature.tabularFigures()])),
        if (end.isNotEmpty)
          Text(end, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary,
              fontFeatures: [FontFeature.tabularFigures()])),
      ],
    ),
  );

  /// 날짜 줄: 시간 · 제목 · 상태 뱃지 · 금액, 아래 완료·수정·삭제
  Widget _buildSessionCard(Map<String, dynamic> it) {
    final isJob = _isJobSource(it);
    final cancelled = _isCancelled(it);
    final completed = (it['status'] ?? '').toString() == _kCompleted;
    final amount = _amount(it);
    final jobTitle = (it['title'] ?? '공고').toString();
    final start = (it['start_time'] ?? it['start_at'] ?? '').toString();
    final end = (it['end_time'] ?? it['end_at'] ?? '').toString();
    String hhmm(String s) => s.length >= 5 ? s.substring(0, 5) : s;

    final (String, TossBadgeTone) badge =
        completed
            ? ('완료', TossBadgeTone.green)
            : cancelled
            ? ('취소됨', TossBadgeTone.neutral)
            : ('예정', TossBadgeTone.neutral);

    return Opacity(
      opacity: cancelled ? 0.68 : 1.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── 메인 내용 (탭 → 잡디테일 or 수정 시트)
          InkWell(
            onTap: () {
              if (isJob) {
                _navigateToJobDetail(it);
              } else {
                _openEditSheet(item: it);
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Row(
                children: [
                  _timeColumn(hhmm(start), hhmm(end)),
                  Expanded(
                    child: Text(
                      jobTitle.isEmpty ? '공고' : jobTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _rowTitle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TossBadge(badge.$1, tone: badge.$2),
                  const SizedBox(width: 8),
                  Text('${NumberFormat('#,###').format(amount)}원', style: tossValueStyle),
                ],
              ),
            ),
          ),
          // ── 완료 · 수정 · 삭제
          Padding(
            padding: const EdgeInsets.fromLTRB(62, 0, 10, 6),
            child: Row(
              children: [
                if (!completed && !cancelled)
                  _actionBtn(
                    icon: Icons.check_circle_outline_rounded,
                    label: '완료',
                    color: AppColors.badgeSameDay,
                    onTap: () => _markCompleted(it),
                  ),
                if (!isJob && !completed && !cancelled)
                  _actionBtn(
                    icon: Icons.edit_outlined,
                    label: '수정',
                    color: kBrandBlue,
                    onTap: () => _openEditSheet(item: it),
                  ),
                const Spacer(),
                _actionBtn(
                  icon: Icons.delete_outline_rounded,
                  label: '삭제',
                  color: AppColors.error,
                  onTap: () => _deleteSession(it),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: AppFontSize.meta,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _navigateToJobDetail(Map<String, dynamic> it) async {
    final rawId = it['job_id'];
    if (rawId == null) {
      _snack('공고 정보가 없어요.');
      return;
    }
    final jobId = rawId is int ? rawId : int.tryParse('$rawId');
    if (jobId == null) return;

    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/$jobId'),
      );
      if (!mounted) return;
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final Map<String, dynamic> raw =
            decoded is Map
                ? (decoded['job'] as Map<String, dynamic>? ??
                    Map<String, dynamic>.from(decoded))
                : {};
        if (raw.isEmpty) {
          _snack('공고 정보를 불러오지 못했어요.');
          return;
        }
        final job = Job.fromJson(raw);
        if (!mounted) return;
        Navigator.of(context).pushNamed('/job-detail', arguments: job);
      } else {
        _snack('공고 정보를 불러오지 못했어요.');
      }
    } catch (_) {
      _snack('공고 정보를 불러오는 중 오류가 났어요.');
    }
  }

  void _showOverdueSheet() {
    final scheduled = _scheduledTotal;
    final completed = _completedTotal;
    final scheduledCount = _scheduledSessionCount;
    final completedCount = _completedSessionCount;
    final overdue = _overdueScheduledCount;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return AppSheetFrame(
          title: '이번달 근무 현황',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _summaryRow('예정', scheduledCount, scheduled, kBrandBlue),
              const SizedBox(height: 8),
              _summaryRow(
                '완료',
                completedCount,
                completed,
                AppColors.badgeSameDay,
              ),
              const Divider(height: 20),
              _summaryRow(
                '합계',
                scheduledCount + completedCount,
                scheduled + completed,
                kText,
                bold: true,
              ),
              if (overdue > 0) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningLight,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.badgeUrgent,
                        size: 17,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '확인 필요 = 날짜가 지났는데 아직 완료 처리가 안 된 근무예요.\n실제로 일했다면 아래 목록에서 완료 버튼을 눌러주세요.',
                          style: TextStyle(
                            fontSize: AppFontSize.meta,
                            color: AppColors.warningDark,
                            height: 1.45,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _summaryRow(
    String label,
    int count,
    int amount,
    Color color, {
    bool bold = false,
  }) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: AppFontSize.button,
            color: bold ? kText : kMuted,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
          ),
        ),
        const Spacer(),
        Text(
          '$count건',
          style: const TextStyle(
            fontSize: AppFontSize.body2,
            color: kMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 16),
        Text(
          '${NumberFormat('#,###').format(amount)}원',
          style: TextStyle(
            fontSize: AppFontSize.button,
            color: bold ? kText : color,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  // ──────────────────────────────────────────
  // small UI atoms
  // ──────────────────────────────────────────
  Widget _warningBox(String text) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.warningDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.warningDark,
                fontSize: AppFontSize.meta,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────────────────────
  // dialogs / snack
  // ──────────────────────────────────────────
  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String okText,
    bool danger = false,
  }) {
    return showAppSheet(
      context,
      title: title,
      message: message,
      cancelLabel: '취소',
      confirmLabel: okText,
      destructive: danger,
    );
  }
}

// =====================
// Data classes
// =====================
class _ApiResult {
  final bool ok;
  final int? statusCode;
  final String body;
  const _ApiResult({
    required this.ok,
    required this.statusCode,
    required this.body,
  });
}

class _FetchMonthResult {
  final bool ok;
  final List<Map<String, dynamic>> items;
  final String? errorMessage;
  const _FetchMonthResult({
    required this.ok,
    required this.items,
    this.errorMessage,
  });
}

// =====================
// 금액 실시간 콤마 포매터
// =====================
class _ThousandsSeparatorFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text
        .replaceAll(',', '')
        .replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return newValue.copyWith(text: '');
    final formatted = NumberFormat('#,###').format(int.parse(digits));
    return newValue.copyWith(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

// =====================
// SessionEditInitial
// =====================
class SessionEditInitial {
  final dynamic id;
  final DateTime workDate;
  final String title;
  final String company;
  final String payText;
  final TimeOfDay start;
  final TimeOfDay end;
  final String status;

  const SessionEditInitial({
    required this.id,
    required this.workDate,
    required this.title,
    required this.company,
    required this.payText,
    required this.start,
    required this.end,
    required this.status,
  });
}

typedef SavePayloadFn = Future<bool> Function(Map<String, dynamic> payload);
typedef SaveBatchFn =
    Future<bool> Function(List<Map<String, dynamic>> payloads);
typedef SimpleActionFn = Future<bool> Function();

// =====================
// SessionEditSheet
// =====================
class SessionEditSheet extends StatefulWidget {
  final Color brandBlue;
  final bool isEdit;
  final SessionEditInitial initial;
  final SavePayloadFn onSave;
  final SaveBatchFn? onSaveBatch;
  final SimpleActionFn? onDelete;

  const SessionEditSheet({
    super.key,
    required this.brandBlue,
    required this.isEdit,
    required this.initial,
    required this.onSave,
    this.onSaveBatch,
    this.onDelete,
  });

  @override
  State<SessionEditSheet> createState() => _SessionEditSheetState();
}

class _SessionEditSheetState extends State<SessionEditSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _companyCtrl;
  late final TextEditingController _payCtrl;

  late DateTime _workDate;
  late TimeOfDay _startT;
  late TimeOfDay _endT;
  late String _status;
  bool _saving = false;

  // 반복 추가
  bool _isRepeat = false;
  DateTime? _repeatEndDate;
  Set<int> _selectedWeekdays = {1, 2, 3, 4, 5}; // 월~금 기본

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initial.title);
    _companyCtrl = TextEditingController(text: widget.initial.company);
    _payCtrl = TextEditingController(text: widget.initial.payText);

    _workDate = DateTime(
      widget.initial.workDate.year,
      widget.initial.workDate.month,
      widget.initial.workDate.day,
    );
    _startT = widget.initial.start;
    _endT = widget.initial.end;

    final st = widget.initial.status;
    _status = _kCancelled.contains(st) ? _kScheduled : st;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _companyCtrl.dispose();
    _payCtrl.dispose();
    super.dispose();
  }

  String _fmtYmd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final picked = await showCalendarBottomPicker(
      context,
      initialDate: _workDate,
    );
    if (picked != null && mounted) {
      setState(() {
        _workDate = picked;
        // 반복 종료일이 시작일보다 앞서면 초기화
        if (_repeatEndDate != null && _repeatEndDate!.isBefore(_workDate)) {
          _repeatEndDate = null;
        }
      });
    }
  }

  Future<void> _pickEndDate() async {
    final picked = await showCalendarBottomPicker(
      context,
      initialDate: _repeatEndDate ?? _workDate,
      firstDate: _workDate,
    );
    if (picked != null && mounted) {
      setState(() => _repeatEndDate = picked);
    }
  }

  List<DateTime> _generateRepeatDates() {
    final end = _repeatEndDate;
    if (end == null || _selectedWeekdays.isEmpty) return [_workDate];
    final dates = <DateTime>[];
    var cur = _workDate;
    while (!cur.isAfter(end)) {
      if (_selectedWeekdays.contains(cur.weekday)) dates.add(cur);
      cur = cur.add(const Duration(days: 1));
    }
    return dates.isEmpty ? [_workDate] : dates;
  }

  Future<void> _pickTime({required bool isStart}) async {
    final picked = await pickTimeSheet(
      context,
      initial: isStart ? _startT : _endT,
      title: isStart ? '시작 시간' : '종료 시간',
    );
    if (picked != null && mounted) {
      setState(() => isStart ? _startT = picked : _endT = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;

    final pay = int.tryParse(_payCtrl.text.replaceAll(',', '').trim()) ?? 0;
    if (pay <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('금액을 입력해줘요')));
      return;
    }

    final startMinutes = _startT.hour * 60 + _startT.minute;
    final endMinutes = _endT.hour * 60 + _endT.minute;
    if (endMinutes <= startMinutes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('종료 시간이 시작 시간보다 빠르거나 같아요')),
      );
      return;
    }

    if (_isRepeat && !widget.isEdit && _selectedWeekdays.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('요일을 하나 이상 선택해주세요')));
      return;
    }

    setState(() => _saving = true);

    final base = <String, dynamic>{
      'start_time': _fmtTime(_startT),
      'end_time': _fmtTime(_endT),
      'pay': pay,
      'title': _titleCtrl.text.trim(),
      'company': _companyCtrl.text.trim(),
      'status': _status == _kCompleted ? _kCompleted : _kScheduled,
    };

    try {
      bool ok;
      if (_isRepeat && !widget.isEdit && widget.onSaveBatch != null) {
        final payloads =
            _generateRepeatDates()
                .map((d) => {...base, 'work_date': _fmtYmd(d)})
                .toList();
        ok = await widget.onSaveBatch!(payloads);
      } else {
        ok = await widget.onSave({...base, 'work_date': _fmtYmd(_workDate)});
      }
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('저장이 실패했어요')));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      debugPrint('일정 저장 중 오류: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(Msg.saveFailed)));
    }
  }

  // ──────────────────────────────────────────
  // build
  // ──────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    // ✅ 키보드 패딩을 sheet 내부에서 처리
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomSystem = MediaQuery.of(context).padding.bottom;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          // ✅ 키보드가 올라오면 sheet 내용이 밀리도록 내부에서 패딩 처리
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset + bottomSystem),
            child: SafeArea(
              top: false,
              bottom: false,
              // 저장 버튼이 반복 설정 아래로 밀려 스크롤해야 보였다 → 입력만 스크롤, 버튼은 아래 고정
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                children: [
                  // 헤더 — 손잡이는 테마 하나 — 2026-10: 잘난체 제목·상태 뱃지(아래 예정/완료와 중복) → 시스템 제목 한 줄
                  Text(
                    widget.isEdit ? '일정 수정' : '근무 일정 추가',
                    style: AppTextStyles.h2,
                  ),
                  const SizedBox(height: 14),

                  // 날짜/시간/상태 섹션
                  _formCard(
                    child: Column(
                      children: [
                        _kvRow(
                          label: '근무일',
                          value: DateFormat(
                            'yyyy.MM.dd (E)',
                            'ko_KR',
                          ).format(_workDate),
                          onTap: _pickDate,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _kvBox(
                                label: '시작',
                                value: _fmtTime(_startT),
                                onTap: () => _pickTime(isStart: true),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _kvBox(
                                label: '종료',
                                value: _fmtTime(_endT),
                                onTap: () => _pickTime(isStart: false),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.bgMuted,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Row(
                          children: [
                            Expanded(
                              child: _statusChip(
                                text: '아직 안 했어요',
                                selected: _status != _kCompleted,
                                onTap:
                                    () => setState(() => _status = _kScheduled),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _statusChip(
                                text: '일 끝났어요',
                                selected: _status == _kCompleted,
                                onTap:
                                    () => setState(() => _status = _kCompleted),
                              ),
                            ),
                          ],
                        ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 텍스트 입력 섹션
                  _formCard(
                    child: Column(
                      children: [
                        _field(
                          label: '무슨 일인가요?',
                          hint: '예) 카페 서빙, 쿠팡 상하차',
                          controller: _titleCtrl,
                        ),
                        const SizedBox(height: 10),
                        _field(
                          label: '일한 곳 (선택)',
                          hint: '예) 송도 스타벅스',
                          controller: _companyCtrl,
                        ),
                        const SizedBox(height: 10),
                        _field(
                          label: '받을 금액 (원)',
                          hint: '예) 120,000',
                          controller: _payCtrl,
                          keyboardType: TextInputType.number,
                          isMoney: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 반복 추가 섹션 (신규 추가 시에만)
                  if (!widget.isEdit)
                    _formCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '매주 반복',
                                      style: AppTextStyles.body1,
                                    ),
                                    Text(
                                      '고른 요일마다 같은 일정을 한 번에 넣어요',
                                      style: AppTextStyles.body2,
                                    ),
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                value: _isRepeat,
                                onChanged:
                                    (v) => setState(() {
                                      _isRepeat = v;
                                      if (!v) _repeatEndDate = null;
                                    }),
                                activeTrackColor: widget.brandBlue,
                              ),
                            ],
                          ),
                          if (_isRepeat) ...[
                            const Divider(height: 18),
                            _kvRow(
                              label: '종료일',
                              value:
                                  _repeatEndDate != null
                                      ? DateFormat(
                                        'yyyy.MM.dd (E)',
                                        'ko_KR',
                                      ).format(_repeatEndDate!)
                                      : '선택하세요',
                              onTap: _pickEndDate,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '요일',
                              style: AppTextStyles.body2.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final e in const [
                                  [1, '월'],
                                  [2, '화'],
                                  [3, '수'],
                                  [4, '목'],
                                  [5, '금'],
                                  [6, '토'],
                                  [7, '일'],
                                ])
                                  _weekdayChip(e[0] as int, e[1] as String),
                              ],
                            ),
                            if (_repeatEndDate != null) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '총 ${_generateRepeatDates().length}개 일정이 추가돼요',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.body2,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),

                ],
                    ),
                  ),
                  // 버튼 영역 (고정)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: AppColors.borderSub)),
                    ),
                    child: Row(
                    children: [
                      if (widget.isEdit && widget.onDelete != null)
                        Expanded(
                          child: SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.error,
                              side: const BorderSide(color: AppColors.errorBorder),
                            ),
                            onPressed:
                                _saving
                                    ? null
                                    : () async {
                                      setState(() => _saving = true);
                                      final ok = await widget.onDelete!();
                                      if (!mounted) return;
                                      if (ok) {
                                        Navigator.pop(context, true);
                                      } else {
                                        setState(() => _saving = false);
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text('삭제가 실패했어요'),
                                          ),
                                        );
                                      }
                                    },
                            child: const Text(
                              '삭제'),
                          ),
                          ),
                        ),
                      if (widget.isEdit && widget.onDelete != null)
                        const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: _saving ? null : _save,
                          child:
                              _saving
                                  ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                  : Text(
                                    widget.isEdit
                                        ? '저장'
                                        : (_isRepeat && _repeatEndDate != null
                                            ? '${_generateRepeatDates().length}일 추가'
                                            : '추가')),
                        ),
                      ),
                    ],
                  ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ──────────────────────────────────────────
  // UI atoms
  // ──────────────────────────────────────────
  // 2026-10: 회색 상자 + 그 안의 흰 테두리 칸(이중 상자) → 상자 없이 회색 입력칸만
  Widget _formCard({required Widget child}) =>
      Padding(padding: const EdgeInsets.only(top: 8), child: child);

  Widget _field({
    required String label,
    required String hint,
    required TextEditingController controller,
    TextInputType? keyboardType,
    bool isMoney = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          style: AppTextStyles.body1,
          keyboardType: keyboardType,
          inputFormatters: isMoney ? [_ThousandsSeparatorFormatter()] : null,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: AppTextStyles.body1.copyWith(
              color: AppColors.textTertiary,
            ),
            filled: true,
            fillColor: AppColors.bgMuted,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide(color: widget.brandBlue, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kvRow({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Text(label, style: AppTextStyles.body2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppTextStyles.body1.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _kvBox({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Text(label, style: AppTextStyles.body2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppTextStyles.body1.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip({
    required String text,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.bgCard : AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border:
              selected ? Border.all(color: AppColors.border) : null,
        ),
        alignment: Alignment.center,
        child: Text(
          text,
          style: AppTextStyles.btnMd.copyWith(
            color: selected ? AppColors.textPrimary : AppColors.textTertiary,
          ),
        ),
      ),
    );
  }

  Widget _weekdayChip(int weekday, String label) {
    final selected = _selectedWeekdays.contains(weekday);
    return GestureDetector(
      onTap:
          () => setState(() {
            if (selected) {
              _selectedWeekdays.remove(weekday);
            } else {
              _selectedWeekdays.add(weekday);
            }
          }),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: selected ? widget.brandBlue : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? widget.brandBlue : kBorder),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: AppTextStyles.btnMd.copyWith(
            color: selected ? Colors.white : kText,
          ),
        ),
      ),
    );
  }
}
