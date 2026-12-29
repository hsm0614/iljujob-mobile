import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/job_service.dart';
import '../../utils/pay_display.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../chat/chat_room_screen.dart';
import '../chat/work_confirmation_card.dart';
import '../screens/client_screen/applicant_management_screen.dart' show JobApplicantGroup;
import '../screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import 'ari_ask_sheet.dart' show showAriAskSheet;
import 'ari_guide.dart';

// 아리 묶음 2b(#419) 비서다운 채용 — AI 응대 처음 안내 · 지원자 카드 · 나머지 지원자 마감 안내 · 알바생 다른 공고 3개.
// 계약: backend docs/superpowers/plans/2026-12-05-ari-bundle2b-api.md. 사장님 쪽은 시범 가게만(아니면 서버 ARI_OFF → 안 보임).
// 지키는 선: 카드에 순위·점수·정렬 강조 없음(지원 순서 그대로), 탈락 판단 없음.

String _err(Object e) => e.toString().replaceFirst('Exception: ', '');

// ─── 1. AI 응대 처음 안내 ────────────────────────────────────────

const _introSeenKey = 'ari_ai_intro_seen_v1';

/// 시범 가게 사장님이 지원자 화면을 처음 열 때 한 번. 본 적 있음은 기기에 저장. 시범이 아니면(ARI_OFF) 아무것도 안 한다
Future<void> maybeShowAriAiIntro(BuildContext context, int jobId) async {
  if (AriGuide.active) return; // 아리가 안내하는 중에 시트로 덮지 않는다 — 다음에 열 때
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_introSeenKey) == true) return;
  Map<String, dynamic> info;
  try {
    info = await AriService.aiReplyInfo(jobId);
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  await prefs.setBool(_introSeenKey, true);
  if (context.mounted) await showAriAiIntroSheet(context, jobId, info);
}

Future<void> showAriAiIntroSheet(BuildContext context, int jobId, Map<String, dynamic> info) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AriAiIntroSheet(jobId: jobId, info: info),
    );

const _missingNames = {'pay': '급여', 'location': '근무지', 'time': '근무 시간', 'description': '상세 설명 50자'};

class AriAiIntroSheet extends StatefulWidget {
  final int jobId;
  final Map<String, dynamic> info;
  const AriAiIntroSheet({super.key, required this.jobId, required this.info});
  @override
  State<AriAiIntroSheet> createState() => _AriAiIntroSheetState();
}

class _AriAiIntroSheetState extends State<AriAiIntroSheet> {
  late bool _on = widget.info['source'] != 'off';
  bool _busy = false;
  String? _error;

  Future<void> _toggle(bool v) async {
    if (v && (!await ensureAiConsent(context) || !mounted)) return; // 외부 AI 동의(12-08)
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AriService.setAiReply(widget.jobId, v);
      if (mounted) setState(() => _on = v);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final intro = (widget.info['intro'] as Map?) ?? const {};
    final asks = ((widget.info['asks'] as List?) ?? const []).whereType<Map>().toList();
    final missing = ((widget.info['missing'] as List?) ?? const []).map((k) => _missingNames[k] ?? '$k').toList();
    return AppSheetFrame(
      title: '${intro['title'] ?? '아리가 지원자에게 먼저 답해요'}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${intro['body'] ?? ''}', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
          if (asks.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('아리가 묻는 것', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
            for (final a in asks)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('· ${a['label']} — "${a['question']}"', style: AppTextStyles.body2),
              ),
          ],
          const SizedBox(height: 16),
          Text('끄는 법', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${intro['how_to_off'] ?? ''}', style: AppTextStyles.body2),
          const SizedBox(height: 12),
          Text('지원자에게 알리는 말', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${intro['applicant_notice'] ?? ''}', style: AppTextStyles.body2),
          if (_on && missing.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('공고에 ${missing.join('·')}을(를) 채우면 응대를 시작해요.',
                style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ],
          const SizedBox(height: 8),
          // 켜고 끄기는 상자 없이 한 줄(시트 안 상자 덜기)
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.info['free_pilot'] == true ? 'AI 응대 (시범 기간 무료)' : 'AI 응대',
                  style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Switch.adaptive(value: _on, onChanged: _busy ? null : _toggle),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ],
        ],
      ),
      bottom: AppPrimaryButton(label: '알겠어요', onPressed: () => Navigator.pop(context)),
    );
  }
}

