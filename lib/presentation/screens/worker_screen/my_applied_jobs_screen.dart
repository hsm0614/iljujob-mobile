// MyAppliedJobsScreen.dart
import 'dart:convert';

import 'package:iljujob/utils/work_days.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/utils/apply_cancel.dart';
import 'package:iljujob/widget/app_toss.dart';
import 'package:iljujob/utils/apply_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import '../../../config/constants.dart';
import '../../../data/models/job.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../data/services/screen_analytics_service.dart';
import 'job_detail_screen.dart';
import 'home_main_screen.dart' show dayWord, areaOf;
import '../../chat/chat_room_screen.dart';
import 'package:iljujob/utils/pay_display.dart';
import '../../../config/messages.dart';
import '../../widgets/albailju_common.dart';
import '../../ari/ari_assignment_screen.dart';

const kBrandBlue = AppColors.primaryDark;

class MyAppliedJobsScreen extends StatefulWidget {
  /// 빈 화면 '공고 보러 가기' — 탭 안이라 pop 으로는 홈에 못 간다. 탭 컨테이너가 넘겨준다
  final VoidCallback? onGoHome;
  const MyAppliedJobsScreen({super.key, this.onGoHome});

  @override
  State<MyAppliedJobsScreen> createState() => _MyAppliedJobsScreenState();
}

class _MyAppliedJobsScreenState extends State<MyAppliedJobsScreen> {
  final Map<String, ApplyStage> _stageByJob = {};
  final Map<String, List<WorkDay>?> _daysByJob = {};
  final Map<String, String> _replySpeedByJob = {};
  final Map<String, int> _assignmentByJob = {};
  final Map<String, DateTime> _appliedAt = {};
  bool _appliedFailed = false, _bookmarkFailed = false; // 못 불러온 것과 없는 것은 다르다
  final Set<String> _reviewableJobs = {};
  final Set<String> _ownerReadJobs = {}; // 사장님이 내 지원을 본 공고(서버 owner_read)
  ApplyStage _stage(Job j) =>
      _stageByJob['${j.id}'] ?? applyStageOf(jobStatus: j.status);

  // Tabs
  int _tabIndex = 0; // 0=지원현황, 1=찜한공고

  // Data
  List<Job> appliedJobs = [];
  List<Job> bookmarkedJobs = [];

  List<Job> filteredApplied = [];
  List<Job> _visibleApplied = []; // 숨김·삭제·검색만 거른 지원 — 숫자 칸·탭 개수가 센다
  List<Job> filteredBookmarked = [];

  Set<String> hiddenJobIds = {}; // 로컬 숨김
  bool isLoading = true;
  // Filters
  String filterStatus =
      '전체'; // 전체 | todo | waiting | done (apply_stage.dart group)
  String searchQuery = '';

