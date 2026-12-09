import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_ask_service.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/job_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/ari_confirm_card.dart';
import '../screens/client_screen/client_main_screen.dart';
import '../screens/plan_hub_screen.dart';
import '../screens/worker_screen/home_screen.dart';
import '../screens/worker_screen/job_detail_screen.dart';
import '../screens/worker_screen/labor_consult_screen.dart';

/// 아리에게 부탁하기(12-08 아리 비서·에이전트 C·F) — 오른쪽 아래 '아리에게 물어보기 · AI' 버튼 → 아리 대화방(답·확인 카드).
/// 채팅 탭에 섞지 않는다(사장님↔알바생 채팅과 구분, 12-06 대표). 마이크는 OS 받아쓰기(키보드 마이크)를 쓴다.
/// 켜짐은 서버가 정한다(근무 칸과 같은 시범 가게 판정) — 꺼진 사람에겐 [AriFab]이 아무것도 그리지 않는다.
/// 홈·근무 칸의 입력칸은 12-08 대표 "홈이 난잡해질 수도"로 뺐다 — 들어가는 곳은 버튼 하나.

/// 아리 대화방을 연다(12-08 대표 "대화방으로 키우긴 해야지") — 입력칸·떠 있는 아리 버튼·아리 한 줄이 모두 같은 방으로.
/// 카드로 화면 열기를 고르면 방을 닫고 그 화면으로 간다([onOpen]이 먼저 처리할 수 있다).
Future<void> showAriAskSheet(
  BuildContext context, {
  bool worker = false,
  String? first,
  bool Function(String route, Map<String, dynamic> args)? onOpen,
}) async {
  if (!await ensureAiConsent(context) || !context.mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
  final picked = await Navigator.of(context).push<(String, Map<String, dynamic>)>(
    MaterialPageRoute(builder: (_) => AriChatScreen(worker: worker, first: first)),
  );
  if (picked == null || !context.mounted) return;
  if (onOpen?.call(picked.$1, picked.$2) == true) return;
  ariOpenRoute(context, picked.$1, picked.$2, worker: worker);
}

/// 오른쪽 아래 떠 있는 아리(12-08 대표 "봇처럼 오른쪽 하단", 시안 ②) — 이름표 버튼 '아리에게 물어보기 · AI'.
/// 처음 한 번 말풍선으로 알려 주고, 목록을 내리면([small]) 동그라미로 작아진다. 시범 가게·그 직원에게만 보인다.
class AriFab extends StatefulWidget {
  final bool worker;
  final bool Function(String route, Map<String, dynamic> args)? onOpen;
  const AriFab({super.key, this.worker = false, this.onOpen});

  /// 화면 쪽 스크롤이 내려가면 true — 메인 화면이 [ariFabScroll]로 바꾼다
  static final small = ValueNotifier<bool>(false);

  @override
  State<AriFab> createState() => _AriFabState();
}

/// 메인 화면 body를 감싸서, 목록을 내리면 아리 버튼을 동그라미로 줄인다
bool ariFabScroll(ScrollNotification n) {
  if (n.metrics.axis == Axis.vertical && n.depth <= 3) AriFab.small.value = n.metrics.pixels > 40;
  return false;
}

class _AriFabState extends State<AriFab> {
  static const _tipKey = 'ari_fab_tip_seen';
  bool _on = false, _tip = false;

  @override
  void initState() {
    super.initState();
    AriAskService.enabled().then((v) async {
      if (!mounted || !v) return;
      final p = await SharedPreferences.getInstance();
      if (mounted) setState(() => (_on = true, _tip = p.getBool(_tipKey) != true));
    });
    AriFab.small.addListener(_shrunk);
  }

  @override
  void dispose() {
    AriFab.small.removeListener(_shrunk);
    super.dispose();
  }

  void _shrunk() {
    if (AriFab.small.value && _tip) _hideTip();
    if (mounted) setState(() {});
  }

  void _hideTip() {
    if (mounted) setState(() => _tip = false);
    SharedPreferences.getInstance().then((p) => p.setBool(_tipKey, true));
  }

  void _open() {
    _hideTip();
    showAriAskSheet(context, worker: widget.worker, onOpen: widget.onOpen);
  }

  @override
  Widget build(BuildContext context) {
    if (!_on) return const SizedBox.shrink();
    final small = AriFab.small.value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_tip) ...[
          Container(
            constraints: const BoxConstraints(maxWidth: 240),
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            decoration: BoxDecoration(color: AppColors.textPrimary, borderRadius: BorderRadius.circular(12)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    widget.worker ? '궁금한 건 저한테 물어보세요. 내 근무·시간·지원을 찾아 드려요.' : '궁금한 건 저한테 물어보세요. 근무·직원·공고 일을 대신 찾아 드려요.',
                    style: AppTextStyles.body2.copyWith(color: Colors.white, height: 1.45),
                  ),
                ),
                Semantics(
                  button: true,
                  label: '알림 닫기',
                  child: GestureDetector(
                    onTap: _hideTip,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Semantics(
          button: true,
          label: '아리에게 물어보기, AI 비서',
          child: GestureDetector(
            onTap: _open,
            child: AppPressScale(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                height: 52,
                padding: EdgeInsets.fromLTRB(6, 6, small ? 6 : 14, 6),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: const [BoxShadow(color: Color(0x593B8AFF), blurRadius: 20, offset: Offset(0, 8))],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: const Iljui(size: 34, mood: IljuiMood.happy),
                    ),
                    if (!small) ...[
                      const SizedBox(width: 8),
                      Text(
                        '아리에게 물어보기',
                        style: AppTextStyles.body1.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 6),
                      const _AiBadge(onBlue: true),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AiBadge extends StatelessWidget {
  final bool onBlue;
  final String label;
  const _AiBadge({this.onBlue = false, this.label = 'AI'});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: onBlue ? Colors.white.withValues(alpha: 0.22) : AppColors.primaryLight,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      style: AppTextStyles.caption.copyWith(
        fontWeight: FontWeight.w800,
        color: onBlue ? Colors.white : AppColors.primaryDark,
      ),
    ),
  );
}

/// 아리 카드의 화면 이름 → 앱 화면. 서버 lib/ariTools.js OWNER_SCREENS·WORKER_SCREENS와 같은 이름
void ariOpenRoute(BuildContext context, String route, Map<String, dynamic> args, {bool worker = false}) {
  final nav = Navigator.of(context);
  if (route == 'my_page') {
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => worker ? const HomeScreen(initialTabIndex: 4) : const ClientMainScreen(initialTabIndex: 4),
      ),
      (_) => false,
    );
    return;
  }
  if (route == 'subscription') {
    // 아리를 다 썼을 때 구독 안내(12-09 토큰식)
    nav.push(MaterialPageRoute(builder: (_) => PlanHubScreen(source: 'ari', initialPick: '${args['pick'] ?? 'many'}')));
    return;
  }
  if (route == 'job') {
    // 아리가 찾아 준 공고(12-08 find_jobs) — 상세를 불러와서 연다
    final id = int.tryParse('${args['id']}');
    if (id == null) return;
    () async {
      final job = await JobService.fetchJobByIdWithToken(id, await AuthenticatedHttpClient.accessToken());
      if (job != null) nav.push(MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)));
    }();
    return;
  }
  // 근무 칸 하위 탭: 0 근무표 · 2 출퇴근 · 3 직원 · 4 급여 (WorkTab.initialTab)
  const workSub = {'work_week': 0, 'work_today': 2, 'work_records': 2, 'work_staff': 3, 'work_pay': 4};
  if (workSub.containsKey(route)) {
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => ClientMainScreen(initialTabIndex: 1, workSubtab: workSub[route])),
      (_) => false,
    );
  } else if (route == 'applicants') {
    nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const ClientMainScreen(initialTabIndex: 0)), (_) => false);
  } else if (route == 'job_post') {
    // 공고 올리기 화면을 채워서 연다(저장·게시는 사장님이 그 화면에서)
    nav.pushNamed(
      '/post_job',
      arguments: {
        'workSlot': {
          if (args['work_date'] != null) 'date': args['work_date'],
          if (args['start_time'] != null) 'start': args['start_time'],
          if (args['end_time'] != null) 'end': args['end_time'],
          if (args['hourly_wage'] != null) 'wage': args['hourly_wage'],
          if (args['title'] != null) 'role': args['title'],
        },
      },
    );
  } else if (route == 'my_work' || route == 'my_applications' || route == 'interview_prep') {
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => HomeScreen(initialTabIndex: route == 'my_work' ? 0 : 1)),
      (_) => false,
    );
  } else if (route == 'labor_consult') {
    nav.push(MaterialPageRoute(builder: (_) => const LaborConsultScreen()));
  }
}

