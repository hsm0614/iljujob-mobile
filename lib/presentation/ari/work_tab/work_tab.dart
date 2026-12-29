import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/app_theme.dart';
import '../../../data/services/ari_ask_service.dart';
import '../../../data/services/ari_board_service.dart';
import '../../../data/services/ari_service.dart';
import '../../../data/services/work_confirmation_service.dart';
import '../../chat/checkin_request_sheet.dart' show showRejectCheckin;
import '../../../widget/app_ui.dart';
import '../../../widget/app_kit.dart';
import '../../../widget/picker_sheets.dart';
import '../../widgets/albailju_common.dart';
import '../ari_assignment_screen.dart';
import '../ari_guide.dart';
import '../ari_ask_sheet.dart';
import '../ari_owner_screens.dart';
import '../ari_agent_screen.dart';
import '../work_tab_paywall.dart';
import 'work_colors.dart';
part 'week.dart';
part 'actions.dart';
part 'week_records.dart';
part 'record_export.dart';
part 'month.dart';
part 'assistant.dart';

String _won(num n) => '${NumberFormat('#,###').format(n)}원';
String _timeRange(BoardJson slot) {
  String time(String hm) {
    final parts = hm.split(':');
    final hour = int.parse(parts.first);
    return parts[1] == '00' ? '$hour' : '$hour:${parts[1]}';
  }

  return "${time(slot['start'])}–${time(slot['end'])}";
}

String _shortDay(Object? date) {
  final d = DateTime.tryParse('$date');
  return d == null ? '' : "${d.month}/${d.day}(${'월화수목금토일'[d.weekday - 1]})";
}

Widget _card(List<Widget> children) => AppCard(children: children);
Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: KitText.cardTitle),
);
String _status(Map r) => switch (r['status']) {
  'work' => '근무 중',
  'late' => (r['late_min'] ?? 0) > 0 ? '지각 ${r['late_min']}분' : '지각',
  'no' => '기록 없음',
  'done' => '퇴근',
  'ok' => r['in_at'] != null && r['out_at'] == null ? '근무 중' : '정상',
  'missing_out' => '퇴근 기록 없음',
  'pending_fix' => '확인 중',
  'not_in' || 'absent' => '기록 없음',
  'on_time' => '정상',
  'working' => '근무 중',
  _ => '예정',
};

Widget _statusPill(BoardJson row) =>
    AppStatusChip(_status(row), tone: statusTone('${row['status']}'));

const _introKey = 'work_tab_intro_v1';

Future<bool> _showWorkIntro(BuildContext context) => showAppSheet(
  context,
  title: '근무 칸은 우리 가게 출퇴근·근무표예요',
  confirmLabel: '시작하기',
  child: const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text('근무표를 짜서 [보내기]하면 직원 휴대폰에 가요'),
      Text('직원은 출근·퇴근을 찍어요 — 앱·문자 링크·가게 QR 중 편한 걸로'),
      Text('시간을 고치면 이유를 적고 상대가 [맞아요]를 눌러야 확정돼요'),
      Text('이번 주 인건비도 찍은 시간으로 계산해 드려요(참고 금액)', style: AppTextStyles.caption),
    ],
  ),
);

bool _contactAbsent(String date, BoardJson row, DateTime? now) {
  final start = DateTime.tryParse("${date}T${row['start']}Z");
  var end = DateTime.tryParse("${date}T${row['end']}Z");
  if (start == null || end == null || now == null) return true;
  if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
  return end.difference(now) < const Duration(hours: 1);
}

class WorkTabHelpButton extends StatelessWidget {
  const WorkTabHelpButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '사용법',
    onPressed: () => _showWorkIntro(context),
    icon: const Icon(Icons.help_outline_rounded, size: 22),
  );
}

/// 지난 근무자(staff_status done·left)는 달력·기록에서 흐리게(12-08 근무 칸 가격, 웹 795b2f7c)
bool pastStaff(Map r) => const {'done', 'left'}.contains(r['staff_status']);
Widget dimIfPast(Map r, Widget child) => pastStaff(r) ? Opacity(opacity: 0.45, child: child) : child;

class WorkTab extends StatefulWidget {
  final AriBoardService service;
  final DateTime? date;
  final int initialTab;
  /// 바깥(아래 할 일 띠·홈·아리)에서 근무 칸으로 보낼 때마다 바뀌는 값 — 이미 근무 칸이 떠 있어도 initialTab 칸으로 옮긴다(12-09 [확인] 눌러도 안 옮겨지던 것)
  final int jump;
  const WorkTab({
    this.initialTab = 0,
    this.jump = 0,
    super.key,
    this.service = const AriBoardService(),
    this.date,
  });
  @override
  State<WorkTab> createState() => _WorkTabState();
}

class _WorkTabState extends State<WorkTab> {
  static const tabs = ['근무표', '출퇴근', '급여', '직원'];
  int tab = 0;
  bool weekBySite = true, payBySite = false, busy = false;
  int weekOffset = 0;
  int monthOffset = 0;
  int? selectedSite;
  bool formerStaff = false, fixedOnly = false;
  String? clockFilter;
  BoardJson? monthData;
  List<BoardJson> currentSites = [];
  String payPeriod = '이번 달';
  late DateTime day;
  late Future<BoardJson> pending;
  AriBoardService get api => widget.service;
  DateTime get monday => day
      .subtract(Duration(days: day.weekday - 1))
      .add(
        Duration(
          days:
              tab == 0
                  ? 7 * weekOffset
                  : tab == 2 && payPeriod == '지난주'
                  ? -7
                  : 0,
        ),
      );
  String dateAt(int i) => ariYmd(monday.add(Duration(days: i)));
  @override
  void didUpdateWidget(covariant WorkTab old) {
    super.didUpdateWidget(old);
    if (widget.jump != old.jump) {
      setState(() => tab = const [0, 0, 1, 3, 2][widget.initialTab.clamp(0, 4)]);
      _logTab();
    }
  }