  // Review status
  Map<String, bool> reviewStatusMap = {};
  List<dynamic> _extractBookmarkList(dynamic decoded) {
    dynamic v = decoded;

    // 흔한 래핑 케이스들 처리
    if (v is Map) {
      v = v['data'] ?? v['result'] ?? v;
      if (v is Map) {
        v =
            v['bookmarks'] ??
            v['items'] ??
            v['results'] ??
            v['jobs'] ??
            v['list'] ??
            v;
      }
    }

    if (v is List) return v;
    return const [];
  }

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('worker_activity');
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadHiddenIds();
      await _loadAll();
    });
  }

  Future<void> _loadAll() async {
    setState(() => isLoading = true);
    await Future.wait([_loadAppliedJobs(), _loadBookmarkedJobs()]);
    if (!mounted) return;
    _applyFilters();
    setState(() => isLoading = false);
  }

  Future<void> _loadHiddenIds() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList('hiddenJobIds') ?? [];
    hiddenJobIds = stored.toSet();
  }

  Future<void> _saveHiddenIds() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hiddenJobIds', hiddenJobIds.toList());
  }

  Future<Job?> _fetchJobById(String jobId) async {
    final candidates = <Uri>[
      Uri.parse('$baseUrl/api/job/$jobId'),
      Uri.parse('$baseUrl/api/job/detail?jobId=$jobId'),
      Uri.parse('$baseUrl/api/job/get?jobId=$jobId'),
      Uri.parse('$baseUrl/api/job/get_job?jobId=$jobId'),
      Uri.parse('$baseUrl/api/job/job-detail?jobId=$jobId'),
    ];

    for (final uri in candidates) {
      try {
        final res = await AuthenticatedHttpClient.get(uri);
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          // 서버가 {job:{...}} / {...} 둘 다 가능하게
          final Map<String, dynamic>? map =
              (decoded is Map && decoded['job'] is Map)
                  ? Map<String, dynamic>.from(decoded['job'])
                  : (decoded is Map
                      ? Map<String, dynamic>.from(decoded)
                      : null);

          if (map != null && map.isNotEmpty) return Job.fromJson(map);
        }
      } catch (_) {}
    }
    return null;
  }

  // ---------------------------
  // Applied jobs
  // ---------------------------
  Future<void> _loadAppliedJobs() async {
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');

    if (workerId == null) {
      _showErrorSnackbar(Msg.loginExpired);
      appliedJobs = [];
      return;
    }

    // ✅ 너 기존 코드 그대로 유지 (endpoint 주의!)
    // 너는 위에서 /api/applications/my-jobs 를 쓰고 있는데
    // 다른 화면에서는 /api/apply/my-jobs 도 쓰더라. 프로젝트 기준에 맞춰 하나로 통일해.
    final url = Uri.parse(
      '$baseUrl/api/applications/my-jobs?workerId=$workerId',
    );

    try {
      final res = await AuthenticatedHttpClient.get(url);
      if (res.statusCode == 200) {
        final raw = jsonDecode(res.body);

        final jobs = List<Job>.from(
          raw
              .map((item) => Job.fromJson(item))
              .where((job) => job.status != 'deleted'),
        );
        // 상태(답장 여부·출근확정)는 Job 모델 밖 값이라 따로 들고 있는다
        _stageByJob
          ..clear()
          ..addEntries(
            (raw as List).whereType<Map>().map(
              (r) => MapEntry(
                '${r['id']}',
                applyStageOf(
                  jobStatus: '${r['status'] ?? ''}',
                  workStatus: r['work_status'] as String?,
                  isConfirmed: '${r['is_confirmed']}' == '1',
                  isCompleted: '${r['is_completed']}' == '1',
                  clientReplied: '${r['client_replied']}' == '1',
                  appliedAt: DateTime.tryParse('${r['applied_at']}'),
                  multiDay: r['start_date'] != null && r['end_date'] != null && '${r['start_date']}' != '${r['end_date']}',
                  workDays: parseWorkDays(r['work_days']),
                  lastWorkDay: r['end_date'] ?? r['start_date'],
                ),
              ),
            ),
          );
        _appliedAt.clear();
        _daysByJob.clear();
        for (final r in raw.whereType<Map>()) {
          _daysByJob['${r['id']}'] = parseWorkDays(r['work_days']);
          final at = DateTime.tryParse('${r['applied_at']}');
          if (at != null) _appliedAt['${r['id']}'] = at.toLocal();
        }
        _assignmentByJob
          ..clear()
          ..addEntries(
            raw
                .whereType<Map>()
                .where(
                  (r) => (r['ari_assignment_id'] ?? r['assignment_id']) is num,
                )
                .map(
                  (r) => MapEntry(
                    '${r['id']}',
                    ((r['ari_assignment_id'] ?? r['assignment_id']) as num)
                        .toInt(),
                  ),
                ),
          );
        // 후기는 사장님이 답했고 근무일이 지난 공고만 (서버 reviewController와 같은 기준)
        _reviewableJobs
          ..clear()
          ..addAll(
            raw.whereType<Map>().where(
              (r) =>
                  '${r['client_replied']}' == '1' &&
                  '${r['work_day_passed']}' == '1',
            ).map((r) => '${r['id']}'),
          );
        _ownerReadJobs
          ..clear()
          ..addAll(
            raw.whereType<Map>().where((r) => '${r['owner_read']}' == '1').map((r) => '${r['id']}'),
          );
        _replySpeedByJob.clear();
        for (final r in raw.whereType<Map>()) {
          int n(String k) => int.tryParse('${r[k] ?? 0}') ?? 0;
          final label = replySpeedLabel(
            n('client_reply_n'),
            n('client_reply_1h'),
            n('client_reply_24h'),
          );
          if (label != null) _replySpeedByJob['${r['id']}'] = label;
        }

        // 후기 여부 미리 로딩
        reviewStatusMap.clear();
        // 공고마다 차례로 기다리면 지원이 많을수록 화면이 늦게 뜬다 — 한꺼번에 묻는다
        await Future.wait([
          for (final job in jobs)
            if (job.clientId != null)
              _checkIfReviewed(
                clientId: job.clientId!,
                jobTitle: job.title,
              ).then(
                (v) => reviewStatusMap['${job.clientId}-${job.title}'] = v,
              ),
        ]);

        appliedJobs = jobs;
        _appliedFailed = false;
      } else {
        _onAppliedFail();
      }
    } catch (_) {
      _onAppliedFail();
    }
  }

  /// 전에 불러온 목록이 있으면 그대로 두고 알린다. 처음이면 화면이 '다시 불러오기'를 보여 준다
  void _onAppliedFail() {
    _appliedFailed = true;
    if (appliedJobs.isNotEmpty) _showErrorSnackbar('지원 내역을 새로 불러오지 못했어요. 조금 전 목록이에요.');
  }

  Future<bool> _checkIfReviewed({
    required int clientId,
    required String jobTitle,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');
    if (workerId == null) return false;

    final encodedTitle = Uri.encodeComponent(jobTitle.trim());
    final url = Uri.parse(
      '$baseUrl/api/review/has-reviewed?clientId=$clientId&workerId=$workerId&jobTitle=$encodedTitle',
    );

    try {
      final res = await http.get(url);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return data['hasReviewed'] == true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _removeBookmark(Job job) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getInt('userId');

      if (userId == null) {
        _showErrorSnackbar(Msg.loginExpired);
        return;
      }

      final uri = Uri.parse('$baseUrl/api/bookmark/remove');
      final res = await AuthenticatedHttpClient.postJson(
        uri,
        body: {'userId': userId, 'jobId': job.id},
      );

      if (res.statusCode == 200) {
        bookmarkedJobs.removeWhere((j) => j.id == job.id);
        _applyFilters();

        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('관심 공고에서 뺐어요.')));
      } else {
        debugPrint('찜 해제 실패 (${res.statusCode})');
        _showErrorSnackbar(Msg.bookmarkFailed);
      }
    } catch (e) {
      debugPrint('찜 해제 중 오류가 발생했습니다: $e');
      _showErrorSnackbar(Msg.bookmarkFailed);
    }
  }

  Future<void> _loadBookmarkedJobs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getInt('userId');

      if (userId == null) {
        bookmarkedJobs = [];
        return;
      }

      final candidates = <Uri>[
        Uri.parse('$baseUrl/api/bookmark/list?userId=$userId'),
        Uri.parse('$baseUrl/api/bookmark/list?workerId=$userId'),
        Uri.parse('$baseUrl/api/bookmark/list?worker_id=$userId'),
      ];

      http.Response? resp200;
      for (final uri in candidates) {
        final r = await AuthenticatedHttpClient.get(uri);
        if (r.statusCode == 200) {
          resp200 = r;
          break;
        }
      }

      _bookmarkFailed = resp200 == null;
      if (resp200 == null) return;

      final decoded = jsonDecode(resp200.body);
      final list = _extractBookmarkList(decoded);

      List<Job> jobs = [];

      // ✅ 1) 공고 객체가 바로 오는 경우
      if (list.isNotEmpty && list.first is Map) {
        final maps =
            list
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
        jobs = maps.map((m) => Job.fromJson(m)).toList();
      }
      // ✅ 2) jobId만 오는 경우 -> 상세 조회로 Job 리스트 만들기
      else if (list.isNotEmpty && (list.first is String || list.first is num)) {
        final ids = list.map((e) => e.toString()).toList();

        // 병렬로 가져오기 (수량 적으니 OK)
        final fetched = await Future.wait(ids.map((id) => _fetchJobById(id)));
        jobs = fetched.whereType<Job>().toList();
      }

      // ✅ UI가 보는 리스트에 넣기
      bookmarkedJobs = jobs;
    } catch (e, st) {
      debugPrint('❌ _loadBookmarkedJobs error: $e\n$st');
      _bookmarkFailed = true;
    }
  }

  // ---------------------------
  // Bookmarked jobs (찜한 공고)
  // ---------------------------

  // ---------------------------
  // Filters
  // ---------------------------
  void _applyFilters() {
    List<Job> a = appliedJobs;
    List<Job> b = bookmarkedJobs;

    // 로컬 숨김
    a = a.where((j) => !hiddenJobIds.contains(j.id)).toList();
    b = b.where((j) => !hiddenJobIds.contains(j.id)).toList();

    // ✅ 지원현황: deleted 숨김 유지
    a = a.where((j) => j.status != 'deleted').toList();

    // ✅ 찜탭: 삭제된 공고는 숨기고 저장한 공고만 보여주기
    b = b.where((j) => j.status != 'deleted').toList();

    // 검색(둘 다 적용)
    if (searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim();
      a =
          a
              .where((j) => j.title.contains(q) || j.location.contains(q))
              .toList();
      b =
          b
              .where((j) => j.title.contains(q) || j.location.contains(q))
              .toList();
    }
    final visible = a;

    // ✅ 진행 필터: 지원현황 탭에서만 적용 (숫자 칸은 이 앞 목록에서 센다)
    if (filterStatus != '전체') {
      a = a.where((j) => _matchesActivityFilter(j, filterStatus)).toList();
    }
    // 할 일 → 답장 대기 → 지난 지원 순(같은 묶음 안은 원래 순서) — 지난 지원이 맨 위에 남던 것(12-15 검토)
    const rank = {'todo': 0, 'waiting': 1, 'done': 2};
    final order = {for (final (i, j) in a.indexed) j: i};
    a.sort((x, y) {
      final r = rank[_stage(x).group]!.compareTo(rank[_stage(y).group]!);
      return r != 0 ? r : order[x]!.compareTo(order[y]!);
    });

    if (!mounted) return;
    setState(() {
      _visibleApplied = visible;
      filteredApplied = a;
      filteredBookmarked = b; // ✅ 이제 deleted만 들어감
    });
  }

  // ---------------------------
  // Actions
  // ---------------------------
  void _showErrorSnackbar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 더보기 (2026-10): 빨간 아이콘 목록 → 공고 이름 + 글자 줄.
  /// 숨기기는 되돌리기 스낵바가 있어 확인 창 없이 바로 (메뉴→확인→되돌리기 3단계였다)
  void _showCardActions(Job job) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (sheetContext) => AppSheetFrame(
            title: job.title,
            bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetTile(
                  title: '목록에서 숨기기',
                  subtitle: '이 기기에서만 안 보여요',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _hide(job.id);
                  },
                ),
                if (job.status == 'active')
                  AppSheetTile(
                    title: '지원 취소',
                    destructive: true,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _confirmCancel(job);
                    },
                  ),
              ],
            ),
          ),
    );
  }

  Future<void> _hide(String jobId) async {
    hiddenJobIds.add(jobId);
    await _saveHiddenIds();
    _applyFilters();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('목록에서 숨겼어요.'),
        action: SnackBarAction(
          label: '되돌리기',
          onPressed: () async {
            hiddenJobIds.remove(jobId);
            await _saveHiddenIds();
            _applyFilters();
          },
        ),
      ),
    );
  }

  Future<void> _confirmCancel(Job job) async {
    final confirmed = await showAppSheet(
      context,
      title: '이 공고 지원을 취소할까요?',
      message: '취소한 지원은 되돌릴 수 없어요. 다시 하려면 새로 지원해야 해요.\n$applyCancelRule',
      confirmLabel: '지원 취소',
      cancelLabel: '닫기',
      destructive: true,
    );

    if (confirmed == true) {
      await _cancelApplication(job);
    }
  }

  Future<void> _cancelApplication(Job job) async {
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');

    if (workerId == null) {
      _showErrorSnackbar(Msg.loginExpired);
      return;
    }

    final uri = Uri.parse('$baseUrl/api/applications/cancel');

    try {
      final res = await AuthenticatedHttpClient.postJson(
        uri,
        body: {'jobId': job.id, 'workerId': workerId},
      );

      if (res.statusCode == 200) {
        if (!mounted) return;
        await showApplyCancelResult(context, res.body);
        await _loadAppliedJobs();
        _applyFilters();
      } else {
        debugPrint('지원 취소 실패 (${res.statusCode})');
        _showErrorSnackbar(Msg.applyCancelFailed);
      }
    } catch (e) {
      debugPrint('지원 취소 중 오류가 발생했습니다: $e');
      _showErrorSnackbar(Msg.applyCancelFailed);
    }
  }

  Future<void> _openChatRoom(Job job) async {
    final uri = Uri.parse(
      '$baseUrl/api/chat/get-room-by-id?jobId=${job.id}&workerId=${job.workerId}',
    );

    try {
      final res = await AuthenticatedHttpClient.get(uri);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final chatRoomId = data['chatRoomId'];
        final jobInfo = Map<String, dynamic>.from(data['jobInfo']);

        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (_) => ChatRoomScreen(chatRoomId: chatRoomId, jobInfo: jobInfo),
          ),
        );
      } else {
        debugPrint('채팅방 정보 요청 실패 (${res.statusCode})');
        _showErrorSnackbar(Msg.chatCreateFailed);
      }
    } catch (e) {
      debugPrint('네트워크 오류: $e');
      _showErrorSnackbar(Msg.network);
    }
  }

  // ---------------------------
  // UI — 토스형 (#719, 대표 12-02 시안): 알약 칩 → 숫자 칸(누르면 그 묶음만), 상태 색 글자 → 제목 옆 뱃지,
  // 회사 이름은 날짜 줄 앞에 합친다(넘치면 회사 이름부터 말줄임)
  // ---------------------------
  Widget _headerSearch() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: TextField(
        onChanged: (v) {
          searchQuery = v;
          _applyFilters();
        },
        decoration: const InputDecoration(
          prefixIcon: Icon(
            Icons.search_rounded,
            color: AppColors.textTertiary,
            size: 20,
          ),
          hintText: '제목 또는 지역으로 검색',
          hintStyle: TextStyle(color: AppColors.textTertiary, fontSize: AppFontSize.button),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          isDense: true,
        ),
      ),
    );
  }

  /// 고른 탭 = 검정 굵은 글자 + 파란 밑줄. 개수는 글자 그대로
  Widget _topTabs() {
    Widget tabItem({
      required int idx,
      required String title,
      }) {
      final selected = _tabIndex == idx;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tabIndex = idx),
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: selected ? AppColors.primaryDark : Colors.transparent, width: 2),
              ),
            ),
            child: Text(
              title,
              style: TextStyle(
                fontSize: AppFontSize.button,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? AppColors.textPrimary : AppColors.textTertiary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          // 숫자는 아래 할 일·답장 대기·지난 지원 칸에서 한 번만 (교차 검토 #13)
          tabItem(idx: 0, title: '지원 현황'),
          tabItem(idx: 1, title: '관심 공고'),
        ],
      ),
    );
  }

  static const _groups = {'todo': '할 일', 'waiting': '답장 대기', 'done': '지난 지원'};

  /// 숫자 칸: 할 일 · 답장 대기 · 지난 지원. 누르면 그 묶음만(고른 칸만 파랑), 다시 누르면 전체
  /// 맨 위 '다음 근무' — 확정된 근무 중 가장 가까운 한 건 (디자인 점수 12-05 다음 단계 1)
  DateTime? _hiredDay(Job j) =>
      DateTime.tryParse(splitWorkDays(_daysByJob['${j.id}']).hired.firstOrNull ?? '');

  /// 다음 근무 카드가 커서 답할 제안이 화면 밖으로 밀렸다 — 카드 위 한 줄. 하나면 바로 대화방, 여럿이면 할 일만
  Widget _offersRow(List<Job> offers) => TossCard(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: AppRow(
          title: '답할 근무 제안 ${offers.length}건',
          subtitle: offers.length == 1 ? offers.first.title : null,
          chevron: true,
          onTap: () {
            if (offers.length == 1) {
              _openChatRoom(offers.first);
              return;
            }
            setState(() => filterStatus = 'todo');
            _applyFilters();
          },
        ),
      ),
    ],
  );

  Widget _nextShiftCard(Job job) {
    final hired = _hiredDay(job); // 서버가 확정했다고 준 날
    final d = hired ?? job.startDate?.toLocal();
    final manyDays = hired == null && d != null && job.endDate != null && !DateUtils.isSameDay(d, job.endDate!.toLocal());
    final day = manyDays
        ? job.postingDays?.shortLabel ?? formatWorkDays(job.startDate, job.endDate, null)!
        : d == null
        ? (formatWeekdays(job.weekdays) ?? '일정은 채팅에서')
        : (dayWord(d, DateTime.now()) ??
              DateFormat('M월 d일 (E)', 'ko').format(d));
    final hours = job.workingHours.replaceAll('~', '').trim().isEmpty
        ? ''
        : job.workingHours;
    final place = [
      (job.company ?? '').trim(),
      areaOf(job.location),
    ].where((e) => e.isNotEmpty).join(' · ');
    return TossCard(
      title: '다음 근무',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [keepWords(day), if (hours.isNotEmpty) hours].join(manyDays ? '\n' : ' · '),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                job.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              if (place.isNotEmpty)
                Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textBody,
                  ),
                ),
              if (manyDays) ...[
                const SizedBox(height: 4),
                Text(keepWords('공고에 적힌 기간이에요. 확정한 날은 채팅에서 확인해 주세요.'), style: AppTextStyles.body2),
              ],
              const SizedBox(height: 12),
              AppPrimaryButton(
                label: '채팅에서 일정 확인',
                height: 48,
                onPressed: () => _openChatRoom(job),
              ),
              if (_assignmentByJob['${job.id}'] case final id?)
                Align(
                  alignment: Alignment.centerRight,
                  child: AppTextLink(
                    '출퇴근 기록',
                    gray: true,
                    icon: Icons.chevron_right_rounded,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => AriAssignmentScreen(id: id),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusStats() {
    return TossCard(children: [
      const SizedBox(height: 10),
      TossStats([
        for (final e in _groups.entries)
          TossStat.text(
            e.value,
            '${_activityCount(e.key)}',
            selected: filterStatus == e.key,
            onTap: () {
              setState(() => filterStatus = filterStatus == e.key ? '전체' : e.key);
              _applyFilters();
            },
          ),
      ]),
      const SizedBox(height: 10),
    ]);
  }

  bool _matchesActivityFilter(Job job, String key) =>
      key == '전체' || _stage(job).group == key;

  // 목록과 같은 대상(숨김·삭제·검색 반영)에서 센다 — 숫자와 목록이 어긋나지 않게
  int _activityCount(String key) =>
      _visibleApplied.where((job) => _matchesActivityFilter(job, key)).length;

  Widget _emptyView({required bool forBookmark}) {
    if (forBookmark ? _bookmarkFailed && bookmarkedJobs.isEmpty : _appliedFailed && appliedJobs.isEmpty) {
      return AppEmptyState(
        icon: Icons.wifi_off_rounded,
        title: forBookmark ? '관심 공고를 못 불러왔어요' : '지원 내역을 못 불러왔어요',
        message: '인터넷 연결을 확인하고 다시 불러와 주세요.',
        actionLabel: '다시 불러오기',
        onAction: _loadAll,
      );
    }
    if (searchQuery.trim().isNotEmpty) {
      return AppEmptyState(
        icon: Icons.search_off_rounded,
        title: '찾는 공고가 없어요',
        message: '공고 제목이나 지역을 다시 적어 주세요.',
      );
    }
    return AppEmptyState(
      icon:
          forBookmark
              ? Icons.favorite_border_rounded
              : Icons.work_outline_rounded,
      title: forBookmark ? '관심 공고가 아직 없어요' : '아직 지원한 알바가 없어요',
      message:
          forBookmark
              ? '마음에 드는 공고를 하트로 저장해두면\n나중에 빠르게 다시 볼 수 있어요.'
              : '지금 바로 동네 일자리를 찾아볼까요?',
      actionLabel: '공고 보러 가기',
      // 예전엔 popUntil(isFirst)였는데 탭 안이라 아무 일도 안 일어났다
      onAction:
          widget.onGoHome ??
          () => Navigator.popUntil(context, (r) => r.isFirst),
    );
  }

  /// 상태 색 → 뱃지 색 (apply_stage.dart가 정한 색을 그대로 따른다)
  static TossBadgeTone _toneOf(ApplyStage s) => switch (s.color) {
    AppColors.badgeUrgent => TossBadgeTone.orange,
    AppColors.primaryDark => TossBadgeTone.blue,
    AppColors.badgeSameDay => TossBadgeTone.green,
    AppColors.error => TossBadgeTone.red,
    _ => TossBadgeTone.neutral,
  };

  Widget _jobRow(Job job, {required bool bookmarkedTab}) {
    final reviewKey = '${job.clientId}-${job.title}';
    final reviewed = reviewStatusMap[reviewKey] == true;
    final isDeleted = job.status == 'deleted';
    final period = job.postingDays?.shortLabel ?? formatWorkDays(job.startDate, job.endDate, job.weekdays) ?? '';
    final hours =
        job.workingHours.replaceAll('~', '').trim().isEmpty
            ? ''
            : job.workingHours;

    final stage = _stage(job);
    final company = (job.company ?? '').trim();
    final head =
        company.isNotEmpty
            ? company
            : job.location.split(RegExp(r'\s+')).take(3).join(' ');
    final done = !bookmarkedTab && stage.group == 'done';
    final replySpeed =
        bookmarkedTab || stage.group != 'waiting'
            ? null
            : _replySpeedByJob['${job.id}'];
    final negotiable = isNegotiablePayType(job.payType);

    final when = [if (period.isNotEmpty) period, if (hours.isNotEmpty) hours].join(' · ');

    Widget link(String text, VoidCallback? onTap, {Color color = AppColors.primaryDark}) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        // 누를 곳이 없으면(onGoHome 없음 등) 파랗게 두지 않는다(CTA Blue — 12-15 디자인 점검)
        child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: onTap == null && color == AppColors.primaryDark ? AppColors.textTertiary : color)),
      ),
    );

    return InkWell(
      onTap:
          (bookmarkedTab && isDeleted)
              ? null
              : () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)),
                );
              },
      child: Opacity(
        opacity: (bookmarkedTab && isDeleted) ? 0.55 : 1.0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 4, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 지금 상태와 지원한 날이 먼저, 제목은 두 줄까지
                    if (!bookmarkedTab) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TossBadge(stage.label, tone: _toneOf(stage)),
                          if (_appliedAt['${job.id}'] case final at?)
                            Text('${at.month}월 ${at.day}일 지원', style: AppTextStyles.body2),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      keepWords(job.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: done ? AppColors.textSecondary : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(head, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
                    if (when.isNotEmpty) Text(when, style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
                    if (!bookmarkedTab)
                      if (dayStatusLine(_daysByJob['${job.id}'], isWorker: true, many: !DateUtils.isSameDay(job.startDate, job.endDate)) case final line?)
                        Text(keepWords(line), style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                    if (job.pay.isNotEmpty)
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: formatJobPay(job.pay, job.payType),
                            style: negotiable ? null : const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          if (!negotiable && job.payType.isNotEmpty) TextSpan(text: ' ${job.payType}'),
                        ]),
                        style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
                      ),
                    // 답장 전(waiting)인 지원만: 사장님이 봤는지
                    if (!bookmarkedTab && stage.group == 'waiting') ...[
                      const SizedBox(height: 4),
                      Text(
                        _ownerReadJobs.contains('${job.id}')
                            ? '사장님이 봤어요 · 답을 기다려요'
                            : '아직 확인 전이에요',
                        style: const TextStyle(fontSize: 14, color: AppColors.textTertiary),
                      ),
                    ],
                    if (replySpeed != null) ...[
                      const SizedBox(height: 4),
                      Text(replySpeed, style: const TextStyle(fontSize: 14, color: AppColors.textBody)),
                    ],
                    if (!bookmarkedTab)
                      if (_assignmentByJob['${job.id}'] case final id?)
                      Align(
                        alignment: Alignment.centerRight,
                        child: AppTextLink(
                          '출퇴근 기록',
                          gray: true,
                          icon: Icons.chevron_right_rounded,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => AriAssignmentScreen(id: id),
                            ),
                          ),
                        ),
                      ),

                    // 지금 할 일 하나를 버튼으로 — 상태와 같은 기준(apply_stage.dart)
                    if (!bookmarkedTab) ...[
                      const SizedBox(height: 10),
                      if (stage == ApplyStage.waitingLong && widget.onGoHome != null)
                        Row(children: [
                          Expanded(child: AppGrayButton(label: '다른 공고', height: 48, onPressed: widget.onGoHome)),
                          const SizedBox(width: 8),
                          Expanded(child: AppGrayButton(label: '채팅 열기', height: 48, tint: true, onPressed: () => _openChatRoom(job))),
                        ])
                      else
                        AppGrayButton(
                          label: stage.group == 'todo' ? stage.next! : '채팅 열기',
                          height: 48,
                          tint: !done,
                          onPressed: () => _openChatRoom(job),
                        ),
                    ],
                    // 끝난 지원 중 사장님과 이야기했고 근무일이 지난 것만 후기 (지원 취소·숨기기는 ⋯ 더보기).
                    // 작성한 후기는 기준과 상관없이 '작성 완료'로 보여준다
                    if (done && (reviewed || _reviewableJobs.contains('${job.id}')))
                      link(
                        reviewed ? '후기 작성 완료' : '후기 남기기 ›',
                        reviewed
                            ? null
                            : () => Navigator.pushNamed(
                              context,
                              '/review',
                              arguments: {
                                'jobId': job.id,
                                'clientId': job.clientId,
                                'jobTitle': job.title,
                                'companyName': job.company,
                              },
                            ),
                        color: reviewed ? AppColors.textTertiary : AppColors.primaryDark,
                      ),
                  ],
                ),
              ),

              // 오른쪽 아이콘 (채팅 · 더보기 / 관심 해제)
              const SizedBox(width: 4),
              Column(
                children: [
                  if (bookmarkedTab)
                    IconButton(
                      icon: const Icon(Icons.favorite_rounded, size: 22),
                      color: AppColors.badgeNew,
                      tooltip: '관심 해제',
                      onPressed: () => _removeBookmark(job),
                    )
                  else ...[
                    IconButton(
                      icon: const Icon(Icons.more_horiz_rounded, size: 22),
                      color: AppColors.textTertiary,
                      tooltip: '더보기',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showCardActions(job),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------
  // Build
  // ---------------------------
  @override
  Widget build(BuildContext context) {
    final list = _tabIndex == 0 ? filteredApplied : filteredBookmarked;
    final showStats = _tabIndex == 0 && appliedJobs.isNotEmpty;
    final listTitle = _tabIndex == 1 || filterStatus == '전체' ? null : _groups[filterStatus];
    final offers = _visibleApplied.where((j) => const {'채팅에서 답하기', '남은 날 답하기'}.contains(_stage(j).next)).toList();
    final nextShift = nearestShift(
      _visibleApplied.where((j) => _stage(j).next == '채팅에서 일정 확인' || _hiredDay(j) != null),
      DateTime.now(),
      hiredDay: _hiredDay,
    );

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.bgPage,
        appBar: AlbailjuAppBar(
          title: '지원',
          brand: true,
          actions: [
            IconButton(
              tooltip: '새로고침',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadAll,
            ),
            const SizedBox(width: 6),
          ],
        ),
        body:
            isLoading
                ? const AppSkeletonList()
                : Column(
                  children: [
                    _topTabs(),
                    // 지원 0건이면 검색창·'0'짜리 숫자 칸 없이 빈 화면 안내만 (평가 2026-10)
                    if (appliedJobs.isNotEmpty || bookmarkedJobs.isNotEmpty)
                      _headerSearch()
                    else
                      const SizedBox(height: 12),
                    Expanded(
                      child:
                          list.isEmpty && !showStats
                              ? _emptyView(forBookmark: _tabIndex == 1)
                              : ListView(
                                padding: const EdgeInsets.only(bottom: 24),
                                children: [
                                  if (_tabIndex == 0 && filterStatus == '전체') ...[
                                    if (nextShift != null && offers.isNotEmpty) _offersRow(offers),
                                    if (nextShift != null) _nextShiftCard(nextShift),
                                  ],
                                  if (showStats) _statusStats(),
                                  if (list.isEmpty)
                                    SizedBox(height: 360, child: _emptyView(forBookmark: false))
                                  else
                                    TossCard(
                                      title: listTitle,
                                      action: filterStatus != '전체' && _tabIndex == 0
                                          ? TossHeaderLink('전체보기', onTap: () {
                                              setState(() => filterStatus = '전체');
                                              _applyFilters();
                                            })
                                          : null,
                                      children: [
                                        for (var i = 0; i < list.length; i++) ...[
                                          if (i > 0) tossDivider,
                                          AppFadeSlideIn(
                                            key: ValueKey('act_${_tabIndex}_${list[i].id}'),
                                            index: i,
                                            child: _jobRow(list[i], bookmarkedTab: _tabIndex == 1),
                                          ),
                                        ],
                                      ],
                                    ),
                                ],
                              ),
                    ),
                  ],
                ),
      ),
    );
  }
}

/// 확정 근무 중 가장 가까운 한 건. 근무가 끝난 날짜는 빼고, 날짜 없는(장기·협의) 것은 맨 뒤
Job? nearestShift(Iterable<Job> confirmed, DateTime now, {DateTime? Function(Job)? hiredDay}) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime? day(DateTime? d) => d == null ? null : DateUtils.dateOnly(d.toLocal());
  final list = confirmed.where((j) {
    final last = day(j.endDate ?? j.startDate);
    return last == null || !last.isBefore(today);
  }).toList()
    ..sort((a, b) => (hiredDay?.call(a) ?? day(a.startDate) ?? DateTime(9999)).compareTo(hiredDay?.call(b) ?? day(b.startDate) ?? DateTime(9999)));
  return list.isEmpty ? null : list.first;
}

