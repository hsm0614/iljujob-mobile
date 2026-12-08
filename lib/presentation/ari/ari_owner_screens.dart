import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../data/services/ari_board_service.dart';
import '../../widget/app_toss.dart';
import '../../widget/app_ui.dart';
import '../../widget/picker_sheets.dart';
import '../screens/client_screen/applicant_management_screen.dart' show ariOpenApplicantsJob;
import 'ari_assignment_screen.dart';
import 'work_tab_paywall.dart';
import 'ari_attendance_ui.dart';

// 아리 첫 묶음(#419) — 사장님 홈 첫 줄 · 오늘 근무 · QR · 직원/근무 넣기 · 대신 갈 사람, 알바생 홈 한 줄.
// 시범 가게가 아니면 서버가 꺼짐(enabled:false·403)을 주고, 그때는 아무것도 그리지 않는다.

/// 홈 맨 위 한 줄(사장님·알바생 공용 모양): 일주이 + 작은 머리 + 제목 + 설명
class _AriLine extends StatelessWidget {
  final String label;
  final String title;
  final String? body;
  final List<List<String>> summary;
  final VoidCallback onTap;
  final VoidCallback? onAll; // 할 일이 떠 있을 때도 근무 화면으로 갈 길
  final String? button; // 오른쪽 작은 버튼 글자([보기]·[확인]). 없으면 꺾쇠
  final EdgeInsets margin;

  /// 탭마다 아래에 떠 있는 할 일 띠(12-08 승인 시안) — 파랑=할 일, 주황=내 답이 필요
  final bool strip;
  final bool urgent;
  const _AriLine({
    this.strip = false,
    this.urgent = false,
    required this.label,
    required this.title,
    this.body,
    this.summary = const [],
    required this.onTap,
    this.onAll,
    this.button,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 4),
  });

  /// 띠에서 [x]로 닫은 할 일 — 같은 할 일은 앱을 다시 켤 때까지 숨기고, 새 할 일이 생기면 다시 뜬다(12-08 대표)
  static final closed = ValueNotifier<Set<String>>({});
  String get _key => '$label|$title|$body';

  @override
  Widget build(BuildContext context) => !strip
      ? _line()
      : ValueListenableBuilder<Set<String>>(
          valueListenable: closed,
          builder: (_, set, __) => set.contains(_key) ? const SizedBox.shrink() : _line(),
        );

  Widget _line() => Padding(
    padding: margin,
    child: Material(
      color: !strip ? AppColors.bgSoft : urgent ? AppColors.warningLight : AppColors.primaryLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: strip ? BorderSide(color: urgent ? AppColors.warningBorder : const Color(0xFFCFE2FF), width: 1.5) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in summary)
                Wrap(spacing: 12, children: [for (final item in row) Text(item, style: AppTextStyles.body2)]),
              if (summary.isNotEmpty) const SizedBox(height: 6),
              _actionRow(),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _actionRow() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 처음 보일 때 한 번 톡 튄다(동작 줄이기 설정이면 멈춤)
      Padding(padding: const EdgeInsets.only(top: 2), child: Iljui(size: strip ? 36 : 30, motion: IljuiMotion.pop)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTextStyles.captionBold),
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            if (body != null)
              Text(body!, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
            if (onAll != null)
              InkWell(
                onTap: onAll,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: Text('근무 목록', style: AppTextStyles.captionBold.copyWith(color: AppColors.primary)),
                ),
              ),
          ],
        ),
      ),
      if (button == null && !strip)
        const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary)
      else if (button == null)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(AppRadius.full)),
            child: Text(button!, style: AppTextStyles.captionBold.copyWith(color: Colors.white)),
          ),
        ),
      if (strip)
        IconButton(
          tooltip: '닫기',
          visualDensity: VisualDensity.compact,
          onPressed: () => closed.value = {...closed.value, _key},
          icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textTertiary),
        ),
    ],
  );
}

/// 사장님 홈 맨 위 '아리 한 줄' — 지금 가장 급한 일 하나와 버튼 하나(서버 GET /api/ari/home-line, 12-06 아리 정리 §4-1).
/// 시범 가게가 아니면 line:null → 안 보인다.
class AriFirstLine extends StatefulWidget {
  final EdgeInsets margin;

