import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/client_screen/applicant_management_screen.dart' show openApplicantsForJob;
import '../screens/client_screen/instant_pass_flow.dart';

import '../../config/app_theme.dart';
import '../../main.dart' show openChatRoomById;
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_ask_service.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/job_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../../widget/ari_confirm_card.dart';
import '../screens/client_screen/client_main_screen.dart';
import '../screens/plan_hub_screen.dart';
import '../screens/worker_screen/home_screen.dart';
import '../screens/worker_screen/job_detail_screen.dart';
import '../screens/worker_screen/labor_consult_screen.dart';
import 'ari_guide.dart';

/// 아리에게 부탁하기 — 채팅 화면의 '아리' 탭(옛 '긴급' 자리)으로 들어온다(12-11 대표).
/// 떠 있는 버튼·아리 상자는 없앴다. 챙길 일은 채팅 탭 빨간 숫자 + 떠 있는 아리 말풍선([AriFloat]). 켜짐은 서버가 정한다([AriAskService.enabled]).

/// 아리 대화방을 연다(12-08 대표 "대화방으로 키우긴 해야지") — 입력칸·떠 있는 아리 버튼·아리 한 줄이 모두 같은 방으로.
/// 카드로 화면 열기를 고르면 방을 닫고 그 화면으로 간다([onOpen]이 먼저 처리할 수 있다).
Future<void> showAriAskSheet(
  BuildContext context, {
  bool worker = false,
  String? first,
  bool Function(String route, Map<String, dynamic> args)? onOpen,
  bool half = false, // 떠 있는 아리에서 — 지금 화면 위로 반쯤(12-13)
}) async {
  if (!await ensureAiConsent(context) || !context.mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
  final nav = Navigator.of(context);
  var picked =
      half
          ? await showModalBottomSheet<(String, Map<String, dynamic>)>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: Colors.transparent,
            builder:
                (_) => FractionallySizedBox(
                  heightFactor: 0.78,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
                    child: AriChatScreen(worker: worker, first: first, half: true),
                  ),
                ),
          )
          : null;
  if (!half || picked?.$1 == 'full') {
    picked = await nav.push<(String, Map<String, dynamic>)>(
      _AriTalkRoute(builder: (_) => AriChatScreen(worker: worker, first: half ? null : first)),
    );
  }
  AriAskService.loadTodos(force: true); // 방금 처리한 일이 숫자에서 빠지게
  if (picked == null || !context.mounted) return;
  if (picked.$1 == 'guide') {
    return AriGuide.start(
      nav,
      picked.$2,
      open: (route) {
        if (onOpen?.call(route, const {}) != true && nav.mounted) ariOpenRoute(nav.context, route, const {});
      },
    );
  }
  if (onOpen?.call(picked.$1, picked.$2) == true) return;
  ariOpenRoute(context, picked.$1, picked.$2, worker: worker);
}

/// 대화 화면 — 아리가 화면에서 같이 하러 갈 때는 옆이 아니라 아래로 내려간다
class _AriTalkRoute<T> extends MaterialPageRoute<T> {
  _AriTalkRoute({required super.builder});
  bool down = false;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> a, Animation<double> b, Widget child) =>
      down
          ? SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeIn)),
            child: child,
          )
          : super.buildTransitions(context, a, b, child);
}

