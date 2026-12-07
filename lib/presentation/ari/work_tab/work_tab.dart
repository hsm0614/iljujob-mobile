import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import '../../../data/services/work_confirmation_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/app_theme.dart';
import '../../../data/services/ari_board_service.dart';
import '../../../data/services/ari_service.dart';
import '../../../widget/app_ui.dart';
import '../ari_assignment_screen.dart';
import '../ari_owner_screens.dart';
import 'work_colors.dart';
part 'week.dart';
part 'actions.dart';
part 'week_records.dart';
part 'record_export.dart';
part 'month.dart';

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

final _borderButton = OutlinedButton.styleFrom(
  side: const BorderSide(color: AppColors.border),
  backgroundColor: AppColors.bgCard,
);

Widget _card(List<Widget> children) => Container(
  margin: const EdgeInsets.only(bottom: 10),
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: AppColors.bgCard,
    borderRadius: BorderRadius.circular(AppRadius.lg),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);
Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: AppTextStyles.h3),
);
String _status(Map r) => switch (r['status']) {
  'work' => '근무 중',
  'late' => (r['late_min'] ?? 0) > 0 ? '지각 ${r['late_min']}분' : '지각',
  'no' => '기록 없음',
  'done' => '퇴근',
  'ok' => '정상',
  'missing_out' => '퇴근 기록 없음',
  'pending_fix' => '확인 중',
  'not_in' || 'absent' => '기록 없음',
  'on_time' => '정상',
  'working' => '근무 중',
  _ => '예정',
};

Widget _statusPill(BoardJson row) {
  final status = '${row['status']}';
  final color = statusColor(status);
  final outlined = status == 'missing_out';
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: outlined ? AppColors.bgCard : color.withValues(alpha: .12),
      border: outlined ? Border.all(color: color) : null,
      borderRadius: BorderRadius.circular(AppRadius.xs),
    ),
    child: Text(
      _status(row),
      style: AppTextStyles.captionBold.copyWith(color: color, fontSize: 10),
    ),
  );
}

const _introKey = 'work_tab_intro_v1';
const _nothingToCheck = '확인할 일 없어요 · 기록은 직원과 확인하며 정리해요';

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
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _showWorkIntro(context),
    child: const Text('사용법', style: AppTextStyles.caption),
  );
}

class WorkTab extends StatefulWidget {
  final AriBoardService service;
  final DateTime? date;
  final int initialTab;
  const WorkTab({
    this.initialTab = 0,
    super.key,
    this.service = const AriBoardService(),
    this.date,
  });
  @override
  State<WorkTab> createState() => _WorkTabState();
}