  /// 위에 더 급한 카드(공개 일정 고치기)가 있으면 '챙길 일 없어요'는 숨긴다 — 바로 위 경고와 말이 엇갈렸다(재채점 12-06)
  final bool hideWhenEmpty;

  /// [보기]가 지원자일 때 — 지원자 탭으로 넘긴다(홈은 탭 안에 있어서 새 화면 대신 탭 바꾸기)
  final VoidCallback? onOpenApplicants;
  final ValueChanged<int>? onOpenWork;

  /// 탭 아래 할 일 띠로 쓸 때 — 할 일이 있을 때만 뜬다
  final bool strip;
  const AriFirstLine({
    this.strip = false,
    this.onOpenWork,
    super.key,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 4),
    this.hideWhenEmpty = false,
    this.onOpenApplicants,
  });
  @override
  State<AriFirstLine> createState() => _AriFirstLineState();
}

class _AriFirstLineState extends State<AriFirstLine> {
  // 세 번 불러 늦게 떠 화면이 밀렸다(12-07 퍼널) — 지난 답을 먼저 보이고, 처음엔 부드럽게 펼친다
  // ponytail: 앱 실행 동안만 기억(계정 바꾸면 다음 불러오기 전 잠깐 옛 줄), 문제 되면 로그아웃 때 비우기
  static Map<String, dynamic>? _last;
  Map<String, dynamic>? _response = _last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await AriService.homeLine();
      if (l['line'] != null) {
        const board = AriBoardService();
        final date = ariTodayYmd();
        final results = await Future.wait([
          board.today(date).catchError((_) => <String, dynamic>{}),
          board.weekRecords(previousMonday(DateTime.parse(date))).catchError((_) => <String, dynamic>{}),
        ]);
        if (mounted) {
          setState(
            () =>
                _response = _last = {
                  'line': l['line'],
                  'counts': results[0]['counts'],
                  'reviews': results[1].isEmpty ? null : boardReviewCount(results[1]),
                },
          );
        }
      } else if (mounted) {
        setState(() => _response = _last = null);
      }
    } catch (_) {
      if (mounted) setState(() => _response = null); // 꺼짐·통신 오류 = 안 보임
    }
  }

  Future<void> _open(Map action) async {
    final id = (action['assignmentId'] as num?)?.toInt();
    final roomId = (action['roomId'] as num?)?.toInt();
    switch (action['type']) {
      case 'applicants' when widget.onOpenApplicants != null:
        ariOpenApplicantsJob.value = (action['jobId'] as num?)?.toInt();
        widget.onOpenApplicants!();
        return;
      case 'room' when roomId != null:
        final info = await AriService.chatJobInfo(roomId);
        if (!mounted) return;
        await Navigator.of(context, rootNavigator: true).pushNamed(
          '/chat-room',
          arguments: <String, dynamic>{
            'chatRoomId': roomId,
            'jobInfo': {'id': action['jobId'], ...info},
          },
        );
      // 공고 살리기를 아리 한 줄로(12-08 아리 E) — 지원 0명 공고를 고쳐 보는 화면
      case 'job_rescue' when action['jobId'] != null:
        await Navigator.of(context, rootNavigator: true).pushNamed('/job-rescue', arguments: (action['jobId'] as num).toInt());
      case 'assignment' || 'confirm_end' when id != null:
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: id)));
      default:
        widget.onOpenWork?.call(2);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOut,
    alignment: Alignment.topCenter,
    child: _line(context),
  );

  Widget _line(BuildContext context) {
    final l = _response?['line'] as Map?;
    if (l == null) return const SizedBox.shrink();
    final action = (l['action'] as Map?) ?? const {};
    final none = action['type'] == null || action['type'] == 'none';
    final counts = _response?['counts'] as Map?;
    final summary = <List<String>>[];
    if (counts != null && boardStatusLabels.keys.any((k) => (counts[k] ?? 0) > 0)) {
      summary.add([for (final e in boardStatusLabels.entries) '${e.value} ${counts[e.key] ?? 0}']);
    }
    final reviews = _response?['reviews'] as int?;
    final review = (reviews ?? 0) > 0;
    final ended = action['type'] == 'confirm_end';
    if (!review && (none || ended) && (widget.strip || (widget.hideWhenEmpty && summary.isEmpty))) return const SizedBox.shrink();
    return _AriLine(
      strip: widget.strip,
      label: '아리',
      title:
          review
              ? '확인할 것 $reviews건'
              : ended
              ? (reviews == null ? '출퇴근 기록 보기' : '확인할 일 없어요')
              : '${l['text']}',
      summary: widget.strip ? const [] : summary,
      button:
          review
              ? '확인'
              : ended
              ? null
              : l['button'] as String?,
      onTap:
          review || ended || none
              ? () => widget.onOpenWork?.call(review || (ended && reviews == null) ? 2 : 0)
              : () => _open(action),
      onAll: widget.strip ? null : () => widget.onOpenWork?.call(0),
      margin: widget.strip ? const EdgeInsets.fromLTRB(12, 8, 12, 8) : widget.margin,
    );
  }
}