class _AiBadge extends StatelessWidget {
  const _AiBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(6)),
    child: Text('AI', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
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
      // 공고가 마감·삭제됐거나 네트워크가 끊겨도 누른 뒤 아무 일 없이 끝나지 않게 알린다
      Object? err;
      dynamic job;
      try {
        job = await JobService.fetchJobByIdWithToken(id, await AuthenticatedHttpClient.accessToken());
      } catch (e) {
        err = e;
      }
      if (!nav.mounted) return;
      if (job != null) {
        if (!worker && args['exposure'] == true) {
          final owner = (await SharedPreferences.getInstance()).getInt('userId');
          if (!context.mounted || owner == null || owner <= 0) return;
          await runInstantPass(context, job, source: 'ari_job_help', expectedOwner: owner);
          return;
        }
        nav.push(MaterialPageRoute(builder: (_) => JobDetailScreen(job: job, source: 'ari')));
      } else {
        ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(
          SnackBar(content: Text(err == null ? '이 공고를 열 수 없어요. 마감됐거나 내려갔을 수 있어요.' : '공고를 불러오지 못했어요. 잠시 뒤 다시 눌러 주세요.')),
        );
      }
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
    final jobId = int.tryParse('${args['job_id']}');
    if (jobId != null && jobId > 0) openApplicantsForJob.value = jobId;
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
  } else if (route == 'chat_room') {
    // 그 지원자 채팅방 — 근무 카드의 [계약서 보내기]·서명이 거기 있다(12-24 #2122 첫 서명 전 계약 변경)
    final roomId = int.tryParse('${args['roomId'] ?? args['chatRoomId'] ?? ''}');
    if (roomId != null) openChatRoomById(roomId, workReview: args['workReview'] == true, propose: args['propose'] == true);
  } else if (route == 'labor_consult') {
    nav.push(MaterialPageRoute(builder: (_) => const LaborConsultScreen()));
  }
}

/// 아리 대화 하나하나 — [+ 새 대화](source 'new')로 시작했거나 6시간 넘게 쉬었으면 새 대화로 나눈다(12-11)
List<List<Map<String, dynamic>>> ariTalks(List<Map<String, dynamic>> msgs) {
  final out = <List<Map<String, dynamic>>>[];
  DateTime? last;
  for (final m in msgs) {
    final at = DateTime.tryParse('${m['created_at'] ?? ''}');
    final gap = at != null && last != null && at.difference(last) > const Duration(hours: 6);
    if (out.isEmpty || m['source'] == 'new' || gap) out.add([]);
    out.last.add(m);
    last = at ?? last;
  }
  return out;
}