/// 아리 대화방 한 화면(12-08) — 사장님·알바생 각각 한 방. 지난 대화는 서버에 90일 남고, 맨 위로 올리면 더 불러온다.
/// 사람 채팅 탭과 섞지 않는다(12-06 대표). 아리가 먼저 보낸 것(아침·저녁 정리, 빠진 퇴근 질문)도 여기 쌓인다.
class AriChatScreen extends StatefulWidget {
  final bool worker;
  final String? first;
  const AriChatScreen({super.key, this.worker = false, this.first});

  @override
  State<AriChatScreen> createState() => _AriChatScreenState();
}

class _AriChatScreenState extends State<AriChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <Map<String, dynamic>>[]; // 오래된 것부터
  bool _loading = true, _busy = false, _older = true, _loadingOlder = false;
  Map<String, dynamic>? _usageNote; // 거의 다 썼을 때 한 줄(12-09 토큰식 — 숫자 없이, 문구는 서버가)

  List<(String, String)> get _chips =>
      widget.worker
          ? const [('다음 근무 언제?', '다음 근무 언제야?'), ('이번 달 몇 시간?', '이번 달 몇 시간 일했어?'), ('내 지원 현황', '내 지원 어떻게 됐어?')]
          : const [
            ('오늘 누가 와?', '오늘 누가 와?'),
            ('빈 근무 찾기', '빈 근무 있어?'),
            ('근무 넣기', '근무 넣어 줘'),
            ('공고 올리기', '알바 공고 올려 줘'),
            ('이번 달 인건비', '이번 달 급여 보여 줘'),
          ];

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('ari_chat');
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _loadOlder();
    });
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await AriAskService.chat();
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(m);
        _older = m.length >= 30;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => (_loading = false, _older = false));
    }
    if (widget.first != null) _send(widget.first!);
  }

  Future<void> _loadOlder() async {
    final firstId = _msgs.isEmpty ? null : _msgs.first['id'];
    if (!_older || _loadingOlder || firstId is! int) return;
    _loadingOlder = true;
    try {
      final m = await AriAskService.chat(before: firstId);
      if (!mounted) return;
      setState(() {
        _msgs.insertAll(0, m);
        _older = m.length >= 30;
      });
    } catch (_) {
      _older = false;
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.length < 2 || _busy) return;
    final mine = <String, dynamic>{'role': 'me', 'text': text};
    setState(() {
      _msgs.add(mine);
      _busy = true;
      _ctrl.clear();
    });
    _toEnd();
    try {
      final r = await AriAskService.ask(text, const []); // 기억은 서버가 방에서 꺼낸다
      final saved =
          ((r['messages'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _usageNote = (r['usage_note'] as Map?)?.cast<String, dynamic>();
        _msgs.remove(mine);
        _msgs.addAll(
          saved.isNotEmpty
              ? saved
              : [
                mine,
                {'role': 'ari', 'text': '${r['answer'] ?? ''}', 'cards': r['cards'] ?? const []},
              ],
        );
      });
    } catch (e) {
      if (mounted) setState(() => _msgs.add({'role': 'ari', 'text': '$e', 'local': true}));
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  void _open(String route, Map<String, dynamic> args) => Navigator.pop(context, (route, args));

  Future<void> _clear() async {
    final ok = await showAppSheet(
      context,
      title: '아리와 나눈 대화를 모두 지울까요?',
      message: '지운 대화는 되돌릴 수 없어요. 대화는 90일이 지나면 저절로 지워져요.',
      confirmLabel: '모두 지우기',
      cancelLabel: '그대로 두기',
      destructive: true,
    );
    if (!ok) return;
    try {
      await AriAskService.clearChat();
      if (!mounted) return;
      setState(() {
        _msgs.clear();
        _older = false;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  // 사람에게 보이는 날짜 줄 — 서버 created_at(UTC ISO)을 폰 시간으로
  static DateTime? _at(Map m) => DateTime.tryParse('${m['created_at'] ?? ''}')?.toLocal();
  static String _day(DateTime d) =>
      '${d.month}월 ${d.day}일 (${const ['월', '화', '수', '목', '금', '토', '일'][d.weekday - 1]})';
  static String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Future<void> _aiSetting() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => const AppSheetFrame(title: '외부 AI 사용', subtitle: '끄면 아리·답장 추천·번역 같은 AI 기능만 멈춰요', body: AiConsentRow()),
  );

  Future<void> _memory() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => const AppSheetFrame(
          title: '아리가 기억하는 것',
          subtitle: '아리는 이 메모를 보고 답해요. 틀린 건 지우면 바로 잊어요',
          body: _AriMemoryList(),
        ),
  );

  Widget _intro() {
    final items =
        widget.worker
            ? const [
              (Icons.search_rounded, '내 근무·시간·지원을 찾아 답해요'),
              (Icons.balance_rounded, '노무 질문은 참고로만 답해요 (정확한 건 1350)'),
              (Icons.chat_bubble_outline_rounded, '사장님께 할 말은 채팅에서 직접 해요'),
            ]
            : const [
              (Icons.search_rounded, '근무·출퇴근·지원자 기록을 찾아 답해요'),
              (Icons.edit_note_rounded, '근무 넣기·대타 묻기·공고는 초안을 만들어요'),
              (Icons.back_hand_outlined, '사람에게 보내는 건 사장님이 직접 눌러야 해요'),
            ];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryMid, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Iljui(size: 30, mood: IljuiMood.happy),
              const SizedBox(width: 8),
              Expanded(
                child: Text('아리는 알바일주의 AI 비서예요', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final (icon, text) in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(icon, size: 17, color: AppColors.primary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text, style: AppTextStyles.body2.copyWith(color: AppColors.textBody))),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Text('대화는 90일 동안 남아요 · 마이 > 외부 AI 사용(아리)에서 끌 수 있어요', style: AppTextStyles.caption),
        ],
      ),
    );
  }

  Widget _dayLine(DateTime d) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: const Color(0xFFE4E7EB), borderRadius: BorderRadius.circular(10)),
      child: Text(_day(d), style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
    ),
  );

  Widget _bubble(Map<String, dynamic> m) {
    if (m['role'] == 'me') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Text('${m['text']}', style: AppTextStyles.body1.copyWith(color: Colors.white, height: 1.45)),
        ),
      );
    }
    final cards = ((m['cards'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final at = _at(m);
    final first = m['source'] != null && m['source'] != 'ask'; // 아리가 먼저 보낸 것(아침·저녁 정리, 빠진 퇴근 등)
    final basis = '${m['basis'] ?? ''}';
    final detail = '${m['detail'] ?? ''}';
    final steps = ((m['steps'] as List?) ?? const []).map((e) => '$e').toList(); // 아리가 이어 한 단계(12-09 에이전트)
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AriRow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (first)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '아리가 먼저 알려요${at != null ? ' · ${_hm(at)}' : ''}',
                      style: AppTextStyles.captionBold.copyWith(color: AppColors.primaryDark),
                    ),
                  ),
                Text(
                  '${m['text']}',
                  style: AppTextStyles.body1.copyWith(
                    color: m['local'] == true ? AppColors.error : AppColors.textPrimary,
                    height: 1.5,
                  ),
                ),
                if (detail.isNotEmpty) _AriDetail(detail),
                if (basis.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.fact_check_outlined, size: 13, color: AppColors.textTertiary),
                        const SizedBox(width: 4),
                        Flexible(child: Text(basis, style: AppTextStyles.caption)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (steps.length >= 2) _AriSteps(steps),
          for (final m in steps.where((x) => x.startsWith('기억함 — ')))
            Padding(
              padding: const EdgeInsets.only(left: 38, top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: _memory,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0xFFE8F7EF), borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      '기억했어요 · ${m.substring('기억함 — '.length)} ›',
                      style: AppTextStyles.captionBold.copyWith(color: const Color(0xFF0E8A4F), fontSize: 12.5),
                    ),
                  ),
                ),
              ),
            ),
          if (cards.isNotEmpty) const SizedBox(height: 8),
          for (final c in cards)
            Padding(
              padding: const EdgeInsets.only(left: 38),
              child:
                  c['plans'] is List
                      ? _AriPlans(c, onOpen: _open)
                      : AriConfirmCard(
                        key: ValueKey('${m['id']}_${c['id']}'),
                        card: c,
                        onOpen: _open,
                        onState:
                            m['id'] == null
                                ? null
                                : (s) {
                                  c['state'] = s; // 위로 올렸다 내려와도 그대로
                                  AriAskService.cardState(m['id'], c['id'], s).catchError((_) {});
                                },
                      ),
            ),
        ],
      ),
    );
  }

  Widget _usageLine(Map<String, dynamic> n) {
    final route = n['route'] as String?;
    return InkWell(
      onTap: route == null ? null : () => _open(route, (n['args'] as Map?)?.cast<String, dynamic>() ?? const {}),
      child: Container(
        width: double.infinity,
        color: AppColors.primaryLight,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          '${n['text']}${route == null ? '' : ' ›'}',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, fontSize: 12.5),
        ),
      ),
    );
  }

  Widget _chip(String label, String ask) => Padding(
    padding: const EdgeInsets.only(right: 6, bottom: 6),
    child: ActionChip(
      label: Text(label, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
      backgroundColor: AppColors.bgCard,
      shape: const StadiumBorder(side: BorderSide(color: AppColors.border)),
      onPressed: _busy ? null : () => _send(ask),
    ),
  );

  PreferredSizeWidget _head() => AppBar(
    backgroundColor: AppColors.bgCard,
    surfaceTintColor: Colors.transparent,
    titleSpacing: 0,
    shape: const Border(bottom: BorderSide(color: AppColors.borderSub)),
    title: Row(
      children: [
        const Iljui(size: 36, mood: IljuiMood.happy),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(children: [Text('아리', style: AppTextStyles.h3), SizedBox(width: 6), _AiBadge(label: 'AI 비서')]),
              Text(
                widget.worker ? '내 근무 기록으로만 답해요' : '내 가게 기록으로만 답해요 · 보내기는 직접 눌러요',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
    actions: [
      PopupMenuButton<String>(
        tooltip: '더 보기',
        icon: const Icon(Icons.more_horiz_rounded, color: AppColors.textSecondary),
        onSelected:
            (v) =>
                v == 'clear'
                    ? _clear()
                    : v == 'memory'
                    ? _memory()
                    : _aiSetting(),
        itemBuilder:
            (_) => [
              const PopupMenuItem(value: 'memory', child: Text('아리가 기억하는 것')),
              const PopupMenuItem(value: 'ai', child: Text('외부 AI 사용 설정')),
              PopupMenuItem(
                value: 'clear',
                enabled: _msgs.isNotEmpty,
                child: const Text('대화 지우기', style: TextStyle(color: AppColors.error)),
              ),
            ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final empty = !_loading && _msgs.isEmpty;
    final intro = !_older; // 맨 처음까지 다 불러왔으면 맨 위에 소개 카드
    final n = _msgs.length + (_busy ? 1 : 0) + (intro ? 1 : 0);
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: _head(),
      body: Column(
        children: [
          Expanded(
            child:
                _loading
                    ? const Center(child: Iljui(size: 48, mood: IljuiMood.normal, animate: true))
                    : empty
                    ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                      children: [
                        _intro(),
                        Text('이렇게 물어보세요', style: AppTextStyles.captionBold.copyWith(color: AppColors.textSecondary)),
                        const SizedBox(height: 8),
                        Wrap(children: [for (final (label, ask) in _chips) _chip(label, ask)]),
                      ],
                    )
                    : ListView.builder(
                      controller: _scroll,
                      reverse: true, // 새 말이 아래, 위로 올리면 지난 대화
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      itemCount: n,
                      itemBuilder: (_, i) {
                        if (_busy && i == 0) {
                          // 기다리는 동안은 돌아가는 표시만(12-09 대표)
                          return const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: _AriRow(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.primary),
                              ),
                            ),
                          );
                        }
                        final k = _msgs.length - 1 - (i - (_busy ? 1 : 0)); // 오래된 것부터 센 자리
                        if (k < 0) return _intro();
                        final m = _msgs[k], d = _at(m), prev = k > 0 ? _at(_msgs[k - 1]) : null;
                        final newDay =
                            d != null &&
                            (prev == null || prev.year != d.year || prev.month != d.month || prev.day != d.day);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [if (newDay) _dayLine(d), _bubble(m)],
                        );
                      },
                    ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: AppColors.bgCard,
              border: Border(top: BorderSide(color: AppColors.borderSub)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_usageNote != null) _usageLine(_usageNote!),
                  if (!empty)
                    SizedBox(
                      height: 46,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        children: [for (final (label, ask) in _chips) _chip(label, ask)],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _ctrl,
                            maxLength: 300,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: _send,
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: '아리에게 말하기 (키보드 마이크도 돼요)',
                              hintStyle: AppTextStyles.body2.copyWith(color: AppColors.textTertiary),
                              filled: true,
                              fillColor: AppColors.bgPage,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Semantics(
                          button: true,
                          label: '보내기',
                          child: GestureDetector(
                            onTap: _busy ? null : () => _send(_ctrl.text),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: _busy ? AppColors.textDisabled : AppColors.primary,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 22),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 아리 말풍선 한 줄 — 왼쪽 얼굴 + 흰 풍선
class _AriRow extends StatelessWidget {
  final Widget child;
  const _AriRow({required this.child});

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(padding: EdgeInsets.only(top: 2), child: Iljui(size: 30, mood: IljuiMood.normal)),
      const SizedBox(width: 8),
      Flexible(
        child: Container(
          margin: const EdgeInsets.only(right: 32),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: const BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(16),
            ),
          ),
          child: child,
        ),
      ),
    ],
  );
}

/// 아리가 본 기록 목록(도구가 만든 줄) — 답 아래 '자세히 보기'로 접어 둔다
class _AriDetail extends StatefulWidget {
  final String text;
  const _AriDetail(this.text);

  @override
  State<_AriDetail> createState() => _AriDetailState();
}

class _AriDetailState extends State<_AriDetail> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      GestureDetector(
        onTap: () => setState(() => _open = !_open),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_open ? '접기' : '자세히 보기', style: AppTextStyles.body2.copyWith(color: AppColors.primary)),
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.primary),
            ],
          ),
        ),
      ),
      if (_open)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(10)),
          child: Text(widget.text, style: AppTextStyles.body2.copyWith(color: AppColors.textBody, height: 1.5)),
        ),
    ],
  );
}