/// 알바생 홈 한 줄 — 가장 가까운 아리 근무. 없으면 안 보임
class AriWorkerLine extends StatefulWidget {
  /// 탭 아래 할 일 띠로 쓸 때(12-08 승인 시안)
  final bool strip;
  const AriWorkerLine({super.key, this.strip = false});
  @override
  State<AriWorkerLine> createState() => _AriWorkerLineState();
}

class _AriWorkerLineState extends State<AriWorkerLine> {
  int _generation = 0;
  bool _loadFailed = false;
  Map<String, dynamic>? _a;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final yesterday = ariTodayYmd(DateTime.now().toUtc().subtract(const Duration(days: 1)));
      final open =
          (await AriService.me())
              .where(
                (a) =>
                    a['status'] == 'active' &&
                    (a['record'] as Map)['state'] != 'confirmed' &&
                    '${(a['slot'] as Map)['work_date']}'.compareTo(yesterday) >= 0,
              )
              .toList();
      // 사장님 확인만 남은 근무보다 내가 답·출근할 근무를 먼저 보여 준다
      final a = open.where((a) => (a['record'] as Map)['next'] != 'owner').firstOrNull ?? open.firstOrNull;
      if (!mounted || generation != _generation) return;
      setState(() {
        _a = a;
        _loadFailed = false;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _loadFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadFailed && widget.strip) return const SizedBox.shrink();
    if (_loadFailed) return _AriLine(label: '내 근무', title: '근무를 불러오지 못했어요', button: '다시 불러오기', onTap: _load);
    final a = _a;
    if (a == null) return const SizedBox.shrink();
    final r = a['record'] as Map;
    final pending = a['answer'] == 'pending';
    return _AriLine(
      strip: widget.strip,
      urgent: pending || r['next'] == 'worker',
      margin: widget.strip ? const EdgeInsets.fromLTRB(12, 8, 12, 8) : const EdgeInsets.fromLTRB(16, 8, 16, 4),
      label: '아리 · ${a['company_name']}',
      title: ariWhen(a['slot'] as Map),
      body:
          pending
              ? (a['replaces_id'] != null ? '대신 오실 수 있어요? 눌러서 답해 주세요.' : '오실 수 있어요? 눌러서 답해 주세요.')
              : a['answer'] == 'no'
              ? '못 간다고 답했어요.'
              : r['next'] == 'worker'
              ? '사장님이 기록을 고쳤어요. 눌러서 확인해 주세요.'
              : ariStateLabel[r['state']], // 출퇴근은 채팅 위 [출근 확인] → [퇴근했어요](12-06 대표)
      onTap: () async {
        // 공고 근무는 출퇴근이 채팅 한 길 — 홈에서 바로 그 채팅으로(기록 화면을 거치면 한 번 더 눌렀다, 12-06 대표 결정).
        // 답하기·고친 기록 확인은 기록 화면에서 한다
        if (!ariHomeOpensChat(a) || !await openAriWorkChat(context, a)) {
          if (!context.mounted) return;
          await Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: (a['id'] as num).toInt())),
          );
        }
        _load();
      },
    );
  }
}

/// 홈 내 근무 줄을 누르면 채팅으로 갈지 — 공고 근무이고, 답하기(대기)·못 감·고친 기록 확인이 아닐 때
bool ariHomeOpensChat(Map a) =>
    a['confirmation_id'] != null &&
    a['answer'] != 'pending' &&
    a['answer'] != 'no' &&
    (a['record'] as Map?)?['next'] != 'worker';

