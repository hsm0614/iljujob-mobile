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
  const _AriLine({
    required this.label,
    required this.title,
    this.body,
    this.summary = const [],
    required this.onTap,
    this.onAll,
    this.button,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 4),
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: AppColors.bgSoft,
      borderRadius: BorderRadius.circular(AppRadius.lg),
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
      const Padding(padding: EdgeInsets.only(top: 2), child: Iljui(size: 30)),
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
      if (button == null)
        const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary)
      else
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(AppRadius.full)),
            child: Text(button!, style: AppTextStyles.captionBold.copyWith(color: Colors.white)),
          ),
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
  const AriFirstLine({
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
  Map<String, dynamic>? _response;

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
                _response = {
                  'line': l['line'],
                  'counts': results[0]['counts'],
                  'reviews': results[1].isEmpty ? null : boardReviewCount(results[1]),
                },
          );
        }
      } else if (mounted) {
        setState(() => _response = null);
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
      case 'assignment' || 'confirm_end' when id != null:
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: id)));
      default:
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AriTodayScreen()));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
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
    if (!review && (none || ended) && widget.hideWhenEmpty && summary.isEmpty) return const SizedBox.shrink();
    return _AriLine(
      label: '아리',
      title:
          review
              ? '확인할 것 $reviews건'
              : ended
              ? (reviews == null ? '출퇴근 기록 보기' : '확인할 일 없어요')
              : '${l['text']}',
      summary: summary,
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
      onAll: () => widget.onOpenWork?.call(0),
      margin: widget.margin,
    );
  }
}

/// /today 항목을 누르면 갈 곳(계약서 '누르면' 표). 항목이 없으면 오늘 근무 화면
Future<void> openAriItem(BuildContext context, Map? item) async {
  final id = (item?['assignment_id'] as num?)?.toInt();
  switch (item?['kind']) {
    case 'replace' when id != null:
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AriReplaceScreen(assignmentId: id)));
    case 'add_staff':
      final s = await showAriAddStaffSheet(context);
      if (s != null && context.mounted) await showAriAddSlotSheet(context, staffId: (s['id'] as num).toInt());
    case 'add_slot':
      await showAriAddSlotSheet(context);
    case _ when id != null:
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: id)));
    default:
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AriTodayScreen()));
  }
}