// ─── 2. 지원자 카드 ──────────────────────────────────────────────

/// 공고 하나의 지원자 카드(지원 순서 그대로). [채용 제안하기] → 근무 제안 시트, 확정 뒤 마감 안내
class AriApplicantsScreen extends StatefulWidget {
  final JobApplicantGroup group;
  const AriApplicantsScreen({super.key, required this.group});
  @override
  State<AriApplicantsScreen> createState() => _AriApplicantsScreenState();
}

class _AriApplicantsScreenState extends State<AriApplicantsScreen> {
  List<Map<String, dynamic>>? _cards;
  Map<String, dynamic>? _closing;
  String? _error;
  late final AriGuide? _guide = AriGuide.forJob(_jobId); // 아리와 같이 보는 중(12-11)

  int get _jobId => widget.group.jobId;

  @override
  void dispose() {
    _guide?.end();
    super.dispose();
  }

  /// 아리 띠가 새 화면·시트를 덮지 않게 다녀온다
  Future<void> _away(Future<void> Function() go) => _guide?.away(go) ?? go();

  /// 지원한 순서대로 한 분씩. 확인된 사실만 말하고 누가 낫다고 하지 않는다
  void _tour(AriGuide g, List<Map<String, dynamic>> people, int i) {
    if (i >= people.length) return g.end();
    final c = people[i], name = '${c['name'] ?? '지원자'}';
    g.show(
      '$name님 (${i + 1}/${people.length})\n${ariTourFact(c)}',
      spot: 'app_${c['worker_id']}',
      actions: [
        if (c['chat_room_id'] != null)
          (
            '채팅 써 줘',
            () => _away(() async {
              await showAriAskSheet(context, first: "$name님에게 '${widget.group.jobTitle}' 일할 수 있는지 물어보는 채팅 써 줘");
              if (mounted) _load();
            }),
          ),
        (i == people.length - 1 ? '다 봤어요' : '다음 분', () => _tour(g, people, i + 1)),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => maybeShowAriAiIntro(context, _jobId));
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([AriService.applicantCards(_jobId), AriService.closing(_jobId)]);
      if (!mounted) return;
      setState(() {
        _cards = r[0] as List<Map<String, dynamic>>;
        _closing = r[1] as Map<String, dynamic>;
        _error = null;
      });
      final g = _guide;
      if (g == null || !g.going) return; // 안내가 없거나 벌써 시작했다
      final people = [for (final c in _cards!) if (c['status'] == 'waiting' || c['status'] == 'held') c];
      people.isEmpty ? g.quit('지금 답을 기다리는 지원자는 없어요') : _tour(g, people, 0);
    } catch (e) {
      if (!mounted) return;
      if (_guide?.going == true) _guide!.quit('지원자를 못 불러왔어요. 다시 말해 주세요');
      setState(() => _error = _err(e));
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _hire(Map c) async {
    final g = widget.group;
    await _away(() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ProposeWorkConfirmationSheet(
        chatRoomId: (c['chat_room_id'] as num?)?.toInt(),
        jobId: g.jobId,
        workerId: (c['worker_id'] as num).toInt(),
        jobLocation: g.location,
        defaultWage: g.pay,
        payType: g.payType,
        defaultDate: g.startDate,
        defaultEndDate: g.endDate,
        postingDays: g.postingDays,
        workerName: c['worker_name']?.toString(),
        defaultStartTime: g.startTime,
        defaultEndTime: g.endTime,
        weekdays: g.weekdays,
        onPropose: (_) => _snack('보냈어요. 알바생이 [할게요]를 누르면 알려 드려요'),
      ),
    ));
    if (mounted) _load();
  }

  void _chat(Map c) {
    final room = (c['chat_room_id'] as num?)?.toInt();
    if (room == null) return;
    _away(() => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChatRoomScreen(
          chatRoomId: room,
          jobInfo: {
            'id': _jobId,
            'job_id': _jobId,
            'title': widget.group.jobTitle,
            'location_city': widget.group.locationCity,
            'worker_id': c['worker_id'],
            'user_name': c['name'],
            'user_thumbnail_url': c['profile_image_url'],
          },
        ),
      ),
    ).then((_) {
      if (mounted) _load();
    }));
  }

  Future<void> _openClosing() async {
    await _away(() => showAriClosingSheet(context, _jobId, _closing));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    final closing = _closing;
    final recipients = ((closing?['recipients'] as List?) ?? const []).length;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: Text(widget.group.jobTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: _error != null && cards == null
          ? AppEmptyState(icon: Icons.error_outline_rounded, title: '불러오지 못했어요', message: _error!)
          : cards == null
          ? const AppSkeletonList(avatar: true)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                // 같이 볼 때: 아리 띠에 안 가리게 아래를 비우고, 짚을 카드가 다 만들어져 있게
                padding: EdgeInsets.fromLTRB(16, 12, 16, _guide == null ? 24 : 220),
                cacheExtent: _guide == null ? null : 10000,
                children: [
                  if (closing?['ready'] == true && recipients > 0)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('근무가 확정됐어요', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text('아직 기다리는 다른 지원자가 $recipients명 있어요', style: AppTextStyles.body2),
                          Align(
                            alignment: Alignment.centerRight,
                            child: AppTextLink('다른 지원자에게 마감 알리기', onPressed: _openClosing),
                          ),
                        ],
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('지원한 순서대로예요. 확인된 사실만 보여 드려요.', style: AppTextStyles.caption),
                  ),
                  if (cards.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Text('아직 지원자가 없어요', textAlign: TextAlign.center, style: AppTextStyles.body2),
                    ),
                  for (final c in cards)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AriSpot(
                      'app_${c['worker_id']}',
                      child: AriApplicantCard(
                        card: c,
                        onHire: () => _hire(c),
                        onChat: c['chat_room_id'] == null ? null : () => _chat(c),
                      ),
                    )),
                ],
              ),
            ),
    );
  }
}