/// 배정 뒤: 앱 없는 직원이면 링크 공유를 권한다. 우리 쪽에서 문자를 보내지 않는다.
Future<void> _afterAssign(BuildContext context, Map staff, String? link) async {
  if (staff['has_app'] == true || link == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('넣었어요. 아리가 앱으로 "오실 수 있어요?" 물어봐요. 당일 근무는 바로, 아니면 전날 저녁에요.')));
    return;
  }
  final send = await showAriChoiceSheet(
    context,
    title: '${staff['name']} 님께 링크를 보내 주세요',
    message: '앱이 없는 분이에요. 카톡이나 문자로 링크를 보내면 거기서 갈게요·못 가요, 출근·퇴근을 남겨요.',
    cancelLabel: '나중에',
    confirmLabel: '링크 보내기',
  );
  if (send == true && context.mounted) await shareAriLink(context, link, '${staff['name']} 님, 근무 확인 링크예요.');
}

Future<void> shareAriLink(BuildContext context, String link, String lead) async {
  final text = '$lead 눌러서 갈게요·못 가요, 출근·퇴근을 남겨 주세요.\n$link';
  try {
    await SharePlus.instance.share(ShareParams(text: text));
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('링크를 복사했어요. 카톡이나 문자로 보내 주세요.')));
    }
  }
}

/// 원래 직원 한 명 넣기(이름·번호). 넣은 직원을 돌려준다
Future<Map<String, dynamic>?> showAriAddStaffSheet(BuildContext context) {
  final name = TextEditingController(), phone = TextEditingController();
  var busy = false;
  String? err;
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => AppSheetFrame(
                title: '원래 직원 넣기',
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('같은 번호로 알바일주 앱을 쓰면 자동으로 이어져요. 우리가 문자를 보내지 않아요.', style: AppTextStyles.body2),
                    const SizedBox(height: 12),
                    TextField(
                      controller: name,
                      decoration: const InputDecoration(labelText: '이름'),
                      onChanged: (_) => set(() {}),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: '휴대폰 번호', hintText: '01012345678'),
                      onChanged: (_) => set(() {}),
                    ),
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(err!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
                      ),
                  ],
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: '넣기',
                  loading: busy,
                  onConfirm:
                      name.text.trim().isEmpty || phone.text.length < 10
                          ? null
                          : () async {
                            set(() => (busy = true, err = null));
                            try {
                              final s = await AriService.addStaff(name.text.trim(), phone.text);
                              if (ctx.mounted) Navigator.pop(ctx, s);
                            } catch (e) {
                              set(() => (busy = false, err = '$e'));
                            }
                          },
                ),
              ),
        ),
  );
}