/// 아리가 이어 한 단계(12-09 에이전트) — 말풍선 아래 점선 상자, 접어 두고 누르면 펼침
class _AriSteps extends StatefulWidget {
  final List<String> steps;
  const _AriSteps(this.steps);

  @override
  State<_AriSteps> createState() => _AriStepsState();
}

class _AriStepsState extends State<_AriSteps> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 38, top: 6, right: 32),
    child: GestureDetector(
      onTap: () => setState(() => _open = !_open),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.bgCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primaryMid),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '아리가 한 단계 ${widget.steps.length}개',
                    style: AppTextStyles.captionBold.copyWith(color: AppColors.primaryDark, fontSize: 12),
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 16,
                  color: AppColors.primaryDark,
                ),
              ],
            ),
            if (_open)
              for (final s in widget.steps)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('✓ $s', style: AppTextStyles.body2.copyWith(color: AppColors.textBody, fontSize: 13)),
                ),
          ],
        ),
      ),
    ),
  );
}

/// '아리가 기억하는 것' 목록 — 말한 것 / 기록에서 알아낸 것, ✕로 잊기
class _AriMemoryList extends StatefulWidget {
  const _AriMemoryList();

  @override
  State<_AriMemoryList> createState() => _AriMemoryListState();
}

class _AriMemoryListState extends State<_AriMemoryList> {
  List<Map<String, dynamic>>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    AriAskService.memory().then(
      (v) => mounted ? setState(() => _items = v) : null,
      onError: (e) => mounted ? setState(() => _error = '$e') : null,
    );
  }

  Future<void> _forget(Map<String, dynamic> m) async {
    setState(() => _items!.remove(m));
    try {
      await AriAskService.forget(m['id']);
    } catch (_) {}
  }

  Widget _group(String title, List<Map<String, dynamic>> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(title, style: AppTextStyles.captionBold.copyWith(color: AppColors.textSecondary, fontSize: 12.5)),
      ),
      for (final m in list)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          decoration: BoxDecoration(color: AppColors.bgPage, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(child: Text('${m['text']}', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary))),
              if (m['source'] != null && m['kind'] == 'learned') Text('${m['source']}', style: AppTextStyles.caption),
              IconButton(
                tooltip: '잊기',
                icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textTertiary),
                onPressed: () => _forget(m),
              ),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error));
    if (_items == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final said = _items!.where((m) => m['kind'] == 'said').toList();
    final learned = _items!.where((m) => m['kind'] == 'learned').toList();
    if (said.isEmpty && learned.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          '아직 기억하는 게 없어요. "앞으로 대타는 다은님 먼저 물어봐 줘"처럼 말하면 기억해요.',
          style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (said.isNotEmpty) _group('말해 주신 것', said),
        if (learned.isNotEmpty) _group('기록에서 아리가 알아낸 것', learned),
      ],
    );
  }
}