/// 같이 볼 때 한 줄: 좋은 쪽 사실(서버 reason) → 확인된 사실 두 개 → 없으면 물어보자
String ariTourFact(Map c) {
  final reason = '${c['reason'] ?? ''}'.trim();
  if (reason.isNotEmpty) return reason;
  final f = ariFacts((c['facts'] as Map?) ?? const {}).where((f) => f.value != null).take(2);
  return f.isEmpty ? '아직 확인된 게 없어요. 채팅으로 물어볼까요?' : f.map((x) => '${x.label} ${x.value}').join(' · ');
}

/// 지원자 한 명: 이름·상태 · 확인된 사실 칸만(빈 칸·확인 시각은 안 보임, 12-06 대표) · 추천 이유 있을 때만 · [채팅] · [채용 제안하기]
class AriApplicantCard extends StatelessWidget {
  final Map<String, dynamic> card;
  final VoidCallback? onHire;
  final VoidCallback? onChat;
  const AriApplicantCard({super.key, required this.card, this.onHire, this.onChat});

  @override
  Widget build(BuildContext context) {
    final status = '${card['status'] ?? 'waiting'}';
    final open = status == 'waiting' || status == 'held';
    final tags = [
      if (ariCardStatusLabel[status] case final s?) s,
      if (ariAiStatusLabel[card['ai_status']] case final s?) s,
      if (card['apply_channel'] == 'phone') '전화 지원',
    ];
    final reason = '${card['reason'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${card['name'] ?? '지원자'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              ),
              Text('${ariAsOf(card['applied_at']).replaceFirst(' 확인', '')} 지원', style: AppTextStyles.caption),
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(tags.join(' · '), style: AppTextStyles.captionBold.copyWith(color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 10),
          for (final f in ariFacts((card['facts'] as Map?) ?? const {}).where((f) => f.value != null))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 72, child: Text(f.label, style: AppTextStyles.body2)),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: f.value,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        if (f.masked)
                          const TextSpan(text: '  개인 정보라 가렸어요', style: AppTextStyles.caption),
                      ]),
                      style: AppTextStyles.body2,
                    ),
                  ),
                ],
              ),
            ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '추천 이유 · $reason',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          if (onChat != null) AppTextLink('채팅', onPressed: onChat),
          // 사장님이 할 일은 이것 하나 — 한 줄 통째로
          if (open && onHire != null)
            AppPrimaryButton(height: 44, onPressed: onHire, label: '채용 제안하기'),
        ],
      ),
    );
  }
}

// ─── 3. 나머지 지원자 마감 안내 ──────────────────────────────────

/// 마감 안내 시트 제목 — 모두 대기로 두면 '나머지 0명에게…'가 떴다(12-05 시험)
String ariClosingTitle({required int active, int held = 0, bool retry = false}) {
  if (retry) return '보내지 못한 $active명';
  if (active == 0) return held > 0 ? '보낼 사람이 없어요 (대기 $held명)' : '보낼 사람이 없어요';
  return '다른 지원자 $active명에게 마감 알리기';
}