/// 글 속 **굵게**만 살린다
TextSpan ariSpan(String text, TextStyle style) => TextSpan(
  style: style,
  children: [
    for (final (i, part) in text.split('**').indexed)
      TextSpan(text: part, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
  ],
);

/// 아리 대화(12-11 대표 "지피티·클로드처럼") — 흰 바탕 한 화면. 아리 글은 말풍선 없이, 내 글만 회색 알약.
/// 지난 대화는 서버에 90일 남고 ☰에서 골라 본다. 아리가 먼저 챙길 일은 빈 대화의 첫마디로 말한다.
class AriChatScreen extends StatefulWidget {
  final bool worker;
  final String? first;
  final bool half; // 반쯤 올라온 대화 — 위에 손잡이와 [크게 보기]
  const AriChatScreen({super.key, this.worker = false, this.first, this.half = false});

  @override
  State<AriChatScreen> createState() => _AriChatScreenState();
}

class _AriChatScreenState extends State<AriChatScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _msgs = <Map<String, dynamic>>[]; // 오래된 것부터
  bool _loading = true, _busy = false, _older = true, _loadingOlder = false;
  bool _workLookup = false;
  bool _fresh = false; // 다음 말부터 새 대화
  int? _picked; // ☰에서 고른 지난 대화(끝에서부터 몇 번째). null = 지금 대화
  int _turn = 0; // [멈추기]를 누르면 올라가고, 늦게 온 답은 버린다
  Map<String, dynamic>? _typing; // 지금 한 글자씩 나오는 답
  Map<String, dynamic>? _guide; // 답이 다 나오면 화면으로 내려가 같이 할 일(출퇴근 적기)
  Map<String, dynamic>? _usageNote; // 거의 다 썼을 때 한 줄(12-09 토큰식 — 숫자 없이, 문구는 서버가)
  final _asked = <String>{};
  late List<Map<String, dynamic>> _todos = const [];

  static const _wait = Duration(hours: 6);

  List<String> get _starters =>
      widget.worker ? const ['이번 주말 근처 일자리 찾아 줘', '다음 근무 언제야?', '이번 달 몇 시간 일했어?'] : ['오늘·내일 출근 확인', if (_workLookup) '근무 제안할 대화 보기', '오늘 답장할 지원자 있어?', '주말 알바 공고 같이 쓰자'];

  /// 입력칸 위 추천 말 — 아리가 챙길 일 먼저, 빈 대화면 자주 하는 말도
  List<String> get _chips {
    final todo = [for (final t in _todos) '${t['ask']}'];
    final shown = _shown;
    final said = {for (final m in shown) if (m['role'] == 'me') '${m['text']}'};
    final items = {...todo, if (shown.isEmpty) ..._starters};
    final chips = items.where((c) => !_asked.contains(c) && !said.contains(c) &&
        (c != '근무 제안할 대화 보기' || _workLookup)).take(5).toList();
    if (shown.isNotEmpty && _workLookup && chips.isEmpty) {
      final cards = (shown.last['cards'] as List?) ?? const [];
      if (!cards.whereType<Map>().any((c) => c['route'] == 'work_lookup')) {
        return const ['근무 제안할 대화 보기', '오늘·내일 출근 확인'];
      }
    }
    return chips;
  }

  List<Map<String, dynamic>> get _shown {
    if (_fresh && _picked == null) return const [];
    final talks = ariTalks(_msgs);
    if (talks.isEmpty) return const [];
    return talks[(talks.length - 1 - (_picked ?? 0)).clamp(0, talks.length - 1)];
  }

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('ari_chat');
    _todos = AriAskService.todos;
    AriAskService.seeTodos();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await AriAskService.chat(onWorkLookup: (v) => _workLookup = v && !widget.worker);
      if (!mounted) return;
      final last = m.isEmpty ? null : _at(m.last);
      setState(() {
        _msgs
          ..clear()
          ..addAll(m);
        _older = m.length >= 30;
        _loading = false;
        _fresh = last == null || DateTime.now().difference(last) > _wait;
      });
      _toEnd(jump: true);
    } catch (_) {
      if (mounted) setState(() => (_loading = false, _older = false, _fresh = true));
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
      if (mounted) setState(() => _older = false);
    } finally {
      _loadingOlder = false;
    }
  }

  void _newTalk() => setState(() {
    _toolsOpen = false;
    _ctrl.clear();
    _picked = null;
    _fresh = true;
    _usageNote = null;
  });

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.length < 2 || _busy || _typing != null) return;
    // 지난 대화를 보다 말을 걸면 지금 대화로 이어진다
    final fresh = _fresh, turn = ++_turn;
    final lookup = _workLookup && AriAskService.workQueries.contains(text);
    final mine = <String, dynamic>{'role': 'me', 'text': text, 'source': fresh ? 'new' : 'ask'};
    setState(() {
      _picked = null;
      _fresh = false;
      _asked.add(text);
      _toolsOpen = false;
      _msgs.add(mine);
      _busy = true;
      if (!lookup || _ctrl.text.trim() == text) _ctrl.clear();
    });
    _focus.unfocus(); // 답이 잘 보이게 자판을 내린다
    _toEnd();
    try {
      final r = await AriAskService.ask(text, fresh: fresh, workLookup: lookup);
      if (!mounted || turn != _turn) return;
      final saved =
          ((r['messages'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      final answer = saved.where((m) => m['role'] != 'me').lastOrNull ??
          <String, dynamic>{'role': 'ari', 'text': '${r['answer'] ?? ''}', 'cards': r['cards'] ?? const []};
      setState(() {
        _usageNote = (r['usage_note'] as Map?)?.cast<String, dynamic>();
        final me = saved.where((m) => m['role'] == 'me').firstOrNull;
        if (me != null) _msgs[_msgs.indexOf(mine)] = me;
        _msgs.add(answer);
        if (!MediaQuery.of(context).disableAnimations) _typing = answer;
        _guide = [
          for (final c in (answer['cards'] as List?) ?? const [])
            if (c is Map && c['guide'] is Map && c['state'] == null)
              {...(c['guide'] as Map).cast<String, dynamic>(), 'msg': answer['id'], 'card': c['id']},
        ].firstOrNull;
      });
      if (_typing == null) _goGuide();
    } catch (e) {
      if (mounted && turn == _turn) setState(() => _msgs.add({'role': 'ari', 'text': lookup ? '최신 근무를 확인하지 못했어요. 잠시 후 다시 확인해 주세요.' : '$e', 'local': true}));
    } finally {
      if (mounted && turn == _turn) {
        setState(() => _busy = false);
        _followReply();
      }
    }
  }

  /// 답을 읽을 틈(긴 답은 4초까지)을 주고 채팅이 내려간다. 그사이 화면을 만지거나 다른 말을 하면 안 간다 — 그땐 카드 버튼으로
  Future<void> _goGuide() async {
    final g = _guide, turn = _turn;
    if (g == null) return;
    await Future<void>.delayed(Duration(milliseconds: ('${_msgs.last['text']}'.length * 25).clamp(1500, 4000)));
    if (!mounted || turn != _turn || !identical(g, _guide) || _ctrl.text.isNotEmpty) return;
    final r = ModalRoute.of(context);
    if (r == null || !r.isCurrent || r.willHandlePopInternally) return; // 다른 시트·☰를 보는 중
    _open('guide', g);
  }

  void _stop() => setState(() {
    _guide = null;
    if (_busy) _turn++;
    _busy = false;
    _typing = null;
  });

  // 앞 내용을 읽으러 올라간 동안에는 스크롤 위치를 유지한다.
  void _followReply() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 90) _toEnd();
  }

  void _toEnd({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    jump ? _scroll.jumpTo(end) : _scroll.animateTo(end, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  });

  void _open(String route, Map<String, dynamic> args) {
    final r = ModalRoute.of(context);
    if (route == 'guide' && r is _AriTalkRoute) r.down = true;
    Navigator.pop(context, (route, args));
  }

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
      _newTalk();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  // 사람에게 보이는 시각 — 서버 created_at(UTC ISO)을 폰 시간으로
  static DateTime? _at(Map m) => DateTime.tryParse('${m['created_at'] ?? ''}')?.toLocal();
  static String _when(DateTime d) {
    final now = DateTime.now(), days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final day = days == 0 ? '오늘' : days == 1 ? '어제' : '${d.month}월 ${d.day}일';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$day ${d.hour < 12 ? '오전' : '오후'} $h:${d.minute.toString().padLeft(2, '0')}';
  }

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

  bool _toolsOpen = false;

  void _menu() {
    _focus.unfocus();
    setState(() => _toolsOpen = !_toolsOpen);
  }

  void _pickTool(String pick) {
    setState(() => _toolsOpen = false);
    final value = (_ctrl.text.isEmpty ? pick : '${_ctrl.text} $pick').characters.take(300).toString();
    _ctrl.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    _focus.requestFocus();
  }
  static const _big = AppFontSize.title;
  static final _say = AppTextStyles.body1.copyWith(fontSize: _big, height: 1.65, letterSpacing: -0.3);

  Widget _time(DateTime d) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 12),
    child: Text(_when(d), textAlign: TextAlign.center, style: AppTextStyles.body2),
  );

  Widget _mine(Map<String, dynamic> m) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(top: 14, bottom: 18, left: 56),
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
      decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(22)),
      child: Text('${m['text']}', style: _say.copyWith(height: 1.5)),
    ),
  );

  Widget _answer(Map<String, dynamic> m, {required bool last}) {
    final cards = ((m['cards'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final at = _at(m);
    final mine = const {null, 'ask', 'new', 'review'}.contains(m['source']); // 물어서 한 답. 아니면 아리가 먼저 한 말
    final detail = '${m['detail'] ?? ''}', basis = '${m['basis'] ?? ''}';
    final steps = ((m['steps'] as List?) ?? const []).map((e) => '$e').toList(); // 아리가 이어 한 단계(12-09 에이전트)
    final typing = identical(m, _typing);
    final style = _say.copyWith(color: m['local'] == true ? AppColors.textSecondary : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!mine && at != null) _time(at),
        if (steps.isNotEmpty) _AriSteps(steps),
        _AriText('${m['text']}', style: style, typing: typing, onDone: () {
          if (!typing) return;
          setState(() => _typing = null);
          _followReply();
          _goGuide();
        }),
        if (!typing) ...[
          if (detail.isNotEmpty) _AriDetail(detail),
          if (basis.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(basis, style: AppTextStyles.caption.copyWith(fontSize: AppFontSize.meta)),
            ),
          for (final s in steps.where((x) => x.startsWith('기억함 — ')))
            Align(
              alignment: Alignment.centerLeft,
              child: AppTextLink('기억했어요 · ${s.substring('기억함 — '.length)} ›', gray: true, onPressed: _memory),
            ),
          for (final c in cards)
            if (c['route'] == 'work_lookup') ...[
              if (_workLookup && AriAskService.workQueries.contains(c['ask']))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: _busy ? null : () => _send(c['ask'] as String), child: Text('${c['button']}')),
                ),
            ] else
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child:
                  c['plans'] is List
                      ? _AriPlans(c, onOpen: _open)
                      : AriConfirmCard(
                        key: ValueKey('${m['id']}_${c['id']}'),
                        card: c,
                        onOpen: (r, a) => _open(r, r == 'guide' ? {...a, 'msg': m['id'], 'card': c['id']} : a),
                        onState:
                            m['id'] == null
                                ? null
                                : (s) {
                                  c['state'] = s; // 위로 올렸다 내려와도 그대로
                                  AriAskService.cardState(m['id'], c['id'], s).catchError((_) {});
                                },
                      ),
            ),
          if (last && m['local'] != true) _AriFeedback('${m['text']}', key: ValueKey('fb_${m['id']}')),
        ],
        const SizedBox(height: 10),
      ],
    );
  }

  /// 빈 대화의 첫 화면 — 챙길 일이 있으면 아리가 먼저 말하고, 없으면 인사
  Widget _hello() {
    if (_todos.isEmpty) {
      final compact = MediaQuery.viewInsetsOf(context).bottom > 0 || _toolsOpen;
      return CustomScrollView(
        slivers: [
          SliverFillRemaining(hasScrollBody: false, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(children: [
              const Spacer(),
              if (!compact) const Iljui(size: 54, mood: IljuiMood.happy),
              const SizedBox(height: 12),
              Text('오늘은 뭘 도와드릴까요?', textAlign: TextAlign.center, style: AppTextStyles.h3),
              const SizedBox(height: 8),
              Text(widget.worker ? '일자리부터 출퇴근까지, 편하게 물어보세요.' : '가게 일, 편하게 물어보세요.', textAlign: TextAlign.center, style: AppTextStyles.body2),
              const Spacer(),
              if (!compact)
                for (final q in _chips.take(3))
                  InkWell(onTap: () => _send(q), child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderSub))),
                    child: Row(children: [
                      Expanded(child: Text(q, style: AppTextStyles.body1)),
                      const Icon(Icons.north_east_rounded, size: 18, color: AppColors.textSecondary),
                    ]),
                  )),
              const SizedBox(height: 12),
            ]),
          )),
        ],
      );
    }
    final hi = widget.worker ? '' : '사장님, ';
    final text =
        _todos.length == 1
            ? '$hi${_todos.first['text']}\n\n제가 도와드릴까요?'
            : '$hi지금 챙기면 좋을 일이 ${_todos.length}가지 있어요.\n\n${[for (final (i, t) in _todos.indexed) '${i + 1}. ${t['text']}'].join('\n')}\n\n어떤 것부터 할까요?';
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
      children: [_time(DateTime.now()), _AriText(text, style: _say), const SizedBox(height: 12), const Align(alignment: Alignment.centerLeft, child: _Face())],
    );
  }

  Widget _talk(List<Map<String, dynamic>> msgs) {
    final at = _at(msgs.first);
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (at != null && const {null, 'ask', 'new'}.contains(msgs.first['source'])) _time(at),
          for (final m in msgs)
            if (m['role'] == 'me') _mine(m) else _answer(m, last: identical(m, msgs.last)),
          if (_busy) const Row(children: [_Face(run: true), SizedBox(width: 8), Expanded(child: _Thinking())]),
        ],
      ),
    );
  }
  Widget _usageLine(Map<String, dynamic> n) {
    final route = n['route'] as String?;
    return InkWell(
      onTap: route == null ? null : () => _open(route, (n['args'] as Map?)?.cast<String, dynamic>() ?? const {}),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        child: Text('${n['text']}${route == null ? '' : ' ›'}', style: AppTextStyles.body2),
      ),
    );
  }

  Widget _drawer() {
    final talks = ariTalks(_msgs);
    String title(List<Map<String, dynamic>> t) =>
        '${(t.where((m) => m['role'] == 'me').firstOrNull ?? t.first)['text']}'.replaceAll('\n', ' ');
    Widget item(String label, VoidCallback onTap, {IconData? icon, String? sub, bool on = false, Color? color}) => ListTile(
      dense: true,
      minVerticalPadding: 12,
      selected: on,
      selectedTileColor: AppColors.bgMuted,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      leading: icon == null ? null : Icon(icon, size: 20, color: color ?? AppColors.textPrimary),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(color: color)),
      subtitle: sub == null ? null : Text(sub, style: AppTextStyles.body2),
      onTap: onTap,
    );
    return Drawer(
      backgroundColor: AppColors.bgCard,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Builder(
          builder: (context) {
            void close(VoidCallback then) {
              Scaffold.of(context).closeDrawer();
              then();
            }

            return ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              children: [
                item('새 대화', icon: Icons.add_rounded, () => close(_newTalk)),
                const Divider(height: 17, color: AppColors.borderSub),
                for (final (i, t) in talks.reversed.indexed)
                  item(
                    title(t),
                    sub: _at(t.first) == null ? null : _when(_at(t.first)!),
                    on: (_picked ?? (_fresh ? -1 : 0)) == i,
                    () => close(() {
                      setState(() {
                        _picked = i;
                        if (i == 0) _fresh = false;
                      });
                      _toEnd(jump: true);
                    }),
                  ),
                if (_older && _msgs.isNotEmpty) item('지난 대화 더 보기', icon: Icons.expand_more_rounded, _loadOlder),
                const Divider(height: 17, color: AppColors.borderSub),
                item('아리가 기억하는 것', icon: Icons.bookmark_outline_rounded, () => close(_memory)),
                item('외부 AI 사용 설정', icon: Icons.tune_rounded, () => close(_aiSetting)),
                if (_msgs.isNotEmpty)
                  item('대화 지우기', icon: Icons.delete_outline_rounded, color: AppColors.error, () => close(_clear)),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text('아리는 AI라 틀릴 수 있어요. 사람에게 보내는 건 직접 눌러야 해요. 대화는 90일 동안 남아요.', style: AppTextStyles.body2),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _composer() {
    final running = _busy || _typing != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '시킬 수 있는 일',
            onPressed: _menu,
            icon: Icon(_toolsOpen ? Icons.close_rounded : Icons.add_rounded, color: AppColors.textSecondary),
          ),
          Expanded(child: TextField(
            controller: _ctrl,
            onTap: () { if (_toolsOpen) setState(() => _toolsOpen = false); },
            focusNode: _focus,
            maxLength: 300,
            minLines: 1,
            maxLines: 5,
            textInputAction: TextInputAction.send,
            onSubmitted: _send,
            style: _say.copyWith(height: 1.4),
            decoration: InputDecoration(
              counterText: '',
              hintText: '아리에게 말하기',
              hintStyle: _say.copyWith(height: 1.4, color: AppColors.textTertiary),
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          )),
              ValueListenableBuilder(
                valueListenable: _ctrl,
                builder: (_, v, __) {
                  final ready = running || v.text.trim().length >= 2;
                  return IconButton.filled(
                    tooltip: running ? '멈추기' : '보내기',
                    onPressed: !ready ? null : running ? _stop : () => _send(_ctrl.text),
                    style: IconButton.styleFrom(
                      backgroundColor: running ? AppColors.textPrimary : AppColors.primary,
                      disabledBackgroundColor: AppColors.border,
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white,
                    ),
                    icon: Icon(running ? Icons.stop_rounded : Icons.arrow_upward_rounded, size: 22),
                  );
                },
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final chips = _busy || _typing != null || _toolsOpen || MediaQuery.viewInsetsOf(context).bottom > 0 ||
        (shown.isEmpty && _todos.isEmpty) ? const <String>[] : _chips.take(2).toList();
    return Scaffold(
      backgroundColor: AppColors.bgCard,
      drawer: widget.half ? null : _drawer(),
      appBar: AppBar(
        backgroundColor: AppColors.bgCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: !widget.half,
        leading: widget.half ? IconButton(tooltip: '닫기', icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.textPrimary), onPressed: () => Navigator.pop(context)) : Builder(
          builder: (context) => IconButton(tooltip: '지난 대화', icon: const Icon(Icons.menu_rounded), onPressed: () => Scaffold.of(context).openDrawer()),
        ),
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text('아리', style: AppTextStyles.h3), SizedBox(width: 6), _AiBadge()],
        ),
        actions: [
          if (widget.half)
            TextButton(
              onPressed: () => Navigator.pop(context, ('full', <String, dynamic>{})),
              child: Text('크게 보기', style: AppTextStyles.btnSm.copyWith(color: AppColors.primaryDark)),
            ),
          if (!widget.half) IconButton(tooltip: '새 대화', icon: const Icon(Icons.edit_square), onPressed: _busy || _typing != null ? null : _newTalk),
          if (!widget.half) IconButton(tooltip: '닫기', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.maybePop(context)),
        ],
      ),
      body: Listener(
        onPointerDown: (_) => _guide = null, // 답을 읽는 중 — 채팅을 내리지 않는다
        child: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child:
                  _loading
                      ? const Center(child: Iljui(size: 48, mood: IljuiMood.normal, animate: true))
                      : shown.isEmpty
                      ? _hello()
                      : _talk(shown),
            ),
            if (_usageNote != null) _usageLine(_usageNote!),
            if (!_loading && chips.isNotEmpty)
              SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  itemCount: chips.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder:
                      (_, i) => ActionChip(
                        label: Text(chips[i], style: AppTextStyles.body1),
                        backgroundColor: AppColors.bgCard,
                        shape: const StadiumBorder(side: BorderSide(color: AppColors.border)),
                        onPressed: () => _send(chips[i]),
                      ),
                ),
              ),
            _composer(),
            if (_toolsOpen && MediaQuery.viewInsetsOf(context).bottom == 0)
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.28,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: _AriMenu(worker: widget.worker, onPick: _pickTool),
                ),
              ),
          ],
        ),
      )),
    );
  }
}