class _WorkTabState extends State<WorkTab> {
  static const tabs = ['근무표', '출퇴근', '급여', '직원'];
  static const hints = [
    '날짜를 눌러 그날 근무를 봐요',
    '찍힌 시간을 보고 확인해요. 기록 없음은 결근이 아니에요',
    '확인된 시급제 기록의 기본급 참고액이에요',
    '함께 일하는 사람을 관리해요',
  ];
  int tab = 0;
  int? filter;
  bool weekBySite = true, payBySite = false, busy = false;
  int weekOffset = 0;
  int monthOffset = 0;
  int? selectedSite;
  bool formerStaff = false;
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
  void initState() {
    super.initState();
    tab = const [0, 0, 1, 3, 2][widget.initialTab.clamp(0, 4)];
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
    if (tab == 2) {
      requests['attendance'] = api.attendance(dateAt(0));
    }
    if (tab == 1) {
      requests['slotsToday'] = api.request(
        'GET',
        '/slots?from=${ariYmd(day)}&to=${ariYmd(day)}',
      );
      requests['lastWeek'] = api.weekRecords(previousMonday(day));
      requests['records'] = api.records(ariYmd(day), filter);
      requests['yesterday'] = api.records(
        ariYmd(day.subtract(const Duration(days: 1))),
        filter,
      );
    }
    if (tab == 0 || tab == 3) {
      requests['staff'] = api.staff(
        tab == 3 && formerStaff ? 'left' : 'active',
      );
    }
    if (tab == 2) {
      final month = payPeriod == '이번 달';
      final from =
          month ? ariYmd(DateTime.utc(day.year, day.month)) : dateAt(0);
      final to =
          month ? ariYmd(DateTime.utc(day.year, day.month + 1, 0)) : dateAt(6);
      requests['pay'] = api.pay(from, to, payBySite);
      requests['attendance'] =
          month
              ? api.request('GET', '/attendance?range=month&date=$from')
              : api.attendance(from);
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
      if (mounted) notice('$e');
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
  Widget toggle(bool site, ValueChanged<bool> changed) => Wrap(
    spacing: 8,
    children: [
      for (final choice in [true, false])
        ChoiceChip(
          label: Text(choice ? '현장별' : '사람별'),
          selected: site == choice,
          onSelected: (_) => changed(choice),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Material(
        color: AppColors.bgCard,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              TextButton(
                onPressed:
                    currentSites.length > 1
                        ? () => _chooseSite(currentSites)
                        : null,
                child: Text(
                  currentSites
                          .where((s) => s['id'] == selectedSite)
                          .firstOrNull?['name'] ??
                      (currentSites.isEmpty
                              ? '우리 업장'
                              : currentSites.first['name']) +
                          ' ▾',
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '확인할 출퇴근 기록',
                icon: const Icon(Icons.notifications_none),
                onPressed: () {
                  tab = 1;
                  refresh();
                },
              ),
            ],
          ),
        ),
      ),
      Material(
        color: AppColors.bgCard,
        child: Row(
          children: [
            for (var i = 0; i < tabs.length; i++)
              Expanded(
                child: InkWell(
                  onTap: () {
                    if (tab != i && i == 0) weekOffset = 0;
                    tab = i;
                    refresh();
                  },
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color:
                              i == tab ? AppColors.primary : AppColors.border,
                          width: i == tab ? 2 : 1,
                        ),
                      ),
                    ),
                    child: Text(
                      tabs[i],
                      style: AppTextStyles.body2.copyWith(
                        color:
                            i == tab
                                ? AppColors.primaryDark
                                : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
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
                child: TextButton(
                  onPressed: refresh,
                  child: const Text('근무 정보를 다시 불러오기'),
                ),
              );
            }
            final data = snap.requireData, week = data['week'] as BoardJson;
            final sites = boardRows(data['sites']['sites'] ?? week['sites']);
            currentSites = sites;
            final shifts = boardRows(data['attendance']?['shifts']);
            final hint = Text(hints[tab], style: AppTextStyles.caption);
            if (tab == 0 && boardRows(data['staff']?['staff']).isEmpty) {
              final hasStaff = boardRows(data['staff']?['staff']).isNotEmpty;
              return ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  hint,
                  const Text(_nothingToCheck, style: AppTextStyles.body2),
                  _card([
                    _heading('근무 관리를 시작해 볼까요?'),
                    Text('${hasStaff ? '✓' : '①'} 직원 1명 넣기'),
                    if (!hasStaff)
                      AppPrimaryButton(
                        label: '직원 추가',
                        onPressed:
                            () => run(() async {
                              await showAriAddStaffSheet(context);
                            }),
                      ),
                    const SizedBox(height: 12),
                    const Text('② 근무 1개 넣기'),
                    OutlinedButton(
                      onPressed:
                          !hasStaff
                              ? null
                              : () => run(
                                () => editSlot({
                                  'date': ariYmd(day),
                                  'staff_id':
                                      boardRows(
                                        data['staff']?['staff'],
                                      ).first['id'],
                                  'name':
                                      boardRows(
                                        data['staff']?['staff'],
                                      ).first['name'],
                                }, sites),
                              ),
                      child: const Text('근무 추가'),
                    ),
                    const Text('③ 직원에게 맞는 출근 방법 보기'),
                    OutlinedButton(
                      onPressed: () {
                        tab = 3;
                        refresh();
                      },
                      child: const Text('출근 방법 보기'),
                    ),
                  ]),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(context, '/post_job'),
                    child: const Text('공고로 사람 구하기'),
                  ),
                ],
              );
            }
            final sections = switch (tab) {
              0 => monthSections(data, sites),
              1 => recordSections(data, sites),
              2 => paySections(data, sites, shifts),
              3 => peopleSections(data, sites),
              _ => <Widget>[],
            };
            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      refresh();
                      await pending;
                    },
                    child: ListView(
                      key: ValueKey(tab),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(12),
                      children: [hint, ...sections],
                    ),
                  ),
                ),
                if (tab == 0 && monthUnpublished(data) > 0)
                  SafeArea(
                    top: false,
                    child: _card([
                      Text('바꾼 근무 ${monthUnpublished(data)}건 · 아직 직원에게 안 갔어요'),
                      AppPrimaryButton(
                        label: '근무표 보내기',
                        onPressed:
                            busy
                                ? null
                                : () => run(() async {
                                  final result = await publishMonth(data);
                                  if (mounted) {
                                    await showLinks(
                                      result['link_shares'],
                                      '근무표를 반영했어요',
                                    );
                                  }
                                }),
                      ),
                    ]),
                  ),
              ],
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

  List<Widget> todaySections(
    BoardJson today,
    BoardJson week,
    List<BoardJson> sites,
    BoardJson data,
  ) {
    if (today.isEmpty) {
      return [
        _card([const Text(_nothingToCheck)]),
      ];
    }
    final top = today['top_line'], counts = today['counts'] ?? {};
    final groups = boardRows(today['sites']);
    final now = ariKst(today['now']);
    final todaysShifts = boardRows(
      data['attendance']['shifts'],
    ).where((s) => s['work_ymd'] == ariYmd(day));
    final amounts = todaysShifts.map(confirmedBase).whereType<int>();
    final allPeople = [for (final g in groups) ...boardRows(g['people'])];
    double hour(Object? value) {
      final parts = '$value'.split(':');
      if (parts.length < 2) return 0;
      return (int.tryParse(parts[0]) ?? 0) + (int.tryParse(parts[1]) ?? 0) / 60;
    }

    final axis = today['axis'] is Map ? today['axis'] as Map : const {};
    final starts = allPeople.map((p) => hour(p['start'])).toList();
    final ends =
        allPeople.map((p) {
          final start = hour(p['start']), end = hour(p['end']);
          return end <= start ? end + 24 : end;
        }).toList();
    final axisFrom =
        axis['from'] == null
            ? (starts.isEmpty ? 6.0 : starts.reduce((a, b) => a < b ? a : b))
            : hour(axis['from']);
    final axisTo =
        axis['to'] == null
            ? (ends.isEmpty ? 24.0 : ends.reduce((a, b) => a > b ? a : b))
            : hour(axis['to']);
    final action = top?['action'];
    final assignment = action?['assignment_id'];
    final absent =
        action?['kind'] == 'fill' && assignment != null
            ? allPeople
                .where((p) => p['assignment_id'] == assignment)
                .firstOrNull
            : null;
    final contact = absent != null && _contactAbsent(ariYmd(day), absent, now);
    final todo =
        boardRows(data['attendance']['todos'])
            .where(
              (r) => r['assignment_id'] == assignment && r['kind'] == 'not_in',
            )
            .firstOrNull;
    final confirmId = todo?['confirmation_id'] as int?;
    final tickStart = axisFrom.floor(), tickEnd = axisTo.ceil();
    return [
      if (top != null)
        _card([
          const Text('아리', style: AppTextStyles.captionBold),
          _heading(top['text']),
          Text(
            (top['sub'] as String? ?? '').replaceAllMapped(
              RegExp(r'(\d+)분 지남'),
              (m) => '${ariMinutes(int.parse(m[1]!))} 지남',
            ),
            style: AppTextStyles.body2,
          ),
          if (top['action'] != null)
            AppPrimaryButton(
              onPressed:
                  () => run(() async {
                    final a = top['action'];
                    if (contact) {
                      await contactAbsent(assignment, todo, week, data);
                      return;
                    }
                    if (a['kind'] == 'fix') {
                      await detail(a['assignment_id'], missing: true);
                      return;
                    }
                    final slot =
                        weekSlots(week)
                            .where((s) => s['slot_id'] == a['slot_id'])
                            .firstOrNull;
                    if (slot != null) {
                      await fill(slot, week, sites);
                    } else {
                      notice('근무표를 새로 확인해 주세요.');
                    }
                  }),
              label:
                  contact
                      ? '연락해 보기'
                      : top['action']['kind'] == 'fix'
                      ? '시간 넣기'
                      : top['action']['assignment_id'] == null
                      ? '채우기'
                      : '대타 찾기',
            ),
          if (contact && confirmId != null)
            TextButton(
              onPressed:
                  () => run(() async {
                    if (await showAppSheet(
                      context,
                      title: '결근으로 남길까요?',
                      message: '노쇼로 처리하면 직원의 신뢰도 점수가 내려가요.',
                      cancelLabel: '취소',
                      confirmLabel: '결근으로 남기기',
                      destructive: true,
                    )) {
                      await WorkConfirmationService.updateStatus(
                        confirmId,
                        'no_show',
                        actorType: 'client',
                      );
                    }
                  }),
              child: const Text('결근으로 남기기'),
            ),
        ])
      else
        _card([const Text(_nothingToCheck)]),
      _card([
        Row(
          children: [
            for (final e in boardStatusLabels.entries)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${counts[e.key] ?? 0}',
                      style: AppTextStyles.h2.copyWith(
                        color: statusColor(e.key),
                      ),
                    ),
                    Text(e.value, style: AppTextStyles.caption),
                  ],
                ),
              ),
          ],
        ),
      ]),
      if (allPeople.isNotEmpty)
        _card([
          if (now != null)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '지금 ${ariHm(today['now'])}',
                style: AppTextStyles.caption,
              ),
            ),
          Row(
            children: [
              const SizedBox(width: 64),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (
                      var h = tickStart;
                      h <= tickEnd;
                      h += tickEnd - tickStart > 12 ? 3 : 1
                    )
                      Text(
                        '$h',
                        style: AppTextStyles.caption.copyWith(fontSize: 10),
                      ),
                  ],
                ),
              ),
            ],
          ),
          for (final site in groups.where(
            (s) => boardRows(s['people']).isNotEmpty,
          )) ...[
            if (sites.length > 1)
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    color: workColors[(site['color_idx'] ?? 0) % 4],
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(site['name'], style: AppTextStyles.h3)),
                  Text(
                    '${boardRows(site['people']).where((p) => p['in_at'] != null).length}/${boardRows(site['people']).length}명',
                    style: AppTextStyles.body2,
                  ),
                ],
              ),
            if (sites.length == 1 && amounts.isNotEmpty)
              Text(
                '기본급 참고 ${_won(amounts.fold<int>(0, (a, b) => a + b))}',
                style: AppTextStyles.body2,
              ),
            for (final p in boardRows(site['people']))
              _Timeline(person: p, now: now, from: axisFrom, to: axisTo),
          ],
        ]),
      for (final slot in boardRows(
        week['open'],
      ).where((s) => s['date'] == ariYmd(day.add(const Duration(days: 1)))))
        _card([
          _heading('내일 · 빈자리'),
          Text('${slot['start']}–${slot['end']}'),
          TextButton(
            onPressed: () => run(() => fill(slot, week, sites)),
            child: const Text('채우기'),
          ),
        ]),
    ];
  }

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

  List<Widget> recordSections(BoardJson data, List<BoardJson> sites) => [
    _card([
      _heading('오늘 출퇴근'),
      Wrap(
        spacing: 6,
        children: [
          for (final entry in const [
            ('plan', '출근 전'),
            ('work', '일하는 중'),
            ('done', '퇴근'),
            ('missing', '기록 없음'),
          ])
            ChoiceChip(
              label: Text(
                '${entry.$2} ${boardRows(data['records']?['rows']).where((r) => _clockGroup(r) == entry.$1).length}',
              ),
              selected: clockFilter == entry.$1,
              onSelected:
                  (_) => setState(
                    () =>
                        clockFilter = clockFilter == entry.$1 ? null : entry.$1,
                  ),
            ),
        ],
      ),
    ]),
    if (boardReviewCount(data['lastWeek']) > 0)
      Material(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ListTile(
          dense: true,
          leading: const Icon(
            Icons.circle,
            size: 8,
            color: AppColors.badgeUrgent,
          ),
          minLeadingWidth: 8,
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final lastMonday = previousMonday(day);
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder:
                    (_) => WeekRecordsScreen(service: api, monday: lastMonday),
              ),
            );
            refresh();
          },
          title: Text(
            "확인할 것 ${boardReviewCount(data['lastWeek'])}건",
            style: AppTextStyles.body1,
          ),
        ),
      ),
    if (sites.length > 1)
      Wrap(
        spacing: 6,
        children: [
          for (final s in [
            <String, dynamic>{'id': null, 'name': '전체'},
            ...sites,
          ])
            ChoiceChip(
              label: Text(s['name']),
              selected: filter == s['id'],
              onSelected: (_) {
                filter = s['id'];
                refresh();
              },
            ),
        ],
      ),
    for (final key in ['records', 'yesterday'])
      _card([
        _heading(key == 'records' ? '오늘 ${ariDay(ariYmd(day))}' : '어제'),
        if (boardRows(data[key]['rows']).isEmpty) const Text('출퇴근 기록이 없어요.'),
        for (final r in boardRows(data[key]['rows']))
          if (clockFilter == null ||
              key != 'records' ||
              _clockGroup(r) == clockFilter)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(r['name']),
              subtitle: Text(
                [
                  if (sites.length > 1)
                    sites
                            .where((s) => s['id'] == r['site_id'])
                            .firstOrNull?['name'] ??
                        '',
                  r['in_at'] == null
                      ? '${r['start']} 시작'
                      : '${ariHm(r['in_at'])} 출근',
                  if (r['out_at'] != null) '${ariHm(r['out_at'])} 퇴근',
                  if (_punchMethod(data, r['assignment_id']).isNotEmpty)
                    _punchMethod(data, r['assignment_id']),
                ].join(' · '),
              ),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _statusPill(r),
                  if (['no', 'absent', 'not_in'].contains(r['status']))
                    Builder(
                      builder: (_) {
                        final date =
                            key == 'records'
                                ? day
                                : day.subtract(const Duration(days: 1));
                        final contact = _contactAbsent(
                          ariYmd(date),
                          r,
                          ariKst(data['today']['now']),
                        );
                        return SizedBox(
                          height: 28,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed:
                                () => run(() async {
                                  if (contact) {
                                    await contactAbsent(
                                      r['assignment_id'],
                                      null,
                                      data['week'],
                                      data,
                                    );
                                    return;
                                  }
                                  final slot =
                                      r['slot_id'] != null
                                          ? {...r, 'date': ariYmd(date)}
                                          : weekSlots(data['week'])
                                              .where(
                                                (s) =>
                                                    s['assignment_id'] ==
                                                    r['assignment_id'],
                                              )
                                              .firstOrNull;
                                  if (slot != null) {
                                    await fill(slot, data['week'], sites);
                                  } else {
                                    notice('근무표를 새로 확인해 주세요.');
                                  }
                                }),
                            child: Text(contact ? '연락해 보기' : '대타 찾기'),
                          ),
                        );
                      },
                    ),
                  if (r['in_at'] != null && r['out_at'] == null)
                    SizedBox(
                      height: 28,
                      child: OutlinedButton(
                        onPressed:
                            () => run(
                              () => detail(r['assignment_id'], missing: true),
                            ),
                        child: const Text('퇴근 찍기'),
                      ),
                    ),
                ],
              ),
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
            ),
        for (final c in boardRows(data[key]['corrections']))
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("${c['name']}님이 고쳐 달래요", style: AppTextStyles.body1),
              Text(
                c['reason']?.toString() ?? '고친 이유를 확인해 주세요.',
                style: AppTextStyles.caption,
              ),
              Row(
                children: [
                  TextButton(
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
                    child: const Text('맞아요'),
                  ),
                  TextButton(
                    onPressed: () => run(() => detail(c['assignment_id'])),
                    child: const Text('다르게 고치기'),
                  ),
                ],
              ),
            ],
          ),
      ]),
  ];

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
                  ListTile(
                    leading: Icon(item.$2),
                    title: Text(item.$1),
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
    return [
      _card([
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text('일하는 중${formerStaff ? '' : ' ${staff.length}'}'),
              selected: !formerStaff,
              onSelected: (_) {
                setState(() => formerStaff = false);
                refresh();
              },
            ),
            ChoiceChip(
              label: Text('그만둔${formerStaff ? ' ${staff.length}' : ''}'),
              selected: formerStaff,
              onSelected: (_) {
                setState(() => formerStaff = true);
                refresh();
              },
            ),
          ],
        ),
      ]),
      ...[
        if (!formerStaff)
          _card([
            _heading('출근 방법'),
            const Text('앱이 있는 직원 → 앱에서 [출근하기]'),
            const Text('앱이 없는 직원 → 아래 직원의 [출근 링크]를 문자로 보내세요'),
            Row(
              children: [
                const Expanded(child: Text('여러 명이 한곳에서 → 가게에 QR 붙여 두기')),
                OutlinedButton(
                  style: _borderButton,
                  onPressed:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AriQrScreen(),
                        ),
                      ),
                  child: const Text('출퇴근 QR'),
                ),
              ],
            ),
          ]),
        _card([
          _heading("${sites.length > 1 ? '내 사람' : '우리 직원'} ${people.length}명"),
          if (people.isEmpty) const Text('등록된 사람이 없어요.'),
          for (final p in people)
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
                final color =
                    (assignedSites.firstOrNull?['color_idx'] ?? 0) as int;
                final name = p['name'] as String;
                return ListTile(
                  onTap: () => run(() => _personSheet(p, slots)),
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 15,
                    backgroundColor: workFills[color % 4],
                    child: Text(
                      name.characters.take(1).toString(),
                      style: AppTextStyles.captionBold.copyWith(
                        color: workColors[color % 4],
                      ),
                    ),
                  ),
                  title: Text(name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (p['role'] != null) p['role'],
                          if (s?['hourly_wage'] != null)
                            '시급 ${_won(s!['hourly_wage'])}',
                          if (formerStaff && s?['ended_on'] != null)
                            '마지막 날 ${s!['ended_on']}',
                          if (s?['phone'] != null)
                            s!['phone'].toString().replaceFirstMapped(
                              RegExp(r'^(01\d)(\d{3,4})(\d{4})$'),
                              (m) => '${m[1]}-${m[2]}-${m[3]}',
                            ),
                          if (sites.length > 1)
                            '이번 주 ${slots.map((v) => v['date']).toSet().length}일',
                        ].join(' · '),
                      ),
                      if (sites.length > 1)
                        Wrap(
                          spacing: 3,
                          children: [
                            for (final site in assignedSites)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                color: workFills[(site['color_idx'] ?? 0) % 4],
                                child: Text(
                                  site['name'],
                                  style: AppTextStyles.caption.copyWith(
                                    color:
                                        workColors[(site['color_idx'] ?? 0) %
                                            4],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      if (const {
                        'hire',
                        'confirmation',
                      }.contains(s?['source'] ?? p['source']))
                        const Text('지원자에서 뽑음', style: AppTextStyles.caption),
                    ],
                  ),
                  trailing:
                      formerStaff
                          ? null
                          : usesApp(p)
                          ? const Text('앱으로 출근해요', style: AppTextStyles.caption)
                          : OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppColors.border),
                              textStyle: AppTextStyles.captionBold,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: const Size(48, 44),
                            ),
                            child: const Text('출근 링크'),
                            onPressed:
                                () => run(
                                  () => attendanceLink(
                                    slots
                                        .where(
                                          (v) => v['assignment_id'] != null,
                                        )
                                        .toList(),
                                  ),
                                ),
                          ),
                );
              },
            ),
        ]),
        if (!formerStaff)
          AppPrimaryButton(
            label: sites.length > 1 ? '사람 추가' : '직원 추가',
            onPressed:
                () => run(() async {
                  await showAriAddStaffSheet(context);
                }),
          ),
        if (!formerStaff) const SizedBox(height: 8),
        if (!formerStaff)
          OutlinedButton(
            style: _borderButton,
            onPressed: () => run(addSite),
            child: const Text('다른 현장 추가'),
          ),
      ],
    ];
  }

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
                  ListTile(
                    title: Text(choice.$2),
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: detail['name']?.toString() ?? '직원',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text('근무 정보'),
                  subtitle: Text(
                    '이번 주 ${slots.length}건 · ${detail['phone'] ?? '전화번호 없음'}'
                    '${detail['hourly_wage'] == null ? '' : ' · 시급 ${_won(detail['hourly_wage'])}'}',
                  ),
                ),
                ListTile(
                  title: const Text('근로계약서'),
                  subtitle: Text(
                    detail['contract'] == null
                        ? '계약서 없음'
                        : '${(detail['contract'] as Map)['status']}',
                  ),
                ),
                ListTile(
                  title: const Text('보건증 만료일'),
                  subtitle: Text('${detail['health_cert_until'] ?? '날짜 없음'}'),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate:
                          DateTime.tryParse('${detail['health_cert_until']}') ??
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
                const ListTile(title: Text('문서함'), subtitle: Text('준비 중')),
                ListTile(
                  title: const Text('메모'),
                  subtitle: Text(
                    '${detail['memo'] == null || '${detail['memo']}'.isEmpty ? '' : '${detail['memo']}\n'}사장님만 보는 메모예요',
                  ),
                  onTap:
                      () => _editStaffText(
                        id,
                        'memo',
                        '메모',
                        detail['memo']?.toString(),
                      ),
                ),
                ListTile(
                  title: const Text('근무표'),
                  subtitle: Text('${boardRows(detail['schedules']).length}건'),
                ),
                for (final schedule in boardRows(detail['schedules']))
                  Text(
                    '${schedule['weekdays']} · ${schedule['start_time']}–${schedule['end_time']}',
                  ),
                ListTile(
                  title: const Text('최근 기록'),
                  subtitle: Text('${boardRows(detail['recent']).length}건'),
                ),
                for (final record in boardRows(detail['recent']))
                  Text(
                    '${record['work_date']} · ${record['start_time']}–${record['end_time']}',
                  ),
                ListTile(
                  title: const Text('고친 기록'),
                  subtitle: Text('${boardRows(detail['corrections']).length}건'),
                ),
                for (final correction in boardRows(detail['corrections']))
                  Text(
                    '${correction['status']} · ${correction['reason'] ?? ''}',
                  ),
                if (detail['status'] == 'left')
                  ListTile(
                    title: const Text('그만둔 날'),
                    subtitle: Text(
                      '${detail['ended_on'] ?? '—'} · 다시 함께 ${switch (detail['rehire']) {
                        'yes' => '네',
                        'maybe' => '나중에',
                        'no' => '아니요',
                        _ => '미정',
                      }}',
                    ),
                  )
                else
                  ListTile(
                    title: const Text('그만둠 처리'),
                    onTap: () => _leaveStaff(id),
                  ),
              ],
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
            return Row(
              children: [
                Expanded(
                  child: Text(
                    "${rows.first['worker_name'] ?? '직원'}님 시급이 없어요 · ${rows.length}건${pastOnly ? '\n지난 날짜의 근무는 시급을 수정할 수 없어요.' : ''}",
                    style: AppTextStyles.body2,
                  ),
                ),
                if (editable.isNotEmpty)
                  OutlinedButton(
                    style: _borderButton,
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
                    child: const Text('시급 넣기'),
                  ),
              ],
            );
          },
        ),
      for (final e in reasons.entries)
        Text('${e.key} · ${e.value}건', style: AppTextStyles.body2),
    ];
  }

  List<Widget> paySections(
    BoardJson data,
    List<BoardJson> sites,
    List<BoardJson> shifts,
  ) {
    final bySite = sites.length > 1 && payBySite;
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
    return [
      _card([
        _heading('$payPeriod 인건비'),
        Wrap(
          spacing: 4,
          children: [
            for (final period in ['이번 달', '지난주', '이번 주'])
              ChoiceChip(
                label: Text(period),
                selected: payPeriod == period,
                onSelected: (_) {
                  payPeriod = period;
                  refresh();
                },
              ),
          ],
        ),
        const Text('기본급 참고'),
        Text(
          amounts.isNotEmpty
              ? _won(amounts.fold<int>(0, (a, b) => a + b))
              : '아직 계산할 기록이 없어요',
          style: AppTextStyles.h2,
        ),
        if (amounts.isEmpty) Text('일한 시간 ${ariMinutes(totalMinutes)}'),
        if (missing > 0) ...[
          Text('계산 안 된 $missing건'),
          ...payReasons(shifts, data['week'], sites),
        ],
        OutlinedButton(
          style: _borderButton,
          onPressed: () => showRecordExport(context, api),
          child: const Text('기록 받기'),
        ),
      ]),
      if (sites.length > 1)
        toggle(bySite, (v) {
          payBySite = v;
          refresh();
        }),
      _card([
        _heading(bySite ? '현장별' : '사람별'),
        if (siteTotals)
          for (final site in aggregate)
            _payRow(
              site['name'],
              ((site['hours'] as num) * 60).round(),
              site['people_days'] > site['not_counted'] ? site['total'] : null,
            )
        else if (groups.isEmpty)
          const Text('아직 근무 기록이 없어요.')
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
                  reason: rows
                      .where((r) => confirmedBase(r) == null)
                      .map((r) {
                        return switch (r['pay_status']) {
                          'no_wage' => '시급 없음',
                          'not_hourly' => '시급제 아님',
                          _ => '출퇴근 기록 확인 필요',
                        };
                      })
                      .toSet()
                      .join(' · '),
                );
              },
            ),
      ]),
    ];
  }
}