/// 아리를 다 썼을 때 구독 비교(12-09 토큰식) — 서버 카드 plans: [[이름, 크게, 작게], ...], highlight
class _AriPlans extends StatelessWidget {
  final Map<String, dynamic> card;
  final void Function(String route, Map<String, dynamic> args) onOpen;
  const _AriPlans(this.card, {required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final plans = (card['plans'] as List).whereType<List>().toList();
    final hi = card['highlight'] is int ? card['highlight'] as int : -1;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${card['title'] ?? ''}', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < plans.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    decoration: BoxDecoration(
                      color: i == hi ? AppColors.primaryLight : null,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: i == hi ? AppColors.primary : AppColors.border, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        Text('${plans[i][0]}', textAlign: TextAlign.center, style: AppTextStyles.caption),
                        const SizedBox(height: 2),
                        Text('${plans[i][1]}', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w800)),
                        if (plans[i].length > 2)
                          Text(
                            '${plans[i][2]}',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.caption.copyWith(fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          AppPressScale(
            child: GestureDetector(
              onTap: () => onOpen('${card['route']}', (card['args'] as Map?)?.cast<String, dynamic>() ?? const {}),
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  '${card['button'] ?? '구독 보기'}',
                  style: AppTextStyles.body1.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          if (card['foot'] != null) ...[
            const SizedBox(height: 8),
            Text('${card['foot']}', textAlign: TextAlign.center, style: AppTextStyles.caption),
          ],
        ],
      ),
    );
  }
}