/// '회사 · 12.04 · 22:00~06:00 · 130,000원 일급' 한 줄 — 넘치면 회사 이름부터 말줄임 (대표 12-02)
class CompanyMetaLine extends StatelessWidget {
  final String company;
  final List<InlineSpan> rest;
  const CompanyMetaLine({super.key, required this.company, required this.rest});

  static const _style = TextStyle(fontSize: 14, color: AppColors.textBody, height: 1.4);

  @override
  Widget build(BuildContext context) {
    final restSpan = TextSpan(children: [if (company.isNotEmpty) const TextSpan(text: ' · '), ...rest]);
    if (company.isEmpty) {
      return Text.rich(restSpan, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style);
    }
    return LayoutBuilder(builder: (context, c) {
      final tp = TextPainter(
        text: TextSpan(style: DefaultTextStyle.of(context).style.merge(_style), children: [restSpan]),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final companyMax = (c.maxWidth - tp.width - 1).clamp(0.0, c.maxWidth);
      tp.dispose();
      // 회사 칸이 거의 없으면 회사 한 줄(말줄임) + 날짜·급여 한 줄 — 이어 쓰면 긴 회사 이름이 급여를 밀어냈다(320pt 시험)
      if (companyMax < 48) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(company, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style),
          Text.rich(TextSpan(children: rest), maxLines: 1, overflow: TextOverflow.ellipsis, style: _style),
        ]);
      }
      return Row(children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: companyMax),
          child: Text(company, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: _style),
        ),
        Flexible(child: Text.rich(restSpan, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style)),
      ]);
    });
  }
}