/// 아리 글 — [typing]이면 한 글자씩 나온다(길어도 2.5초 안). [멈추기]면 바로 다 보인다
class _AriText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool typing;
  final VoidCallback? onDone;
  const _AriText(this.text, {required this.style, this.typing = false, this.onDone});

  @override
  State<_AriText> createState() => _AriTextState();
}

class _AriTextState extends State<_AriText> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void initState() {
    super.initState();
    if (!widget.typing) return;
    _c =
        AnimationController(vsync: this, duration: Duration(milliseconds: (widget.text.length * 18).clamp(300, 2500)))
          ..addStatusListener((s) {
            if (s == AnimationStatus.completed) widget.onDone?.call();
          })
          ..forward();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!widget.typing || c == null) return Text.rich(ariSpan(widget.text, widget.style));
    return AnimatedBuilder(
      animation: c,
      builder: (_, __) {
        final chars = widget.text.characters;
        return Text.rich(ariSpan(chars.take((chars.length * c.value).ceil()).toString(), widget.style));
      },
    );
  }
}

/// 대화 끝에 붙는 작은 아리 얼굴 — 생각하는 동안 움직인다
class _Face extends StatelessWidget {
  final bool run;
  const _Face({this.run = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 10),
    child: ExcludeSemantics(child: Iljui(size: 34, mood: IljuiMood.happy, animate: run)),
  );
}