/// 근무 한 칸 넣기(날짜·시작·끝, 공고 없음) + 직원(선택)
Future<void> showAriAddSlotSheet(BuildContext context, {int? staffId}) async {
  final wageController = TextEditingController();
  final staff = await AriService.staff().catchError((_) => <Map<String, dynamic>>[]);
  if (!context.mounted) return;
  final kstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
  var date = DateTime(kstNow.year, kstNow.month, kstNow.day + 1);
  var start = const TimeOfDay(hour: 9, minute: 0), end = const TimeOfDay(hour: 18, minute: 0);
  int? pick = staffId;
  var busy = false;
  String? err;
  String hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final done = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => AppSheetFrame(
                title: '근무 넣기',
                bodyPadding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TossRow(
                      label: '날짜',
                      trailing: tossValue(ariDay(ariYmd(date))),
                      onTap: () async {
                        final d = await pickDateSheet(
                          ctx,
                          firstDate: DateTime(kstNow.year, kstNow.month, kstNow.day),
                          lastDate: DateTime(kstNow.year, kstNow.month + 2, kstNow.day),
                          initial: date,
                        );
                        if (d != null) set(() => date = d);
                      },
                    ),
                    TossRow(
                      label: '시간',
                      trailing: tossValue('${hm(start)}~${hm(end)}'),
                      onTap: () async {
                        final r = await pickTimeRangeSheet(ctx, start: start, end: end);
                        if (r != null) set(() => (start, end) = r);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: TextField(
                        controller: wageController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(labelText: '시급 (원, 선택)'),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Text('시급을 적으면 출퇴근 탭에서 인건비를 계산해 드려요.', style: AppTextStyles.body2),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
                      child: Text('누가 일하나요?', style: AppTextStyles.body2),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in staff)
                            ChoiceChip(
                              label: Text('${s['name']}'),
                              selected: pick == s['id'],
                              onSelected: (v) => set(() => pick = v ? (s['id'] as num).toInt() : null),
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('직원 넣기'),
                            onPressed: () async {
                              final s = await showAriAddStaffSheet(ctx);
                              if (s == null) return;
                              staff.add(s);
                              set(() => pick = (s['id'] as num).toInt());
                            },
                          ),
                        ],
                      ),
                    ),
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: Text(err!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
                      ),
                  ],
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: '넣기',
                  loading: busy,
                  onConfirm: () async {
                    final wage = wageController.text.isEmpty ? null : int.tryParse(wageController.text);
                    if (wage != null && (wage < 1000 || wage > 1000000)) {
                      set(() => err = '시급은 1,000~1,000,000원으로 적어 주세요.');
                      return;
                    }
                    set(() => (busy = true, err = null));
                    try {
                      final r = await AriService.createSlot(
                        workDate: ariYmd(date),
                        start: hm(start),
                        end: hm(end),
                        staffId: pick,
                        hourlyWage: wage,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, r);
                    } on WorkTabPaid catch (e) {
                      // 4명부터·여러 현장은 구독(12-08 근무 칸 가격) — 넣기 시트를 닫고 구독 시트
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) await showWorkTabPaidSheet(context, e);
                    } catch (e) {
                      set(() => (busy = false, err = '$e'));
                    }
                  },
                ),
              ),
        ),
  );
  wageController.dispose();
  if (done == null || !context.mounted) return;
  if (done['wage_warning'] == 'below_min_wage') {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('최저시급(10,320원)보다 낮아요. 확인해 주세요.')));
  }
  final s = staff.where((s) => s['id'] == pick).firstOrNull;
  if (s == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('근무를 넣었어요. 일할 사람은 근무 화면에서 골라요.')));
  } else {
    await _afterAssign(context, s, done['link_url'] as String?);
  }
}