/// 채용 확정 뒤(수락 알림을 눌렀을 때) — 시범 가게이고 보낼 사람이 있을 때만 시트
Future<void> maybeOfferAriClosing(BuildContext context, int jobId) async {
  Map<String, dynamic> c;
  try {
    c = await AriService.closing(jobId);
  } catch (_) {
    return;
  }
  if (c['ready'] != true || ((c['recipients'] as List?) ?? const []).isEmpty || !context.mounted) return;
  await showAriClosingSheet(context, jobId, c);
}

Future<void> showAriClosingSheet(BuildContext context, int jobId, [Map<String, dynamic>? data]) async {
  data ??= await AriService.closing(jobId).catchError((_) => <String, dynamic>{});
  if (!context.mounted || ((data['recipients'] as List?) ?? const []).isEmpty) return;
  final sent = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AriClosingSheet(jobId: jobId, data: data!),
  );
  if (sent != null && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(sent)));
  }
}

/// 명단(기본 모두 체크, 사람마다 빼기·대기로 두기) + 문구(고칠 수 있음) + [보내기](한 번 확인). 닫으면 결과 문장을 돌려준다
class AriClosingSheet extends StatefulWidget {
  final int jobId;
  final Map<String, dynamic> data;
  const AriClosingSheet({super.key, required this.jobId, required this.data});
  @override
  State<AriClosingSheet> createState() => _AriClosingSheetState();
}

class _AriClosingSheetState extends State<AriClosingSheet> {
  late final List<Map> _people = ((widget.data['recipients'] as List?) ?? const []).whereType<Map>().toList();
  late final Set<int> _checked = {for (final p in _people) (p['worker_id'] as num).toInt()};
  int _sent = 0;
  String? _retry; // 일부를 못 보냈을 때 안내 — 남은 사람만 [다시 보내기]
  final Set<int> _held = {};
  late final _text = TextEditingController(text: '${widget.data['draft'] ?? ''}');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  int _id(Map p) => (p['worker_id'] as num).toInt();
  Iterable<Map> get _active => _people.where((p) => !_held.contains(_id(p)));
  int get _count => _active.where((p) => _checked.contains(_id(p))).length;

  Future<void> _hold(Map p) async {
    try {
      await AriService.hold(widget.jobId, _id(p), true);
      setState(() => _held.add(_id(p)));
    } catch (e) {
      setState(() => _error = _err(e));
    }
  }