/// 알바생 홈 한 줄 — 가장 가까운 아리 근무. 없으면 안 보임
class AriWorkerLine extends StatefulWidget {
  const AriWorkerLine({super.key});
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
    if (_loadFailed) return _AriLine(label: '내 근무', title: '근무를 불러오지 못했어요', button: '다시 불러오기', onTap: _load);
    final a = _a;
    if (a == null) return const SizedBox.shrink();
    final r = a['record'] as Map;
    final pending = a['answer'] == 'pending';
    return _AriLine(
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

/// 사장님 '오늘' — 확인할 일 + 날짜별 근무(오늘·어제는 찍힌 길까지)
class AriTodayScreen extends StatefulWidget {
  const AriTodayScreen({super.key});
  @override
  State<AriTodayScreen> createState() => _AriTodayScreenState();
}

class _AriTodayScreenState extends State<AriTodayScreen> {
  List<Map<String, dynamic>>? _slots;
  List<Map<String, dynamic>> _items = const [];
  final Map<int, Map<String, dynamic>> _details = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Future.wait([AriService.slots(), AriService.today()]);
      final slots = res[0] as List<Map<String, dynamic>>;
      final today = ariTodayYmd();
      final yesterday = ariTodayYmd(DateTime.now().toUtc().subtract(const Duration(days: 1)));
      // 오늘·어제 근무는 자세히(고친 값 포함) — 시범 가게라 몇 건 안 된다
      final ids = [
        for (final s in slots)
          if (s['work_date'] == today || s['work_date'] == yesterday)
            for (final a in (s['assignments'] as List).cast<Map>()) (a['id'] as num).toInt(),
      ];
      final ds = await Future.wait(ids.map(AriService.detail));
      if (!mounted) return;
      setState(() {
        _slots = slots;
        _items =
            ((res[1] as Map)['items'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList();
        _details
          ..clear()
          ..addEntries([for (var i = 0; i < ids.length; i++) MapEntry(ids[i], ds[i])]);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _go(Future<void> Function() f) async {
    await f();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final slots = _slots;
    final todo = _items.where((i) => i['assignment_id'] != null).toList();
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('근무'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AriQrScreen())),
            icon: const Icon(Icons.qr_code_2_rounded),
            label: const Text('출근 QR'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: AppBottomBar(
        child: ariButtonTheme(context, AppSheetFrame.actions(
          cancelLabel: '직원 넣기',
          onCancel: () => _go(() async => showAriAddStaffSheet(context)),
          confirmLabel: '근무 넣기',
          onConfirm: () => _go(() => showAriAddSlotSheet(context)),
        )),
      ),
      body:
          slots == null
              ? (_error == null
                  ? const AppSkeletonList(rows: 4)
                  : AppEmptyState(
                    icon: Icons.error_outline_rounded,
                    title: _error!,
                    actionLabel: '다시 시도',
                    onAction: _load,
                    secondaryAction: true,
                  ))
              : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.only(top: 12, bottom: 24),
                  children: [
                    if (todo.isNotEmpty)
                      TossCard(
                        title: '확인할 일 ${todo.length}',
                        children: [
                          for (final i in todo)
                            TossRow(label: '${i['title']}', onTap: () => _go(() => openAriItem(context, i))),
                        ],
                      ),
                    if (slots.isEmpty)
                      const AppEmptyState(
                        icon: Icons.event_available_outlined,
                        title: '아직 넣은 근무가 없어요',
                        message: '원래 직원을 번호로 넣고, 근무를 하나 넣어 보세요. 공고는 없어도 돼요.',
                      ),
                    for (final s in slots) ..._slot(s),
                  ],
                ),
              ),
    );
  }

  List<Widget> _slot(Map s) {
    final list = (s['assignments'] as List).cast<Map>();
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Text(
        '${s['work_date'] == ariTodayYmd() ? '오늘 · ' : ''}${ariWhen(s)}${s['place'] == null ? '' : ' · ${s['place']}'}',
        style: AppTextStyles.h3,
      ),
    );
    if (list.isEmpty) {
      return [
        head,
        TossCard(
          children: [
            TossRow(
              label: '아직 맡은 사람이 없어요',
              trailing: const TossBlueChip('직원 고르기'),
              onTap: () => _go(() => _assign((s['id'] as num).toInt())),
            ),
          ],
        ),
      ];
    }
    return [
      head,
      for (final a in list)
        AriRecordCard(
          a: _details[(a['id'] as num).toInt()] ?? a,
          owner: true,
          onTap:
              () => _go(
                () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => AriAssignmentScreen(id: (a['id'] as num).toInt())),
                ),
              ),
        ),
    ];
  }

  Future<void> _assign(int slotId) async {
    final staff = await _pickStaff(context);
    if (staff == null || !mounted) return;
    try {
      final r = await AriService.assign(slotId, (staff['id'] as num).toInt());
      if (mounted) await _afterAssign(context, staff, r['link_url'] as String?);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

/// 직원 고르기 시트(없으면 넣기로)
Future<Map<String, dynamic>?> _pickStaff(BuildContext context) async {
  final list = await AriService.staff().catchError((_) => <Map<String, dynamic>>[]);
  if (!context.mounted) return null;
  if (list.isEmpty) return showAriAddStaffSheet(context);
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => AppSheetFrame(
          title: '누가 일하나요?',
          bodyPadding: EdgeInsets.zero,
          body: Column(
            children: [
              for (final s in list)
                AppSheetTile(
                  title: '${s['name']}',
                  subtitle: s['has_app'] == true ? null : '앱 없음 · 링크로 보내요',
                  onTap: () => Navigator.pop(ctx, s),
                ),
              AppSheetTile(
                icon: Icons.person_add_alt_1_outlined,
                title: '새 직원 넣기',
                onTap: () async {
                  final s = await showAriAddStaffSheet(ctx);
                  if (ctx.mounted) Navigator.pop(ctx, s);
                },
              ),
            ],
          ),
        ),
  );
}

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