Widget _payRow(String name, int minutes, num? amount, {String reason = ''}) =>
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(name),
      subtitle: Text(
        [
          ariMinutes(minutes),
          if (reason.isNotEmpty) reason,
          if (amount == null && reason.isEmpty) '계산 안 됨',
        ].join(' · '),
      ),
      trailing:
          amount == null
              ? null
              : Text(_won(amount), style: AppTextStyles.body2),
    );

class _Timeline extends StatelessWidget {
  final BoardJson person;
  final DateTime? now;
  final double from, to;
  const _Timeline({
    required this.person,
    required this.now,
    required this.from,
    required this.to,
  });
  double hour(String time) {
    final parts = time.split(':');
    return int.parse(parts.first) + int.parse(parts[1]) / 60;
  }

  @override
  Widget build(BuildContext context) {
    final start = hour(person['start']), rawEnd = hour(person['end']);
    final end = rawEnd <= start ? rawEnd + 24 : rawEnd;
    final status = person['status'] as String;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(person['name'], style: AppTextStyles.body2),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${person['start']}–${person['end']} · ${_status(person)}',
                  style: AppTextStyles.caption.copyWith(
                    color: statusColor(status),
                  ),
                ),
                LayoutBuilder(
                  builder: (_, box) {
                    double pos(double h) =>
                        ((h - from) / (to - from).clamp(1, 48)).clamp(0, 1) *
                        box.maxWidth;
                    return SizedBox(
                      height: 18,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(color: AppColors.bgMuted),
                          ),
                          Positioned(
                            left: pos(start),
                            width: pos(end) - pos(start),
                            top: 3,
                            bottom: 3,
                            child: CustomPaint(
                              foregroundPainter:
                                  status == 'plan'
                                      ? const WorkDashedBorder(
                                        AppColors.textDisabled,
                                      )
                                      : null,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color:
                                      [
                                            'no',
                                            'not_in',
                                            'absent',
                                          ].contains(status)
                                          ? Colors.transparent
                                          : status == 'plan'
                                          ? AppColors.bgCard
                                          : statusColor(
                                            status,
                                          ).withValues(alpha: .20),
                                  border:
                                      status == 'plan'
                                          ? null
                                          : Border.all(
                                            color: statusColor(status),
                                          ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.xs,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (now != null &&
                              now!.hour + now!.minute / 60 >= from &&
                              now!.hour + now!.minute / 60 <= to)
                            Positioned(
                              left: pos(now!.hour + now!.minute / 60),
                              width: 2,
                              top: 0,
                              bottom: 0,
                              child: const ColoredBox(color: AppColors.error),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