  Future<void> _send() async {
    final ok = _retry != null || await showAppSheet(
      context,
      title: '$_count명에게 마감을 알릴까요?',
      message: '앱 채팅과 알림으로만 가요. 지원 상태는 바뀌지 않아요.',
      confirmLabel: '보내기',
      cancelLabel: '취소',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = '${widget.data['draft'] ?? ''}';
      final target = {for (final p in _active) if (_checked.contains(_id(p))) _id(p)};
      final r = await AriService.sendClosing(
        widget.jobId,
        include: target.toList(),
        message: _text.text.trim() == draft.trim() ? null : _text.text.trim(),
      );
      _sent += ((r['sent'] as List?) ?? const []).length;
      final skipped = ((r['skipped'] as List?) ?? const []).whereType<Map>();
      // 시트를 연 뒤 새로 온 지원자 — 명단에 없어서 안 보냈다
      final fresh = skipped.where((s) => s['reason'] == 'NOT_IN_LIST').length;
      // 그 밖에 건너뛴 사람 = 그사이 취소·채용·제안·대기·이미 보냄
      final changed = skipped.where((s) => s['reason'] != 'excluded' && s['reason'] != 'NOT_IN_LIST').length;
      final freshNote = fresh > 0 ? '\n시트를 연 뒤 새 지원자 $fresh명이 있어요 — 다시 열어 확인해 주세요.' : '';
      final failed = {
        for (final f in ((r['failed'] as List?) ?? const []).whereType<Map>()) (f['worker_id'] as num).toInt(),
      };
      if (!mounted) return;
      if (failed.isNotEmpty) {
        setState(() {
          _people.removeWhere((p) => !failed.contains(_id(p)));
          _checked
            ..clear()
            ..addAll(failed);
          _retry = '$_sent명에게 보냈어요. ${failed.length}명은 보내지 못했어요. 다시 보내 주세요.$freshNote';
        });
        return;
      }
      Navigator.pop(
        context,
        '${changed > 0 ? '$_sent명에게 보냈어요. $changed명은 그사이 상태가 바뀌어 뺐어요.' : '$_sent명에게 마감을 알렸어요.'}$freshNote',
      );
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _active.toList();
    return AppSheetFrame(
      title: ariClosingTitle(active: active.length, held: _held.length, retry: _retry != null),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_retry != null) ...[
            Text(_retry!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
            const SizedBox(height: 8),
          ],
          Text(
            active.isEmpty
                ? '모두 대기로 두셨어요. 마감 알림이 가지 않아요.'
                : '다음에 부를 분은 [대기로 두기]로 남겨 두세요.',
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 8),
          for (final p in active)
            Row(
              children: [
                Checkbox(
                  value: _checked.contains(_id(p)),
                  onChanged: (v) => setState(() => v == true ? _checked.add(_id(p)) : _checked.remove(_id(p))),
                ),
                Expanded(child: Text('${p['name']}', style: AppTextStyles.body1)),
                AppHeadPill('대기로 두기', onPressed: _busy ? null : () => _hold(p), filled: false),
              ],
            ),
          const SizedBox(height: 12),
          Text('보낼 문구', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            controller: _text,
            maxLines: 4,
            maxLength: 300,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.bgMuted,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: BorderSide.none),
            ),
          ),
          const Text('전화번호·링크는 빼고 보내요. 문자는 쓰지 않아요.', style: AppTextStyles.caption),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ],
        ],
      ),
      bottom: AppPrimaryButton(
        label: active.isEmpty
            ? '닫기'
            : _count == 0
            ? '보낼 사람을 골라 주세요'
            : _retry != null
            ? '다시 보내기 ($_count명)'
            : '보내기 ($_count명)',
        loading: _busy,
        onPressed: active.isEmpty ? () => Navigator.pop(context) : _count == 0 ? null : _send,
      ),
    );
  }
}

// ─── 4. 알바생: 다른 공고 3개 ────────────────────────────────────

/// 24시간 무응답 푸시(apply_no_reply_alt)로 들어온다. 지원은 그대로 둔다
class AriAlternativesScreen extends StatefulWidget {
  final int jobId;
  const AriAlternativesScreen({super.key, required this.jobId});
  @override
  State<AriAlternativesScreen> createState() => _AriAlternativesScreenState();
}

class _AriAlternativesScreenState extends State<AriAlternativesScreen> {
  List<Map<String, dynamic>>? _jobs;
  String? _error;

  @override
  void initState() {
    super.initState();
    AriService.alternatives(widget.jobId).then(
      (j) => mounted ? setState(() => _jobs = j) : null,
      onError: (Object e) => mounted ? setState(() => _error = _err(e)) : null,
    );
  }

  Future<void> _open(int id) async {
    final job = await JobService.fetchJobByIdWithToken(id, await AuthenticatedHttpClient.accessToken());
    if (!mounted) return;
    if (job == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('공고를 열 수 없어요. 마감됐을 수 있어요.')));
      return;
    }
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JobDetailScreen(job: job)));
  }

  @override
  Widget build(BuildContext context) {
    final jobs = _jobs;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('비슷한 공고')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Iljui(size: 28),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '사장님 답을 기다리는 중이에요. 지원은 그대로 있어요. 그사이 근처 비슷한 공고도 볼 수 있어요.',
                    style: AppTextStyles.body2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: AppTextStyles.body2)
          else if (jobs == null)
            const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator()))
          else if (jobs.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Text('지금은 보여 드릴 공고가 없어요', textAlign: TextAlign.center, style: AppTextStyles.body2),
            )
          else
            for (final j in jobs)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${j['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1),
                  subtitle: Text(
                    [
                      if (j['pay'] != null) formatJobPay('${j['pay']}', j['pay_type']?.toString(), includeType: true),
                      if (j['location_city'] != null) '${j['location_city']}',
                      if (j['start_date'] != null) ariDay('${j['start_date']}'),
                      if (j['start_time'] != null) '${j['start_time']}~${j['end_time'] ?? ''}',
                    ].join(' · '),
                    style: AppTextStyles.body2,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
                  onTap: () => _open((j['id'] as num).toInt()),
                ),
              ),
        ],
      ),
    );
  }
}