/// 답을 기다리는 동안 — 빛이 지나가는 한 줄
class _Thinking extends StatefulWidget {
  const _Thinking();

  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking> with SingleTickerProviderStateMixin {
  static const _words = ['생각하는 중', '기록 보는 중', '답 쓰는 중'];
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  int _i = 0;

  @override
  void initState() {
    super.initState();
    _c
      ..addStatusListener((s) {
        if (s != AnimationStatus.completed || !mounted) return;
        setState(() => _i = (_i + 1).clamp(0, _words.length - 1));
        _c.forward(from: 0);
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(_words[_i], style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        liveRegion: true,
        child: Align(
          alignment: Alignment.centerLeft,
          child:
              MediaQuery.of(context).disableAnimations
                  ? text
                  : AnimatedBuilder(
                    animation: _c,
                    child: text,
                    builder:
                        (_, child) => ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback:
                              (r) => LinearGradient(
                                begin: Alignment(-3 + _c.value * 4, 0),
                                end: Alignment(-1 + _c.value * 4, 0),
                                colors: const [AppColors.textTertiary, AppColors.textPrimary, AppColors.textTertiary],
                              ).createShader(r),
                          child: child,
                        ),
                  ),
        ),
      ),
    );
  }
}

/// 마지막 답 아래 — 복사 · 좋아요 · 별로예요
class _AriFeedback extends StatefulWidget {
  final String text;
  const _AriFeedback(this.text, {super.key});