/// 30초마다 바뀌는 QR — 매장에서 사장님 휴대폰에 띄운다
class AriQrScreen extends StatelessWidget {
  const AriQrScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bgCard,
    appBar: AppBar(title: const Text('출퇴근 QR')),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text('직원이 휴대폰 카메라로 찍으면\n출근·퇴근이 남아요', textAlign: TextAlign.center, style: AppTextStyles.h2),
              const SizedBox(height: 20),
              AriQrView(fetch: AriService.qr),
              const SizedBox(height: 16),
              const Text('사진으로 보내면 30초 뒤엔 쓸 수 없어요.', textAlign: TextAlign.center, style: AppTextStyles.body2),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 서버 QR을 그리고 expires_in초 뒤 다시 받는다. [fetch]는 시험용으로 바꿀 수 있다.
class AriQrView extends StatefulWidget {
  final Future<Map<String, dynamic>> Function() fetch;
  const AriQrView({super.key, required this.fetch});
  @override
  State<AriQrView> createState() => _AriQrViewState();
}

class _AriQrViewState extends State<AriQrView> {
  String? _code;
  String? _err;
  int _left = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _get();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_left <= 1) {
        _left = 30; // 받는 동안 겹쳐 부르지 않게
        _get();
      } else {
        setState(() => _left--);
      }
    });
  }

  Future<void> _get() async {
    try {
      final r = await widget.fetch();
      if (!mounted) return;
      setState(() {
        _code = r['code'] as String?;
        _left = ((r['expires_in'] as num?)?.toInt() ?? 30).clamp(1, 60);
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => (_err = '$e', _left = 5)); // 5초 뒤 다시
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final size = (MediaQuery.sizeOf(context).width - 64).clamp(160.0, 280.0);
    return Column(
      children: [
        SizedBox.square(
          dimension: size,
          child:
              code == null
                  ? Center(child: Text(_err ?? '불러오는 중…', textAlign: TextAlign.center, style: AppTextStyles.body2))
                  : QrImageView(
                    key: ValueKey(code),
                    data: ariQrData(code),
                    size: size,
                    backgroundColor: AppColors.bgCard,
                  ),
        ),
        const SizedBox(height: 8),
        Text(code == null ? '' : '$_left초 뒤 바뀌어요', style: AppTextStyles.body2),
      ],
    );
  }
}

/// 못 온다고 할 때 — 우리 직원·지난번 일한 분 중 사장님이 고른 사람에게만 묻는다
class AriReplaceScreen extends StatefulWidget {
  final int assignmentId;
  const AriReplaceScreen({super.key, required this.assignmentId});
  @override
  State<AriReplaceScreen> createState() => _AriReplaceScreenState();
}

class _AriReplaceScreenState extends State<AriReplaceScreen> {
  List<Map<String, dynamic>>? _cands;
  List<Map<String, dynamic>>? _offers;
  final Set<int> _picked = {};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AriService.candidates(widget.assignmentId)
        .then((c) => mounted ? setState(() => _cands = c) : null)
        .catchError((e) => mounted ? setState(() => _error = '$e') : null);
  }

  Future<void> _send() async {
    final picked = [for (final i in _picked) _cands![i]];
    setState(() => _busy = true);
    try {
      final offers = await AriService.replace(
        widget.assignmentId,
        [
          for (final c in picked)
            if (c['source'] == 'staff') (c['staff_id'] as num).toInt(),
        ],
        [
          for (final c in picked)
            if (c['source'] == 'past') (c['worker_id'] as num).toInt(),
        ],
      );
      if (mounted) setState(() => _offers = offers);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cands = _cands, offers = _offers;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('대신 갈 사람 찾기')),
      bottomNavigationBar:
          offers != null || cands == null || cands.isEmpty
              ? null
              : AppBottomBar(
                child: AppPrimaryButton(
                  label: _picked.isEmpty ? '물어볼 사람을 골라 주세요' : '${_picked.length}명에게 물어보기',
                  loading: _busy,
                  onPressed: _picked.isEmpty ? null : _send,
                ),
              ),
      body:
          offers != null
              ? ListView(
                padding: const EdgeInsets.only(top: 12),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                    child: Text("먼저 '갈게요'한 한 분으로 정해져요. 정해지면 아리가 알려 드려요.", style: AppTextStyles.body2),
                  ),
                  TossCard(
                    children: [
                      for (final o in offers)
                        TossRow(
                          label: '${o['name']}',
                          trailing:
                              o['has_app'] == true
                                  ? tossValue(
                                    o['pushed'] == true ? '앱으로 물었어요' : '아침 8시 뒤 물어요',
                                    color: AppColors.textSecondary,
                                  )
                                  : const TossBlueChip('링크 보내기'),
                          onTap:
                              o['has_app'] == true
                                  ? null
                                  : () => shareAriLink(context, '${o['link_url']}', '${o['name']} 님, 대신 근무 부탁 링크예요.'),
                        ),
                    ],
                  ),
                ],
              )
              : cands == null
              ? (_error == null
                  ? const AppSkeletonList(rows: 4)
                  : AppEmptyState(icon: Icons.error_outline_rounded, title: _error!))
              : cands.isEmpty
              ? const AppEmptyState(
                icon: Icons.group_outlined,
                title: '물어볼 사람이 아직 없어요',
                message: '원래 직원을 더 넣거나, 공고로 일한 분이 생기면 여기에 보여요.',
              )
              : ListView(
                padding: const EdgeInsets.only(top: 12),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                    child: Text('고른 분에게만 물어요. 먼저 갈게요한 한 분으로 정해져요.', style: AppTextStyles.body2),
                  ),
                  TossCard(
                    children: [
                      for (final (i, c) in cands.indexed)
                        CheckboxListTile(
                          value: _picked.contains(i),
                          onChanged:
                              (v) =>
                                  setState(() => v == true && _picked.length < 10 ? _picked.add(i) : _picked.remove(i)),
                          title: Text('${c['name']}', style: AppTextStyles.body1),
                          subtitle: Text(
                            '${c['source'] == 'staff' ? '우리 직원' : '지난번 일한 분'}${c['has_app'] == true ? '' : ' · 앱 없음(링크)'}',
                            style: AppTextStyles.body2,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
    );
  }
}