  @override
  void initState() {
    super.initState();
    tab = const [0, 0, 1, 3, 2][widget.initialTab.clamp(0, 4)];
    _logTab();
    pending = load();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted ||
          prefs.getBool(_introKey) == true ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final sheet = _showWorkIntro(context);
      await prefs.setBool(_introKey, true);
      await sheet;
    });
  }

  Future<BoardJson> load() async {
    final today = widget.date ?? DateTime.parse(ariTodayYmd());
    day = DateTime.utc(today.year, today.month, today.day);
    final requests = <String, Future<BoardJson>>{
      'sites': api.sites(),
      'week': api.week(dateAt(0)),
      // 홈 '무료 기간 D-N' — 옛 서버·실패면 빈 맵(한 줄 안 보임)
      if (tab == 0) 'records': api.records(ariYmd(widget.date ?? DateTime.parse(ariTodayYmd())), selectedSite).catchError((Object _) => <String, dynamic>{}),
      if (tab == 0) 'plan': api.plan().catchError((Object _) => <String, dynamic>{}),
    };
    if (tab == 1) requests['today'] = api.today(ariYmd(day));
    if (tab == 0) {
      final first = DateTime.utc(day.year, day.month + monthOffset);
      final gridStart = first.subtract(Duration(days: first.weekday - 1));
      for (var i = 0; i < 6; i++) {
        requests['month$i'] = api.week(
          ariYmd(gridStart.add(Duration(days: 7 * i))),
        );
      }
    }
    if (tab == 1) {
      requests['slotsToday'] = api.request(
        'GET',
        '/slots?from=${ariYmd(day)}&to=${ariYmd(day)}',
      );
      requests['lastWeek'] = api.weekRecords(previousMonday(day));
      requests['records'] = api.records(ariYmd(day), selectedSite);
      requests['yesterday'] = api.records(
        ariYmd(day.subtract(const Duration(days: 1))),
        selectedSite,
      );
    }
    if (tab == 0 || tab == 3) {
      requests['staff'] = api.staff(
        tab == 3 && formerStaff ? 'left' : 'active',
      );
    }
    if (tab == 2) {
      final month = payPeriod == '이번 달';
      final (from, to) = payRange();
      // 급여 참고가 막혀도(402) 탭은 열고, 그 자리에 구독 안내를 둔다
      requests['pay'] = api.pay(from, to, payBySite && selectedSite == null, selectedSite).catchError(
        (Object e) => <String, dynamic>{'paid_block': (e as WorkTabPaid).data},
        test: (e) => e is WorkTabPaid,
      );
      requests['attendance'] = api.attendance(month ? 'month' : 'week', from, selectedSite);
    }
    final values = await Future.wait(requests.values);
    return Map.fromIterables(requests.keys, values);
  }

  Widget weekPicker() => Row(
    children: [
      IconButton(
        tooltip: '지난주',
        icon: const Icon(Icons.chevron_left),
        onPressed: () {
          weekOffset--;
          refresh();
        },
      ),
      Expanded(
        child: Text(
          '${ariDay(dateAt(0))} – ${ariDay(dateAt(6))}',
          style: AppTextStyles.body2,
          textAlign: TextAlign.center,
        ),
      ),
      IconButton(
        tooltip: '다음 주',
        icon: const Icon(Icons.chevron_right),
        onPressed: () {
          weekOffset++;
          refresh();
        },
      ),
    ],
  );
  void changeWeekView(bool value) => setState(() => weekBySite = value);
  void refresh() => setState(() {
    pending = load();
  });
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      // 근무 칸 유료 막힘(402)은 문구 대신 구독 시트(12-08 근무 칸 가격)
      if (!mounted || await handleWorkTabPaid(context, e) || !mounted) return;
      if (e is AriException && e.conflicts.isNotEmpty) {
        await showShiftOverlap(context, e);
      } else {
        notice('$e');
      }
    } finally {
      if (mounted) {
        busy = false;
        refresh();
      }
    }
  }

  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> detail(int id, {bool missing = false}) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AriAssignmentScreen(id: id, editMissingOut: missing),
    ),
  );
  Widget toggle(bool site, ValueChanged<bool> changed) => AppSegment<bool>(
    items: const [(true, '현장별'), (false, '사람별')],
    value: site,
    onChanged: changed,
  );
  String get siteName =>
      currentSites.where((s) => s['id'] == selectedSite).firstOrNull?['name'] ??
      (currentSites.isEmpty ? '우리 가게' : currentSites.first['name']);

  void goTab(int i) {
    if (tab != i && i == 0) weekOffset = 0;
    tab = i;
    _logTab();
    refresh();
  }

  // 새 근무 칸 쓰임 기록(12-09 대표 "새 상품 쓰는 거 기록") — app_screen_events, 같은 칸 5분 안 중복은 서비스가 거른다
  void _logTab() => ScreenAnalyticsService.instance.logScreenView(
    const ['work_schedule', 'work_attendance', 'work_pay', 'work_staff'][tab.clamp(0, 3)],
  );

  Future<void> addShift() => run(() async {
    final staff = boardRows(monthData?['staff']?['staff']);
    await editSlot({
      'date': ariYmd(day),
      if (staff.isNotEmpty) 'staff_id': staff.first['id'],
      if (staff.isNotEmpty) 'name': staff.first['name'],
    }, currentSites);
  });

  Future<void> copyPrevMonth() => run(() async {
    final month = DateTime.utc(day.year, day.month + monthOffset);
    final ok = await showAppSheet(
      context,
      title: '지난달 그대로 복사',
      message: '지난달 근무를 ${month.month}월로 복사할까요? 이미 있는 근무는 건너뛰어요.',
      confirmLabel: '복사하기',
      cancelLabel: '취소',
    );
    if (!ok) return;
    final result = await api.copySlots(
      ariYmd(DateTime.utc(month.year, month.month - 1)),
      ariYmd(month),
      'month',
    );
    if (mounted) {
      notice(
        '${result['created'] ?? 0}개 복사했어요 · ${result['skipped'] ?? 0}개 건너뛰었어요',
      );
    }
  });

  /// 맨 위 "2026.12 ▾" — 달 고르기.
  Future<void> pickMonth() async {
    final base = DateTime.utc(day.year, day.month);
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                const AppSheetHeader('달 고르기'),
                for (final o in [-2, -1, 0, 1, 2])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: AppRow(
                      title: () {
                        final m = DateTime.utc(base.year, base.month + o);
                        return '${m.year}년 ${m.month}월${o == 0 ? ' · 이번 달' : ''}';
                      }(),
                      titleColor: o == monthOffset ? AppColors.primaryDark : null,
                      trailing:
                          o == monthOffset
                              ? const Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: AppColors.primaryDark,
                              )
                              : null,
                      onTap: () => Navigator.pop(ctx, o),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
    );
    if (picked == null) return;
    monthOffset = picked;
    goTab(0);
  }

  /// 아리 — 보던 현장·날짜의 확인할 일. 답을 고르고 오면 이 칸의 그 탭으로(현장 유지)
  Future<void> openAri() async {
    final picked = await Navigator.push<(String, BoardJson?)>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkAriScreen(
          service: api,
          day: day,
          site: selectedSite,
          siteName: currentSites.length > 1 && selectedSite == null ? '모든 현장' : siteName,
        ),
      ),
    );
    if (!mounted) return;
    final slot = picked?.$2;
    if (slot != null) {
      final d = DateTime.parse('${slot['date']}');
      return run(() async => fill(slot, await api.week(ariYmd(d.subtract(Duration(days: d.weekday - 1)))), currentSites));
    }
    final to = workAriTabs[picked?.$1];
    if (to != null) return goTab(to);
    refresh();
  }

  /// ☰ — 보기·설정 모음(칸마다 있던 안내·버튼을 여기로).
  Future<void> openMenu() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                const AppSheetHeader('근무 칸'),
                for (final (key, icon, title, sub) in [
                  if (currentSites.length > 1)
                    ('site', Icons.storefront_outlined, '현장 바꾸기', siteName),
                  (
                    'method',
                    Icons.qr_code_2_rounded,
                    '출근 방법',
                    '앱 · 문자 링크 · 가게 QR',
                  ),
                  (
                    'export',
                    Icons.file_download_outlined,
                    '근무 기록 받기',
                    '기간을 골라 파일로',
                  ),
                  ('agent', Icons.auto_awesome_outlined, '아리에게 맡기기', '저녁 하루 정리 · 빠진 퇴근 챙기기'),
                  ('site_add', Icons.add_business_outlined, '다른 현장 추가', ''),
                  ('help', Icons.help_outline_rounded, '사용법 다시 보기', ''),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: AppRow(
                      leading: Icon(
                        icon,
                        size: 22,
                        color: AppColors.textSecondary,
                      ),
                      title: title,
                      subtitle: sub.isEmpty ? null : sub,
                      chevron: true,
                      onTap: () => Navigator.pop(ctx, key),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'site':
        await _chooseSite(currentSites);
      case 'method':
        await showAttendanceMethods();
      case 'export':
        await showRecordExport(context, api);
      case 'agent':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AriAgentScreen()));
      case 'site_add':
        await run(addSite);
      case 'help':
        await _showWorkIntro(context);
    }
  }

  /// (+) — 근무 넣기 · 빈자리 공고 · 지난달 복사.
  Future<void> openPlus(BuildContext anchor) async {
    final box = anchor.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset.zero);
    final size = MediaQuery.sizeOf(context);
    final pick = await showMenu<String>(
      context: context,
      color: AppColors.bgCard,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: RelativeRect.fromLTRB(
        size.width - 220,
        at.dy + box.size.height,
        16,
        0,
      ),
      items: [
        for (final (key, icon, label) in [
          ('add', Icons.edit_calendar_outlined, '근무 넣기'),
          ('post', Icons.campaign_outlined, '빈자리 공고'),
          ('copy', Icons.content_copy_rounded, '지난달 복사'),
        ])
          PopupMenuItem(
            value: key,
            height: 48,
            child: Row(
              children: [
                Icon(icon, size: 20, color: AppColors.textSecondary),
                const SizedBox(width: 12),
                Text(label, style: KitText.name),
              ],
            ),
          ),
      ],
    );
    if (!mounted) return;
    switch (pick) {
      case 'add':
        await addShift();
      case 'post':
        await Navigator.pushNamed(context, '/post_job');
      case 'copy':
        await copyPrevMonth();
    }
  }

  // 12-07 대표: 채팅·마이와 같은 탭 제목(파란 작은 글씨) — 달·현장은 탭 아래 알약으로 내린다
  Widget header() => AlbailjuAppBar(
    title: '근무',
    brand: true,
    actions: [
      TextButton(
        onPressed: openAri,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [const ExcludeSemantics(child: Iljui(size: 24, mood: IljuiMood.happy)), Text('아리', style: KitText.name)],
        ),
      ),
      IconButton(
        tooltip: '확인할 출퇴근 기록',
        icon: const Icon(Icons.notifications_none_rounded),
        onPressed: () => goTab(1),
      ),
      IconButton(
        tooltip: '메뉴',
        icon: const Icon(Icons.menu_rounded),
        onPressed: openMenu,
      ),
      const SizedBox(width: 4),
    ],
  );

  Widget pill(String label, VoidCallback? onTap) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: AppColors.textPrimary,
      disabledForegroundColor: AppColors.textPrimary,
      backgroundColor: AppColors.bgCard,
      side: const BorderSide(color: AppColors.border),
      shape: const StadiumBorder(),
      padding: EdgeInsets.fromLTRB(14, 0, onTap == null ? 14 : 8, 0),
      minimumSize: const Size(0, 36),
    ),
    onPressed: onTap,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .42,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (onTap != null) const Icon(Icons.arrow_drop_down, size: 20),
      ],
    ),
  );

  // 달은 근무표에서만 쓴다. 현장은 근무표·출퇴근·급여가 같은 값(selectedSite)을 본다.
  Widget filterRow() {
    final multi = currentSites.length > 1;
    if (tab == 3 || (tab > 0 && !multi)) return const SizedBox.shrink();
    final m = DateTime.utc(day.year, day.month + monthOffset);
    return Container(
      width: double.infinity,
      // 출퇴근은 회색 바탕 — 아래 상태 알약과 한 띠로
      color: tab > 0 ? AppColors.bgPage : AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (tab == 0) pill('${m.year}년 ${m.month}월', pickMonth),
          if (currentSites.isNotEmpty)
            pill(
              multi && selectedSite == null ? '모든 현장' : siteName,
              multi ? () => _chooseSite(currentSites) : null,
            ),
        ],
      ),
    );
  }

  Widget tabRow() => Container(
    width: double.infinity,
    alignment: Alignment.centerLeft,
    decoration: const BoxDecoration(
      color: AppColors.bgCard,
      border: Border(bottom: BorderSide(color: AppColors.borderSub)),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(children: [
      Expanded(child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            InkWell(
              onTap: () => goTab(i),
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          i == tab ? AppColors.textPrimary : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  tabs[i],
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: i == tab ? FontWeight.w700 : FontWeight.w500,
                    color:
                        i == tab
                            ? AppColors.textPrimary
                            : AppColors.textTertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    )),
      // 떠 있는 ＋가 토·일 칸을 덮었다(12-25 Codex) → 탭 줄 오른쪽
      if (tab == 0)
        Builder(
          builder: (at) => IconButton(
            tooltip: '근무 넣기 메뉴',
            onPressed: () => openPlus(at),
            icon: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: AppColors.primaryDark, shape: BoxShape.circle),
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
            ),
          ),
        ),
    ]),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      header(),
      tabRow(),
      FutureBuilder<BoardJson>(
        future: pending,
        builder: (_, snap) {
          final d = snap.data;
          if (d != null) {
            currentSites = boardRows(d['sites']['sites'] ?? d['week']['sites']);
          }
          return filterRow();
        },
      ),
      Expanded(
        child: FutureBuilder<BoardJson>(
          future: pending,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const AppSkeletonList();
            }
            if (snap.hasError) {
              return Center(
                child: AppHeadPill(
                  '근무 정보를 다시 불러오기',
                  filled: false,
                  onPressed: refresh,
                ),
              );
            }
            final data = snap.requireData, week = data['week'] as BoardJson;
            final sites = boardRows(data['sites']['sites'] ?? week['sites']);
            currentSites = sites;
            final shifts = boardRows(data['attendance']?['shifts']);
            final staffRows = boardRows(data['staff']?['staff']);
            Widget arrivalButton() => Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.how_to_reg_outlined),
                label: const Text('오늘·내일 출근 확인하기'),
                onPressed: () => showAriAskSheet(
                  context,
                  first: '오늘 내일 출근 확인',
                  onOpen: (route, _) {
                    final to = workAriTabs[route];
                    if (to == null || !mounted) return false;
                    goTab(to); // 앱을 처음부터 다시 열지 않고 고른 현장을 지킨다
                    return true;
                  },
                ),
              ),
            );
            if (tab == 0 && staffRows.isEmpty) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                children: [
                  arrivalButton(),
                  const Text('근무 관리를 시작해 볼까요?', style: KitText.cardTitle),
                  const SizedBox(height: 4),
                  const Text(
                    '직원을 넣으면 근무표를 짜고 출퇴근을 확인할 수 있어요',
                    style: KitText.meta,
                  ),
                  const SizedBox(height: 16),
                  AppCard(
                    children: [
                      const AppRow(title: '① 직원 1명 넣기'),
                      AppPrimaryButton(
                        label: '직원 추가',
                        onPressed:
                            () => run(() async {
                              await showAriAddStaffSheet(context);
                            }),
                      ),
                      const SizedBox(height: 8),
                      const AppRow(
                        title: '② 근무 1개 넣기',
                        subtitle: '직원을 넣은 뒤에 할 수 있어요',
                        divider: true,
                      ),
                      AppRow(
                        title: '③ 직원에게 맞는 출근 방법 보기',
                        divider: true,
                        chevron: true,
                        onTap: showAttendanceMethods,
                      ),
                    ],
                  ),
                  AppCard(
                    children: [
                      AppRow(
                        leading: const Icon(
                          Icons.campaign_outlined,
                          color: AppColors.textSecondary,
                        ),
                        title: '공고로 사람 구하기',
                        chevron: true,
                        onTap: () => Navigator.pushNamed(context, '/post_job'),
                      ),
                    ],
                  ),
                ],
              );
            }
            final sections = switch (tab) {
              0 => [WorkTabFreeLine(data['plan'] as Map?), ...monthSections(data, sites)],
              1 => recordSections(data, sites),
              2 when data['pay']?['paid_block'] is Map => [_payLocked(WorkTabPaid(data['pay']['paid_block'] as Map))],
              // 서버가 고른 현장만 줬다고 답해야 그 현장 급여로 보인다. 옛 서버는 전체를 준다
              2 when selectedSite != null && !_siteConfirmed(data) => [_siteUnknown()],
              2 => paySections(data, sites, shifts),
              3 => peopleSections(data, sites),
              _ => <Widget>[],
            };
            final unpublished = tab == 0 ? monthUnpublished(data) : 0;
            return Container(
              // 달력·직원은 흰 바탕, 출퇴근·급여는 회색 바탕 위 카드(기그 허브)
              color: tab == 1 || tab == 2 ? AppColors.bgPage : AppColors.bgCard,
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        RefreshIndicator(
                          onRefresh: () async {
                            refresh();
                            await pending;
                          },
                          child: ListView(
                            key: ValueKey(tab),
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              tab == 0 ? 4 : 12,
                              12,
                              tab == 0 ? 4 : 12,
                              24,
                            ),
                            children: [if (tab == 0 || tab == 1) arrivalButton(), ...sections],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (unpublished > 0)
                    Container(
                      decoration: const BoxDecoration(
                        color: AppColors.bgCard,
                        border: Border(
                          top: BorderSide(color: AppColors.borderSub),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${selectedSite == null ? '' : '모든 현장에서 '}바꾼 근무 $unpublished건 · 아직 직원에게 안 갔어요',
                                style: KitText.meta,
                              ),
                              const SizedBox(height: 8),
                              AppPrimaryButton(
                                label: '근무표 보내기',
                                onPressed:
                                    busy
                                        ? null
                                        : () => run(() async {
                                          if (!await confirmPublishScope(data, unpublished) || !mounted) return;
                                          final result = await publishMonth(
                                            data,
                                          );
                                          if (mounted) {
                                            await showLinks(
                                              result['link_shares'],
                                              '근무표를 반영했어요',
                                            );
                                          }
                                        }),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );

  Future<void> contactAbsent(
    int assignment,
    BoardJson? todo,
    BoardJson week,
    BoardJson data,
  ) async {
    final detail =
        todo?['chat_room_id'] != null
            ? todo!
            : await api.request('GET', '/assignments/$assignment');
    if (!mounted) return;
    if (await openAriWorkChat(context, detail, owner: true) || !mounted) {
      return;
    }
    final slot =
        weekSlots(
          week,
        ).where((s) => s['assignment_id'] == assignment).firstOrNull;
    final phone =
        detail['staff']?['phone'] ??
        boardRows(
          data['staff']?['staff'],
        ).where((s) => s['id'] == slot?['staff_id']).firstOrNull?['phone'];
    if (phone != null && await launchUrl(Uri(scheme: 'sms', path: '$phone'))) {
      return;
    }
    if (mounted) notice('연결할 채팅방이나 연락처가 없어요.');
  }

  bool _needsCheck(BoardJson r) => const {'missing_out', 'no', 'absent', 'not_in'}.contains(r['status']);

  String _clockGroup(BoardJson row) {
    if (row['in_at'] == null)
      return row['status'] == 'plan' ? 'plan' : 'missing';
    if (row['out_at'] != null) return 'done';
    return 'work';
  }

  String _punchMethod(BoardJson data, Object? assignmentId) {
    for (final slot in boardRows(data['slotsToday']?['slots'])) {
      for (final a in boardRows(slot['assignments'])) {
        if (a['id'] != assignmentId) continue;
        final punch = a['punch_summary']?['in'];
        if (punch is! Map) return '';
        if (punch['side'] == 'owner') return '대신 적음';
        return switch (punch['method']) {
          'app' => '앱',
          'qr' => 'QR',
          'link' => '문자 링크',
          _ => '',
        };
      }
    }
    return '';
  }

  /// 기록 없음 줄의 버튼 하나: 끝나기 1시간 전부터는 연락, 그 전엔 대타 찾기.
  Future<void> _absentAction(
    BoardJson r,
    DateTime date,
    BoardJson data,
    List<BoardJson> sites,
    bool contact,
  ) async {
    if (contact) {
      await contactAbsent(r['assignment_id'], null, data['week'], data);
      return;
    }
    final slot =
        r['slot_id'] != null
            ? {...r, 'date': ariYmd(date)}
            : weekSlots(data['week'])
                .where((s) => s['assignment_id'] == r['assignment_id'])
                .firstOrNull;
    if (slot != null) {
      await fill(slot, data['week'], sites);
    } else {
      notice('근무표를 새로 확인해 주세요.');
    }
  }

  Widget _recordCard(
    BoardJson r,
    String key,
    BoardJson data,
    List<BoardJson> sites, {
    bool first = false,
  }) {
    final date = key == 'records' ? day : day.subtract(const Duration(days: 1));
    final absent = ['no', 'absent', 'not_in'].contains(r['status']);
    final contact =
        absent && _contactAbsent(ariYmd(date), r, ariKst(data['today']['now']));
    final method = _punchMethod(data, r['assignment_id']);
    final siteName =
        sites.length > 1
            ? '${sites.where((s) => s['id'] == r['site_id']).firstOrNull?['name'] ?? ''}'
            : '';
    final time =
        r['in_at'] == null
            ? '${r['start']}–${r['end'] ?? ''} 예정'
            : '${ariHm(r['in_at'])} 출근${r['out_at'] != null ? ' · ${ariHm(r['out_at'])} 퇴근' : ''}';
    String? label;
    VoidCallback? onAction;
    if (absent) {
      label = contact ? '연락해 보기' : '대타 찾기';
      onAction = () => run(() => _absentAction(r, date, data, sites, contact));
    } else if (r['status'] == 'missing_out') {
      // 아직 일하는 중인 사람 줄에는 안 둔다(누르면 상세에서 적을 수 있다)
      label = '퇴근 적기';
      onAction = () => run(() => detail(r['assignment_id'], missing: true));
    }
    // 12-07 대표 "출퇴근 안 버튼·UI 별로" — 사람마다 큰 카드+꽉 찬 회색 버튼 → 직원 목록과 같은 줄
    return AriSpot('rec_${r['assignment_id']}', child: AppRow(
      divider: !first,
      leading: dimIfPast(r, AppPersonAvatar('${r['name']}', id: r['staff_id'], size: 40)),
      title: '${r['name']}',
      titleColor: pastStaff(r) ? AppColors.textSecondary : null,
      titleTail: _statusPill(r),
      subtitle: [
        if (siteName.isNotEmpty) siteName,
        time,
        if (method.isNotEmpty) method,
      ].join(' · '),
      trailing:
          label == null
              ? null
              : SizedBox(
                width: 92,
                child: AppGrayButton(
                  label: label,
                  height: 36,
                  onPressed: onAction,
                ),
              ),
      chevron: label == null,
      onTap:
          () => run(
            () =>
                r['in_at'] == null && key == 'records'
                    ? _missingSheet(r, data, sites)
                    : detail(
                      r['assignment_id'],
                      missing: r['status'] == 'missing_out',
                    ),
          ),
    ));
  }

  List<Widget> recordSections(BoardJson data, List<BoardJson> sites) {
    final rows = boardRows(data['records']?['rows']);
    final review = boardReviewCount(data['lastWeek']);
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          spacing: 6,
          children: [
            AppFilterPill(
              '전체 ${rows.length}',
              selected: clockFilter == null,
              onTap: () => setState(() => clockFilter = null),
            ),
            for (final entry in const [
              ('missing', '기록 없음'), // 먼저 볼 것 — 끝에 있어 좁은 화면에서 잘렸다
              ('work', '일하는 중'),
              ('plan', '출근 전'),
              ('done', '퇴근'),
            ])
              AppFilterPill(
                '${entry.$2} ${rows.where((r) => _clockGroup(r) == entry.$1).length}',
                selected: clockFilter == entry.$1,
                onTap:
                    () => setState(
                      () =>
                          clockFilter =
                              clockFilter == entry.$1 ? null : entry.$1,
                    ),
              ),
          ],
        ),
      ),
      if (review > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: const Color(0xFFFDF1DF),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () async {
                final lastMonday = previousMonday(day);
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder:
                        (_) =>
                            WeekRecordsScreen(service: api, monday: lastMonday),
                  ),
                );
                refresh();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        selectedSite == null ? '확인할 것 $review건' : '모든 현장 지난주 확인할 것 $review건',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      for (final key in ['records', 'yesterday']) ...[
        // 알바생 '출근 요청'(위치 밖) — 채팅까지 가지 않고 여기서 바로(12-07 퍼널 A1)
        for (final q in boardRows(data[key]['checkin_requests']))
          AppCard(
            title: '확인해 주세요',
            children: [
              Text("${q['name']}님이 출근 확인을 요청했어요", style: KitText.name),
              const SizedBox(height: 2),
              Text(
                [
                  if (q['start'] != null) "${q['start']} 시작",
                  if (q['requested_at'] != null)
                    "${ariHm(q['requested_at'])}에 요청",
                  if (q['reason'] != null) "${q['reason']}",
                ].join(' · '),
                style: KitText.meta,
              ),
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: AppGrayButton(
                      label: '아니에요',
                      onPressed: () async {
                        final reason = await showRejectCheckin(context);
                        if (reason == null) return;
                        await run(
                          () => WorkConfirmationService.decideCheckin(
                            q['confirmation_id'],
                            q['id'],
                            rejectReason: reason,
                          ),
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: AppPrimaryButton(
                      label: '출근 맞아요',
                      height: 44,
                      onPressed:
                          () => run(
                            () => WorkConfirmationService.decideCheckin(
                              q['confirmation_id'],
                              q['id'],
                            ),
                          ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        for (final c in boardRows(data[key]['corrections']))
          AppCard(
            title: '확인해 주세요',
            children: [
              Text("${c['name']}님이 고쳐 달래요", style: KitText.name),
              const SizedBox(height: 2),
              // 무엇이 바뀌는지(퇴근 22:29 → 22:35) — 이유만 보여 줬다(12-07 퍼널 08c)
              if (correctionChanges(c).isNotEmpty)
                Text(correctionChanges(c), style: KitText.name),
              Text(
                c['reason']?.toString() ?? '고친 이유를 확인해 주세요.',
                style: KitText.meta,
              ),
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: AppGrayButton(
                      label: '다르게 고치기',
                      onPressed: () => run(() => detail(c['assignment_id'])),
                    ),
                  ),
                  Expanded(
                    child: AppPrimaryButton(
                      label: '맞아요',
                      height: 44,
                      onPressed:
                          c['by'] == 'worker' && c['kind'] == 'open'
                              ? () => run(() async {
                                await api.request(
                                  'POST',
                                  "/corrections/${c['id']}/answer",
                                  {'answer': 'agree'},
                                );
                              })
                              : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        Builder(
          builder: (_) {
            final shown = [
              for (final r in boardRows(data[key]['rows']))
                if (clockFilter == null ||
                    key != 'records' ||
                    _clockGroup(r) == clockFilter)
                  r,
            ];
            // 확인할 사람(퇴근 기록 없음 → 출근 기록 없음)이 앞날 빈자리나 잘 일하는 사람보다 먼저
            final check = [
              ...shown.where((r) => r['status'] == 'missing_out'),
              ...shown.where((r) => r['status'] != 'missing_out' && _needsCheck(r)),
            ];
            if (check.isNotEmpty && clockFilter == null) {
              final rest = shown.where((r) => !check.contains(r)).toList();
              final label = key == 'records' ? '오늘 ${ariDay(ariYmd(day))}' : '어제';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    title: '$label 확인할 기록 ${check.length}건',
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
                    children: [
                      for (var i = 0; i < check.length; i++)
                        _recordCard(check[i], key, data, sites, first: i == 0),
                    ],
                  ),
                  if (rest.isNotEmpty)
                    AppCard(
                      title: '$label 그 외 근무 ${rest.length}명',
                      padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
                      children: [
                        for (var i = 0; i < rest.length; i++)
                          _recordCard(rest[i], key, data, sites, first: i == 0),
                      ],
                    ),
                ],
              );
            }
            return AppCard(
              title: key == 'records' ? '오늘 ${ariDay(ariYmd(day))}' : '어제',
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
              children: [
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      clockFilter != null
                          ? '이 조건에 맞는 기록이 없어요. 위에서 다른 걸 골라 보세요'
                          : key == 'records'
                          ? '오늘 출근할 직원이 없어요. 근무표 탭에서 근무를 넣으면 여기서 출근을 확인해요'
                          : '어제 기록은 없어요',
                      style: KitText.meta,
                    ),
                  ),
                for (var i = 0; i < shown.length; i++)
                  _recordCard(shown[i], key, data, sites, first: i == 0),
              ],
            );
          },
        ),
      ],
    ];
  }

  Future<void> _missingSheet(
    BoardJson row,
    BoardJson data,
    List<BoardJson> sites,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder:
          (ctx) => AppSheetFrame(
            title: '${row['name']}님 출근 기록이 없어요',
            subtitle: '아직 답이 없어요. 결근으로 치지 않아요.',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in const [
                  ('연락하기', Icons.chat_bubble_outline),
                  ('대신 적기', Icons.edit_outlined),
                  ('대타 찾기', Icons.person_search_outlined),
                  ('쉰 걸로', Icons.event_busy_outlined),
                ])
                  AppRow(
                    leading: Icon(
                      item.$2,
                      size: 22,
                      color: AppColors.textSecondary,
                    ),
                    title: item.$1,
                    onTap: () => Navigator.pop(ctx, item.$1),
                  ),
              ],
            ),
          ),
    );
    if (action == null || !mounted) return;
    final slot =
        weekSlots(
          data['week'],
        ).where((s) => s['assignment_id'] == row['assignment_id']).firstOrNull;
    if (action == '연락하기') {
      await contactAbsent(row['assignment_id'], null, data['week'], data);
    } else if (action == '대신 적기') {
      await detail(row['assignment_id'], missing: true);
    } else if (action == '대타 찾기' && slot != null) {
      await fill(slot, data['week'], sites);
    } else if (action == '쉰 걸로' && slot != null) {
      final ok = await showAppSheet(
        context,
        title: '이날 쉬는 날로 적을까요?',
        message: '직원에게 근무표를 다시 보내야 알려져요.',
        confirmLabel: '쉬는 날로',
        cancelLabel: '취소',
      );
      if (ok) {
        if (slot['schedule_id'] != null) {
          await AriService.scheduleOff(
            (slot['schedule_id'] as num).toInt(),
            '${slot['date']}',
          );
        } else {
          await api.remove(slot['slot_id']);
        }
      }
    }
  }

  List<Widget> peopleSections(BoardJson data, List<BoardJson> sites) {
    final staff = boardRows(data['staff']['staff']);
    final people =
        staff.map((s) {
          final week =
              boardRows(
                data['week']['people'],
              ).where((p) => p['staff_id'] == s['id']).firstOrNull;
          return <String, dynamic>{
            'staff_id': s['id'],
            'name': s['name'],
            'source': s['source'],
            'worker_id': s['worker_id'],
            ...?week,
          };
        }).toList();
    final staffById = {for (final s in staff) s['id']: s};
    bool usesApp(BoardJson p) =>
        (staffById[p['staff_id']]?['worker_id'] ?? p['worker_id']) != null;
    final weekShifts = weekSlots(data['week']).toList();
    final fixedIds = {for (final v in weekShifts) if (v['schedule_id'] != null) v['staff_id']};
    String phone(Object? v) => '$v'.replaceFirstMapped(
      RegExp(r'^(01\d)(\d{3,4})(\d{4})$'),
      (m) => '${m[1]}-${m[2]}-${m[3]}',
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: AppSegment<bool>(
          items: [
            // 근무 칸 가격은 '근무 중' 사람만 센다. 하루·단기는 마지막 근무가 끝나면 서버가 지난 근무자로(12-08 대표)
            (false, '근무 중${formerStaff ? '' : ' ${staff.length}'}'),
            (true, '지난 근무자${formerStaff ? ' ${staff.length}' : ''}'),
          ],
          value: formerStaff,
          onChanged: (v) {
            setState(() => formerStaff = v);
            refresh();
          },
        ),
      ),
      if (people.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            formerStaff ? '지난 근무자가 없어요' : '등록된 사람이 없어요. 아래 [직원 추가]로 넣어 주세요',
            textAlign: TextAlign.center,
            style: KitText.meta,
          ),
        ),
      // 이번 주에 매주 반복 근무가 실제로 들어 있는 사람만
      if (!formerStaff && fixedIds.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Wrap(spacing: 6, children: [
            AppFilterPill('전체 ${people.length}', selected: !fixedOnly, onTap: () => setState(() => fixedOnly = false)),
            AppFilterPill('이번 주 고정 근무 ${people.where((p) => fixedIds.contains(p['staff_id'])).length}', selected: fixedOnly, onTap: () => setState(() => fixedOnly = true)),
          ]),
        ),
      for (final (i, p) in people.where((p) => formerStaff || !fixedOnly || fixedIds.isEmpty || fixedIds.contains(p['staff_id'])).indexed)
        Builder(
          builder: (_) {
            final s = staffById[p['staff_id']];
            final slots =
                weekShifts
                    .where((v) => v['staff_id'] == p['staff_id'])
                    .toList();
            final assignedSites = sites.where(
              (site) => slots.any((v) => v['site_id'] == site['id']),
            );
            final name = p['name'] as String;
            final app = usesApp(p);
            // 이번 주에 매주 반복 근무가 있는 사람. 이번 주 근무가 없으면 알 수 없어 붙이지 않는다
            final fixed = slots.any((v) => v['schedule_id'] != null);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: AppRow(
                divider: i > 0,
                onTap: () => run(() => _personSheet(p, slots)),
                leading: Opacity(
                  opacity: formerStaff ? 0.45 : 1,
                  child: AppPersonAvatar(name, id: p['staff_id'], size: 40),
                ),
                title: name,
                titleColor: formerStaff ? AppColors.textSecondary : null,
                titleTail:
                    formerStaff
                        ? null
                        : Text(fixed ? '고정 근무' : app ? '앱' : '링크로 출근', style: KitText.label), // 링크로 출근은 [출근 링크] 버튼이 이미 말한다
                subtitle: [
                  if (p['role'] != null) p['role'],
                  // 직원 시급이 비어도 제안 시급(근무에 붙은 시급)이 있으면 그걸로(12-07 퍼널 04e)
                  (s?['hourly_wage'] ?? p['wage']) != null
                      ? '시급 ${_won(s?['hourly_wage'] ?? p['wage'])}'
                      : '시급 없음',
                  if (formerStaff && s?['ended_on'] != null)
                    '마지막 날 ${_shortDay(s!['ended_on'])}',
                  if (s?['phone'] != null) phone(s!['phone']),
                  if (sites.length > 1 && assignedSites.isNotEmpty)
                    assignedSites.map((x) => x['name']).join('·'),
                  if (const {
                    'hire',
                    'confirmation',
                  }.contains(s?['source'] ?? p['source']))
                    '지원자에서 뽑음',
                ].join(' · '),
                trailing:
                    formerStaff
                        // 다시 부르기 = 이 사람으로 근무 넣기(근무 넣으면 다시 '근무 중')
                        ? AppHeadPill(
                          '다시 부르기',
                          filled: false,
                          onPressed: () => run(() async {
                            // 그만둔 사람(left)은 서버가 안 돌려서 먼저 근무 중으로(12-08 웹). 지난 근무자(done)는 근무 넣으면 서버가 돌림
                            final id = p['staff_id'] as int, left = s?['status'] == 'left';
                            if (left) await api.updateStaff(id, {'status': 'active'});
                            var saved = false;
                            try {
                              saved = await editSlot({
                                'date': ariYmd(day),
                                'staff_id': id,
                                'name': name,
                              }, currentSites);
                            } finally {
                              // 근무 없이 '근무 중'으로 남으면 가격 셀 때 한 명 더 세진다 — 저장 안 했으면 되돌림
                              if (left && !saved) await api.updateStaff(id, {'status': 'left'});
                            }
                          }),
                        )
                        : app
                        ? null
                        : AppHeadPill(
                          '출근 링크',
                          filled: false,
                          onPressed:
                              () => run(
                                () => attendanceLink(
                                  slots
                                      .where((v) => v['assignment_id'] != null)
                                      .toList(),
                                ),
                              ),
                        ),
                chevron: true,
              ),
            );
          },
        ),
      if (!formerStaff)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: AppRow(
            divider: people.isNotEmpty,
            leading: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: AppColors.bgMuted,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add_rounded,
                color: AppColors.textSecondary,
              ),
            ),
            title: sites.length > 1 ? '사람 추가' : '직원 추가',
            onTap:
                () => run(() async {
                  await showAriAddStaffSheet(context);
                }),
          ),
        ),
    ];
  }

  /// ☰ 출근 방법 — 앱·문자 링크·가게 QR 언제 쓰는지(직원 칸에서 옮김).
  Future<void> showAttendanceMethods() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => AppSheetFrame(
          title: '출근 방법',
          bodyPadding: const EdgeInsets.only(top: 4, bottom: 8),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
                AppSheetTile(
                  leading: Icon(Icons.phone_iphone_rounded, size: 20, color: AppColors.textSecondary),
                  title: '앱이 있는 직원',
                  subtitle: '앱에서 [출근하기]',
                ),
                AppSheetTile(
                  leading: Icon(Icons.sms_outlined, size: 20, color: AppColors.textSecondary),
                  title: '앱이 없는 직원',
                  subtitle: '직원 칸의 [출근 링크]를 문자로 보내요',
                ),
                AppSheetTile(
                  leading: Icon(Icons.qr_code_2_rounded, size: 20, color: AppColors.textSecondary),
                  title: '여러 명이 한곳에서',
                  subtitle: '가게에 QR을 붙여 둬요',
                ),
                AppSheetTile(
                  leading: Icon(Icons.wifi_rounded, size: 20, color: AppColors.textDisabled),
                  title: '와이파이·위치',
                  subtitle: '준비 중',
                ),
            ],
          ),
          bottom: AppGrayButton(
            label: '출퇴근 QR 보기',
            height: 48,
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const AriQrScreen()),
              );
            },
          ),
        ),
  );

  Future<void> _editStaffText(
    int id,
    String key,
    String title,
    String? value,
  ) async {
    var text = value ?? '';
    final ok = await showAppSheet(
      context,
      title: title,
      confirmLabel: '저장',
      cancelLabel: '취소',
      child: TextFormField(
        initialValue: text,
        maxLength: key == 'memo' ? 300 : null,
        decoration: InputDecoration(
          hintText: key == 'memo' ? '사장님만 보는 메모예요' : null,
        ),
        onChanged: (v) => text = v,
      ),
    );
    if (ok) {
      await api.updateStaff(id, {key: text.trim()});
      if (mounted) {
        Navigator.pop(context);
        refresh();
      }
    }
  }

  Future<void> _leaveStaff(int id) async {
    final last = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (last == null || !mounted) return;
    String? rehire;
    await showModalBottomSheet<void>(
      context: context,
      builder:
          (sheet) => AppSheetFrame(
            title: '다시 함께 일하고 싶나요?',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final choice in [
                  ('yes', '네'),
                  ('maybe', '나중에'),
                  ('no', '아니요'),
                ])
                  AppRow(
                    title: choice.$2,
                    onTap: () {
                      rehire = choice.$1;
                      Navigator.pop(sheet);
                    },
                  ),
              ],
            ),
          ),
    );
    if (rehire == null || !mounted) return;
    await api.updateStaff(id, {
      'status': 'left',
      'ended_on': ariYmd(last),
      'rehire': rehire,
    });
    if (mounted) {
      Navigator.pop(context);
      refresh();
    }
  }

  Future<void> _personSheet(BoardJson person, List<BoardJson> slots) async {
    final id = (person['staff_id'] as num).toInt();
    final detail = await api.staffDetail(id);
    if (!mounted) return;
    final name = detail['name']?.toString() ?? '직원';
    final phone = detail['phone']?.toString();
    String ko(Object? ymd) => ymd == null ? '' : _shortDay(ymd);
    Widget line(String a, String b, {bool first = false}) => Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration:
          first
              ? null
              : const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.borderSub)),
              ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              a,
              style: KitText.name.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          Text(b, style: KitText.meta),
        ],
      ),
    );
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            (ctx) => Scaffold(
              backgroundColor: AppColors.bgPage,
              appBar: AppBar(
                backgroundColor: AppColors.bgCard,
                surfaceTintColor: AppColors.bgCard,
                elevation: 0,
                scrolledUnderElevation: 0,
                titleSpacing: 0,
                title: Text(name, style: AppTextStyles.h3),
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                children: [
                  AppCard(
                    children: [
                      Row(
                        children: [
                          AppPersonAvatar(name, id: id, size: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: KitText.cardTitle.copyWith(
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  [
                                    phone?.replaceFirstMapped(
                                          RegExp(r'^(01\d)(\d{3,4})(\d{4})$'),
                                          (m) => '${m[1]}-${m[2]}-${m[3]}',
                                        ) ??
                                        '전화번호 없음',
                                    if (detail['hourly_wage'] != null)
                                      '시급 ${_won(detail['hourly_wage'])}',
                                    '이번 주 ${slots.length}건',
                                  ].join(' · '),
                                  style: KitText.meta,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (phone != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: AppGrayButton(
                                label: '전화',
                                height: 40,
                                onPressed:
                                    () => launchUrl(
                                      Uri(scheme: 'tel', path: phone),
                                    ),
                              ),
                            ),
                            Expanded(
                              child: AppGrayButton(
                                label: '문자',
                                height: 40,
                                onPressed:
                                    () => launchUrl(
                                      Uri(scheme: 'sms', path: phone),
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                  AppCard(
                    children: [
                      AppRow(
                        title: '근로계약서',
                        subtitle:
                            detail['contract'] == null
                                ? '계약서 없음'
                                : '${(detail['contract'] as Map)['status']}',
                      ),
                      AppRow(
                        divider: true,
                        title: '보건증 만료일',
                        subtitle:
                            detail['health_cert_until'] == null
                                ? '날짜 없음'
                                : ko(detail['health_cert_until']),
                        trailing: AppHeadPill(
                          detail['health_cert_until'] == null ? '날짜 넣기' : '바꾸기',
                          filled: false,
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  DateTime.tryParse(
                                    '${detail['health_cert_until']}',
                                  ) ??
                                  DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (picked == null) return;
                            await api.updateStaff(id, {
                              'health_cert_until': ariYmd(picked),
                            });
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              refresh();
                            }
                          },
                        ),
                      ),
                      const AppRow(
                        divider: true,
                        title: '문서함',
                        subtitle: '준비 중',
                      ),
                      AppRow(
                        divider: true,
                        title: '메모',
                        subtitle:
                            '${detail['memo'] == null || '${detail['memo']}'.isEmpty ? '' : '${detail['memo']}\n'}사장님만 보는 메모예요',
                        chevron: true,
                        onTap:
                            () => _editStaffText(
                              id,
                              'memo',
                              '메모',
                              detail['memo']?.toString(),
                            ),
                      ),
                    ],
                  ),
                  if (boardRows(detail['schedules']).isNotEmpty)
                    AppCard(
                      title: '근무표 ${boardRows(detail['schedules']).length}건',
                      children: [
                        for (final (i, sc)
                            in boardRows(detail['schedules']).indexed)
                          line(
                            '${sc['weekdays']}',
                            '${sc['start_time']}–${sc['end_time']}',
                            first: i == 0,
                          ),
                      ],
                    ),
                  AppCard(
                    title: '최근 근무 ${boardRows(detail['recent']).length}번',
                    children: [
                      if (boardRows(detail['recent']).isEmpty)
                        const Text('아직 근무 기록이 없어요', style: KitText.meta),
                      for (final (i, r) in boardRows(detail['recent']).indexed)
                        line(
                          ko(r['work_date']),
                          '${r['start_time']}–${r['end_time']}',
                          first: i == 0,
                        ),
                    ],
                  ),
                  if (boardRows(detail['corrections']).isNotEmpty)
                    AppCard(
                      title:
                          '고친 기록 ${boardRows(detail['corrections']).length}건',
                      children: [
                        for (final (i, c)
                            in boardRows(detail['corrections']).indexed)
                          line(
                            '${c['reason'] ?? '이유 없음'}',
                            '${c['status']}',
                            first: i == 0,
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  if (detail['status'] == 'left')
                    Text(
                      '그만둔 날 ${detail['ended_on'] == null ? '없음' : ko(detail['ended_on'])} · 다시 함께 ${switch (detail['rehire']) {
                        'yes' => '네',
                        'maybe' => '나중에',
                        'no' => '아니요',
                        _ => '미정',
                      }}',
                      textAlign: TextAlign.center,
                      style: KitText.meta,
                    )
                  else
                    Center(
                      child: InkWell(
                        onTap: () => _leaveStaff(id),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('그만둠 처리', style: KitText.meta),
                        ),
                      ),
                    ),
                ],
              ),
            ),
      ),
    );
  }

  List<Widget> payReasons(
    List<BoardJson> shifts,
    BoardJson week,
    List<BoardJson> sites,
  ) {
    final reasons = <String, int>{};
    final missingWages = <Object, List<BoardJson>>{};
    for (final shift in shifts.where((s) => confirmedBase(s) == null)) {
      final status = shift['pay_status'];
      if (status == 'no_wage' ||
          (status == 'pending' &&
              shift.containsKey('hourly_wage') &&
              shift['hourly_wage'] == null)) {
        final id =
            shift['staff_id'] ??
            shift['assignment_id'] ??
            shift['worker_name'] ??
            '직원';
        missingWages.putIfAbsent(id, () => []).add(shift);
        continue;
      }
      final reason =
          status == 'not_hourly' ||
                  (shift['pay_type'] != null && shift['pay_type'] != '시급')
              ? '시급제가 아니라 시간만'
              : shift['state'] == 'upcoming'
              ? '출근 전'
              : shift['work_ymd'] == ariYmd(day) &&
                  shift['in_at'] != null &&
                  shift['out_at'] == null
              ? '오늘 근무 중'
              : '출퇴근 기록 확인 필요';
      if (reason == '출퇴근 기록 확인 필요') continue; // 아래 _excludedRows가 이름과 날짜로 보여 준다
      reasons.update(reason, (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final rows in missingWages.values)
        Builder(
          builder: (_) {
            final editable = [
              for (final r in rows)
                if (r['assignment_id'] != null &&
                    (r['work_ymd'] as String? ?? '').compareTo(ariYmd(day)) >=
                        0)
                  {
                    ...r,
                    'date': r['work_ymd'],
                    'name': r['worker_name'],
                    'start': r['start_time'],
                    'end': r['end_time'],
                  },
            ];
            final pastOnly = rows.every(
              (r) =>
                  r['work_ymd'] != null &&
                  r['work_ymd'].compareTo(ariYmd(day)) < 0,
            );
            return AppRow(
              title:
                  "${rows.first['worker_name'] ?? '직원'}님 시급이 없어요 · ${rows.length}건",
              subtitle: pastOnly ? '지난 날짜의 근무는 시급을 고칠 수 없어요' : null,
              trailing:
                  editable.isEmpty
                      ? null
                      : AppHeadPill(
                        '시급 넣기',
                        onPressed:
                            () => run(() async {
                              final slot = await chooseSlot(editable);
                              if (slot == null || !mounted) return;
                              final existing =
                                  weekSlots(week)
                                      .where(
                                        (s) =>
                                            s['assignment_id'] ==
                                            slot['assignment_id'],
                                      )
                                      .firstOrNull;
                              final slotId =
                                  existing?['slot_id'] ??
                                  (await api.request(
                                    'GET',
                                    "/assignments/${slot['assignment_id']}",
                                  ))['slot']?['id'];
                              if (slotId == null) {
                                throw AriException('근무 정보를 다시 확인해 주세요.');
                              }
                              if (mounted) {
                                await editSlot(
                                  {...slot, 'slot_id': slotId},
                                  sites,
                                  wageOnly: true,
                                );
                              }
                            }),
                      ),
            );
          },
        ),
      for (final e in reasons.entries)
        AppRow(
          title: e.key,
          trailing: Text('${e.value}건', style: KitText.meta),
        ),
    ];
  }

  /// 지난 근무 중 기록 때문에 금액에서 빠진 사람 — 숫자만 있어 누구를 고쳐야 하는지 몰랐다. 누르면 그 기록으로
  List<Widget> _excludedRows(List<BoardJson> shifts) {
    final rows = shifts.where((s) =>
        confirmedBase(s) == null &&
        s['assignment_id'] != null &&
        s['state'] != 'upcoming' &&
        !const {'no_wage', 'not_hourly'}.contains(s['pay_status']) &&
        !(s['work_ymd'] == ariYmd(day) && s['in_at'] != null && s['out_at'] == null)).toList()
      ..sort((a, b) => '${a['work_ymd']}'.compareTo('${b['work_ymd']}'));
    return [
      for (final s in rows)
        AppRow(
          divider: true,
          title: '${s['worker_name'] ?? '직원'} · ${_shortDay(s['work_ymd'])}',
          subtitle: s['in_at'] == null
              ? '출근 기록 없음'
              : s['out_at'] == null
              ? '퇴근 기록 없음'
              : '기록 확인 전',
          chevron: true,
          onTap: () => run(() => detail(s['assignment_id'], missing: s['in_at'] != null && s['out_at'] == null)),
        ),
    ];
  }

  /// 급여 참고가 구독 범위일 때 — 서버 문구 + [구독 보기](12-08 근무 칸 가격)
  Widget _payLocked(WorkTabPaid e) => AppCard(
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    children: [
      Text('급여 참고는 구독에 들어 있어요', style: KitText.name),
      const SizedBox(height: 6),
      Text(e.message, style: KitText.meta),
      const SizedBox(height: 14),
      AppPrimaryButton(label: '구독 보기', onPressed: () => showWorkTabPaidSheet(context, e)),
    ],
  );

  (String, String) payRange() => payPeriod == '이번 달'
      ? (ariYmd(DateTime.utc(day.year, day.month)), ariYmd(DateTime.utc(day.year, day.month + 1, 0)))
      : (dateAt(0), dateAt(6));

  /// 주휴수당(1279) — 서버가 계산한 후보를 보여 주고, 사장님이 [넣기]를 눌러야 명세서에 들어간다. 저절로 더하지 않는다
  Future<void> juhuSheet(BoardJson person) async {
    final j = person['juhu'] as Map;
    final state = j['state'];
    final (from, to) = payRange();
    final yes = await showAppSheet(
      context,
      title: '${person['name'] ?? '직원'} 주휴수당',
      message: [
        if (j['amount'] != null) _won(j['amount'] as num),
        if ('${j['how'] ?? ''}'.isNotEmpty) '${j['how']}',
        if ('${j['reason'] ?? ''}'.isNotEmpty) '${j['reason']}',
        '주휴수당은 제안만 해 드려요. 맞는지 보고 넣어 주세요. 가게 상황에 따라 다를 수 있어요(고용노동부 1350).',
      ].join('\n'),
      confirmLabel: switch (state) { 'candidate' => '명세서에 넣기', 'added' => '명세서에서 빼기', _ => '확인' },
      cancelLabel: state == 'check' ? null : '닫기',
      destructive: state == 'added',
    );
    if (!yes || state == 'check' || !mounted) return;
    try {
      await api.request('POST', '/pay-statements/juhu', {
        'staff_id': person['staff_id'],
        'from': from,
        'to': to,
        if (state == 'added') 'remove': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state == 'added' ? '주휴수당을 뺐어요' : '주휴수당을 명세서에 넣었어요')));
      refresh();
    } on AriException catch (e) {
      if (!mounted) return;
      final msg = switch (e.code) {
        'NO_STATEMENT' => '이 기간 임금명세서가 아직 없어요. 웹 근무 관리에서 명세서를 만든 뒤 넣을 수 있어요.',
        'NOT_CANDIDATE' => '기록이 바뀌어서 지금은 넣을 수 없어요. 다시 확인해 주세요.',
        _ => e.message,
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      if (e.code == 'NOT_CANDIDATE') refresh();
    }
  }

  bool _siteConfirmed(BoardJson data) =>
      data['pay']?['site_id'] == selectedSite && data['attendance']?['site_id'] == selectedSite;

  Widget _siteUnknown() => AppCard(
    children: [
      Text(keepWords('$siteName 급여만 따로 확인하지 못했어요'), style: KitText.cardTitle),
      const SizedBox(height: 4),
      Text(keepWords('다른 현장 금액이 섞일 수 있어 보여 드리지 않아요.'), style: KitText.meta),
      const SizedBox(height: 14),
      AppGrayButton(label: '모든 현장 급여 보기', height: 48, onPressed: () {
        selectedSite = null;
        refresh();
      }),
      Center(child: AppTextLink('다시 불러오기', gray: true, onPressed: refresh)),
    ],
  );

  List<Widget> paySections(
    BoardJson data,
    List<BoardJson> sites,
    List<BoardJson> shifts,
  ) {
    final one = selectedSite != null;
    final bySite = sites.length > 1 && payBySite && !one;
    final location = {
      for (final s in weekSlots(data['week']))
        if (s['assignment_id'] != null) s['assignment_id']: s['site_id'],
    };
    final groups = <Object?, List<BoardJson>>{};
    for (final s in shifts) {
      final id =
          bySite
              ? (s['site_id'] ?? location[s['assignment_id']])
              : s['staff_id'];
      groups.putIfAbsent(id, () => []).add(s);
    }
    final aggregate = boardRows(data['pay'][bySite ? 'sites' : 'people']);
    // 월간 현장 합계는 선택된 한 주의 근무표만으로 묶을 수 없다.
    final siteTotals =
        bySite &&
        aggregate.isNotEmpty &&
        aggregate.every(
          (s) => s['people_days'] is num && s['not_counted'] is num,
        );
    final amounts = shifts.map(confirmedBase).whereType<int>().toList();
    final missing = shifts.length - amounts.length;
    final totalMinutes = shifts.fold<int>(
      0,
      (n, s) => n + (s['work_min'] as int? ?? 0),
    );
    final total = amounts.fold<int>(0, (a, b) => a + b);
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppSegment<String>(
          items: const [('이번 달', '이번 달'), ('지난주', '지난주'), ('이번 주', '이번 주')],
          value: payPeriod,
          onChanged: (v) {
            payPeriod = v;
            refresh();
          },
        ),
      ),
      AppCard(
        title: '$payPeriod 인건비',
        trailing: AppHeadPill(
          '기록 받기',
          filled: false,
          onPressed: () => showRecordExport(context, api, site: selectedSite, siteName: siteName),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: AppStatusChip('일한 시간 ${ariMinutes(totalMinutes)}'),
          ),
          const SizedBox(height: 8),
          Text(
            '${one ? '$siteName만 · ' : sites.length > 1 ? '전체 현장 ${sites.length}곳 · ' : ''}기본급 참고 · ${amounts.length}건 더함',
            style: KitText.meta,
          ),
          Text(
            amounts.isNotEmpty ? _won(total) : '아직 계산할 기록이 없어요',
            style: amounts.isNotEmpty ? KitText.big : KitText.cardTitle,
          ),
          const Text('수당·공제 전이에요. 실제 지급액과 다를 수 있어요.', style: KitText.meta),
          // 주휴는 한 사람이 모든 현장에서 일한 시간으로 정해져 현장 하나로는 말할 수 없다
          if (one) Text(keepWords('주휴수당은 모든 현장을 합쳐 보기 때문에 여기에는 나오지 않아요.'), style: KitText.meta),
          if (sites.length > 1 && !one) ...[
            const SizedBox(height: 12),
            toggle(bySite, (v) {
              payBySite = v;
              refresh();
            }),
          ],
          const SizedBox(height: 8),
          if (siteTotals)
            for (final site in aggregate)
              _payRow(
                site['name'],
                ((site['hours'] as num) * 60).round(),
                site['people_days'] > site['not_counted']
                    ? site['total']
                    : null,
                id: site['id'],
                divider: true,
              )
          else if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('아직 근무 기록이 없어요', style: KitText.meta),
            )
          else
            for (final entry in groups.entries)
              Builder(
                builder: (_) {
                  final rows = entry.value,
                      server =
                          aggregate
                              .where(
                                (r) =>
                                    r[bySite ? 'site_id' : 'staff_id'] ==
                                    entry.key,
                              )
                              .firstOrNull;
                  final amounts = rows.map(confirmedBase).whereType<int>();
                  final time = rows.fold<int>(
                    0,
                    (n, s) => n + ((s['work_min'] as num?)?.toInt() ?? 0),
                  );
                  return _payRow(
                    server?['name'] ??
                        (bySite
                            ? (sites
                                    .where((s) => s['id'] == entry.key)
                                    .firstOrNull?['name'] ??
                                '현장 미정')
                            : rows.first['worker_name'] ?? '직원'),
                    time,
                    amounts.isEmpty
                        ? null
                        : amounts.fold<int>(0, (a, b) => a + b),
                    id: entry.key,
                    divider: true,
                    juhu: !one && !bySite && server?['juhu'] is Map ? server!['juhu'] as Map : null,
                    onTap: !one && !bySite && server?['juhu'] is Map ? () => juhuSheet(server!) : null,
                    reason: rows
                        .where((r) => confirmedBase(r) == null)
                        .map(
                          // 내일 근무처럼 아직 안 한 근무를 '기록 확인 필요'로 보여 줬다(12-07 퍼널 09a)
                          (r) => switch (r['pay_status']) {
                            'no_wage' => '시급 없음',
                            'not_hourly' => '시급제 아님',
                            _ when r['state'] == 'upcoming' => '출근 전',
                            _ when r['in_at'] != null && r['out_at'] == null =>
                              '근무 중',
                            _ => '출퇴근 기록 확인 필요',
                          },
                        )
                        .toSet()
                        .join(' · '),
                  );
                },
              ),
        ],
      ),
      if (missing > 0)
        AppCard(
          title: '계산에서 빠진 $missing건',
          children: [
            ...payReasons(shifts, data['week'], sites),
            ..._excludedRows(shifts),
          ],
        ),
    ];
  }
}