  @override
  State<_AriFeedback> createState() => _AriFeedbackState();
}

class _AriFeedbackState extends State<_AriFeedback> {
  String? _pick;

  Widget _icon(String tip, IconData icon, VoidCallback onTap, {bool on = false}) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    icon: Icon(icon, size: 18, color: on ? AppColors.primary : AppColors.textTertiary),
  );

  void _rate(String v) {
    setState(() => _pick = v);
    ScreenAnalyticsService.instance.logEvent('ari_feedback', params: {'rating': v});
  }

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(-14, 0),
    child: Row(
      children: [
        _icon('복사', Icons.copy_rounded, () {
          Clipboard.setData(ClipboardData(text: widget.text.replaceAll('**', '')));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('복사했어요')));
        }),
        _icon('좋아요', Icons.thumb_up_outlined, () => _rate('good'), on: _pick == 'good'),
        _icon('별로예요', Icons.thumb_down_outlined, () => _rate('bad'), on: _pick == 'bad'),
      ],
    ),
  );
}

/// [+] 시킬 수 있는 일 — 서버 도구(lib/ariTools.js·ariMoreTools.js)가 알아듣는 말
class _AriMenu extends StatelessWidget {
  final bool worker;
  final ValueChanged<String> onPick;
  const _AriMenu({required this.worker, required this.onPick});