/// 급여 사람(현장) 줄: 색 동그라미 · 이름 / 시간 · 오른쪽 금액(없으면 회색 '계산 전').
Widget _payRow(
  String name,
  int minutes,
  num? amount, {
  Object? id,
  bool divider = false,
  String reason = '',
  Map? juhu,
  VoidCallback? onTap,
}) => AppRow(
  divider: divider,
  onTap: onTap,
  leading: AppPersonAvatar(name, id: id, size: 32),
  title: name,
  subtitle: [
    ariMinutes(minutes),
    if (reason.isNotEmpty) reason,
    if (juhu != null)
      switch (juhu['state']) {
        'candidate' => '주휴수당 ${_won((juhu['amount'] as num?) ?? 0)} 더할 수 있어요',
        'added' => '주휴수당 넣음',
        _ => '주휴수당 확인 필요',
      },
  ].join(' · '),
  trailing: Text(
    amount == null ? '계산 전' : _won(amount),
    style: amount == null ? KitText.meta : KitText.value,
  ),
);

/// 고쳐 달래요 카드의 바뀌는 점: '출근 09:00 → 09:10 · 퇴근 22:29 → 22:35 · 쉰 시간 30분 → 없음'
String correctionChanges(Map c) {
  final b = (c['before'] as Map?) ?? const {},
      a = (c['after'] as Map?) ?? const {};
  String brk(Object? m) =>
      m == null
          ? '—'
          : (m as num) == 0
          ? '없음'
          : ariMinutes(m.toInt());
  return [
    for (final (label, key) in [('출근', 'in_at'), ('퇴근', 'out_at')])
      if (a[key] != null && ariHm(a[key]) != ariHm(b[key]))
        '$label ${ariHm(b[key])} → ${ariHm(a[key])}',
    if (a['break_min'] != b['break_min'] && a['break_min'] != null)
      '쉰 시간 ${brk(b['break_min'])} → ${brk(a['break_min'])}',
  ].join(' · ');
}