  static const _owner = {
    '지원자·채팅': ['지원자 전화 면접', '지원자 중에 누가 좋아 보여?', '안 읽은 채팅 보여 줘', '떨어진 분들한테 마감됐다고 알려 줘'],
    '공고': ['내일 홀 2명 10시부터 4시까지 구해 줘', '지난번 공고 다시 올려 줘', '공고에 왜 지원이 안 오는지 봐 줘', '전에 일한 분들 또 불러 줘'],
    '근무': ['오늘 출근 확인', '내일 출근 확인', '출근 미응답자 보여 줘', '내일 빈자리에 대신 올 사람 찾아 줘'],
    '출퇴근·급여': ['출퇴근 기록 빠진 거 있어?', '이번 달 급여 보여 줘', '임금명세서 보내 줘', '계약서 안 쓴 사람 있어?'],
  };
  static const _worker = {
    '일 찾기': ['이번 주말 근처 일자리 찾아 줘', '내 지원 어떻게 됐어?'],
    '내 근무': ['다음 근무 언제야?', '출근 찍어 줘', '이번 달 몇 시간 일했어?'],
    '채팅': ['안 읽은 채팅 보여 줘', '사장님한테 10분 늦는다고 말해 줘'],
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final e in (worker ? _worker : _owner).entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(e.key, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
        ),
        for (final t in e.value)
          InkWell(
            onTap: () => onPick(t),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text(t, style: AppTextStyles.body1)),
          ),
      ],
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

/// 아리가 이어 한 단계(12-09 에이전트) — 'N가지를 확인했어요 ›' 접어 두고 누르면 펼침
class _AriSteps extends StatefulWidget {
  final List<String> steps;
  const _AriSteps(this.steps);

  @override
  State<_AriSteps> createState() => _AriStepsState();
}

class _AriStepsState extends State<_AriSteps> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _open = !_open),
    behavior: HitTestBehavior.opaque,
    child: Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.steps.length}가지를 확인했어요', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
              Icon(
                _open ? Icons.expand_less_rounded : Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ],
          ),
          if (_open)
            for (final s in widget.steps)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('· $s', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
              ),
        ],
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
    final at = _items!.indexOf(m);
    setState(() => _items!.remove(m));
    try {
      await AriAskService.forget(m['id']);
    } catch (_) {
      // 지우지 못했는데 지운 것처럼 보이면 아리가 계속 기억한다 — 되돌려 놓고 알린다
      if (!mounted) return;
      setState(() => _items!.insert(at < 0 ? 0 : at, m));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('잊게 하지 못했어요. 다시 눌러 주세요.')));
    }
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
