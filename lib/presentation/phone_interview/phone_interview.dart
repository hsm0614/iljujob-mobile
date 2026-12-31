// AI 전화 면접 — 사장님 쪽 화면 조각(12-15). 서버 lib/phoneInterview · routes/phoneInterviews.
// 설계: backend docs/superpowers/plans/2026-12-14-katcloud-phone.md §3
//   ① 게시 시트 [PhoneInterviewPostCard] ② 공고 ⋯ 메뉴 [showPhoneInterviewSheet] ③ 지원자 줄 [PhoneInterviewLine]
// 사람 점수는 만들지 않는다 — 공고 조건과 맞는 개수만(대표 12-14 결정 대기, 설계 §3③).
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_service.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/client_tracking_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import 'phone_interview_status.dart';

class PhoneInterviewApi {
  static Uri _u(String p) => Uri.parse('$baseUrl/api/phone-interviews$p');
  static bool? _available;

  /// 이 사장님에게 열려 있나(시범). 한 번 읽으면 앱 켜 있는 동안 그대로
  static Future<bool> available() async {
    if (_available != null) return _available!;
    try {
      final r = await AuthenticatedHttpClient.get(_u('/me')).timeout(const Duration(seconds: 3)); // ⋯ 메뉴가 이걸 기다린다
      if (r.statusCode == 200) _available = (jsonDecode(r.body) as Map)['available'] == true;
    } catch (_) {}
    return _available ?? false;
  }

  /// 이미 읽었으면 그 값(채팅 안내 카드처럼 기다릴 수 없는 곳), 아직이면 null
  static bool? get cached => _available;

  /// 이 지원자 한 명만 지금 아리 전화(공고 전화가 꺼져 있어도) — 12-16 대표 '면접은 제안 전에'. 서버 문구를 돌려준다
  static Future<String> callRoom(int roomId) async => (await requestRoom(roomId)).message;

  static Future<({bool queued, String message})> requestRoom(int roomId) async {
    try {
      final r = await AuthenticatedHttpClient.postJson(_u('/room/$roomId/call'), body: const {}).timeout(const Duration(seconds: 15));
      final m = jsonDecode(r.body) as Map<String, dynamic>;
      final queued = r.statusCode == 200 && m['message'] is String;
      return (queued: queued, message: m['message']?.toString() ?? '예약 여부를 확인하지 못했어요. 목록을 새로고침해 주세요.');
    } catch (_) {
      return (queued: false, message: '예약 여부를 확인하지 못했어요. 목록을 새로고침해 주세요.');
    }
  }

  /// 사장님 채팅방 — 이 방의 전화 면접 한 줄(없으면 null). 서버 GET /room/:roomId (12-16 흐름 정리)
  static Future<({bool available, Map<String, dynamic>? interview})?> room(int roomId) async {
    try {
      final r = await AuthenticatedHttpClient.get(_u('/room/$roomId')).timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) return null;
      final m = jsonDecode(r.body) as Map<String, dynamic>;
      // 지원 취소 등 방별 제한으로 게시 화면의 사용 가능 여부를 덮어쓰지 않는다.
      return (
        available: m['available'] == true,
        interview: m['interview'] is Map ? Map<String, dynamic>.from(m['interview'] as Map) : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// 사장님이 예약된 전화를 취소(채팅으로 직접). 서버 문구
  static Future<String?> cancelRoom(int roomId) async {
    try {
      final r = await AuthenticatedHttpClient.delete(_u('/room/$roomId')).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) return null;
      return (jsonDecode(r.body) as Map)['message']?.toString() ?? '취소하지 못했어요.';
    } catch (_) {
      return '취소하지 못했어요. 인터넷 연결을 확인해 주세요.';
    }
  }

  /// 알바생 — 이 공고의 내 전화 면접(없으면 null)
  static Future<Map<String, dynamic>?> workerByJob(int jobId) async {
    try {
      final r = await AuthenticatedHttpClient.get(_u('/by-job/$jobId')).timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) return null;
      final i = (jsonDecode(r.body) as Map)['interview'];
      return i is Map ? Map<String, dynamic>.from(i) : null;
    } catch (_) {
      return null;
    }
  }

  /// 알바생 — 전화 시간 바꾸기·채팅으로(now·later·chat). 서버 문구 또는 null(성공)
  static Future<String?> chooseWhen(int id, String when) async {
    try {
      final r = await AuthenticatedHttpClient.postJson(_u('/$id/when'), body: {'when': when});
      if (r.statusCode == 200) return null;
      return (jsonDecode(r.body) as Map)['message']?.toString() ?? '바꾸지 못했어요.';
    } catch (_) {
      return '바꾸지 못했어요. 인터넷 연결을 확인해 주세요.';
    }
  }

  static Future<Map<String, dynamic>?> job(int jobId) async {
    final r = await AuthenticatedHttpClient.get(_u('/job/$jobId'));
    return r.statusCode == 200 ? jsonDecode(r.body) as Map<String, dynamic> : null;
  }

  /// 실패하면 서버 문구를 던진다
  static Future<Map<String, dynamic>> setJob(int jobId, bool call, String extra) async {
    final r = await AuthenticatedHttpClient.patchJson(_u('/job/$jobId'), body: {'call': call, 'extraQuestion': extra});
    final m = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) throw m['message']?.toString() ?? '저장하지 못했어요.';
    return m;
  }

  static Future<String?> editAnswer(int id, String key, String answer) async {
    final r = await AuthenticatedHttpClient.patchJson(_u('/$id/answers'), body: {'key': key, 'answer': answer});
    if (r.statusCode == 200) return null;
    try {
      return (jsonDecode(r.body) as Map)['message']?.toString() ?? '고치지 못했어요.';
    } catch (_) {
      return '고치지 못했어요.';
    }
  }
}

const _keyLabel = {'date': '근무 날짜·시간', 'experience': '경험', 'vehicle': '차량·운전', 'start': '시작 가능일', 'custom': '사장님 질문'};
String _quotaLine(Map? q) {
  if (q == null) return '';
  final left = q['left'] ?? 0;
  final minutes = q['minutesLeft'];
  final balance = minutes == null ? '$left통' : '최대 $left통 · 총 $minutes분';
  return switch (q['kind']) {
    'month' =>
      q['endsAt'] == null ? '이번 달 남은 전화 $balance' : '이번 구독 기간 남은 전화 $balance',
    'job' => '이 공고 남은 전화 $balance',
    _ =>
      '무료 체험 남은 전화 $balance', // '구독은 월 30통'은 구독 화면 실험(B)에서만 — A 그룹 오염 막기(#1681, 12-16 교차검토)
  };
}

bool interviewTimeOpen(DateTime nowKst) {
  final minute = nowKst.hour * 60 + nowKst.minute;
  return minute >= 9 * 60 && minute < 20 * 60 + 50;
}

bool canDelayInterview(DateTime nowKst) =>
    interviewTimeOpen(nowKst) && nowKst.hour * 60 + nowKst.minute + 30 < 20 * 60 + 50;

bool _imminent(DateTime? scheduledKst, DateTime nowKst) {
  if (scheduledKst == null || !interviewTimeOpen(nowKst) || !interviewTimeOpen(scheduledKst)) return false;
  final wait = scheduledKst.difference(nowKst);
  // '지금' 요청 직후에는 응답이 돌아오는 동안 예약 시각이 몇 초 지날 수 있다.
  return wait.abs() <= const Duration(minutes: 3);
}

String interviewNotice(DateTime nowKst) {
  // 자동 예약은 현재와 2분 뒤가 모두 발신 가능 시간이어야 한다.
  if (interviewTimeOpen(nowKst) && interviewTimeOpen(nowKst.add(const Duration(minutes: 2)))) {
    return '약 2분 뒤 아리(AI)가 전화해요.';
  }
  final day = nowKst.hour < 9 ? '오늘' : '내일';
  return '$day 오전 9시부터 아리(AI)가 전화해요.';
}

List<String> interviewQuestions(Map<String,dynamic>? data) => [
  for (final row in (data?['questions'] as List? ?? const []))
    if (row is Map && row['q'] is String && (row['q'] as String).trim().isNotEmpty) row['q'] as String,
];

Future<bool?> confirmInterview(BuildContext context, {required Map<String,dynamic> job, required String title, required List<String> names}) {
  final questions = interviewQuestions(job);
  return showModalBottomSheet<bool>(context:context, isScrollControlled:true, useSafeArea:true, builder:(ctx)=>AppSheetFrame(
        title:'전화 면접 확인',subtitle:title,
        body:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('${names.join(', ')} 님에게 이렇게 물어볼게요',style:AppTextStyles.h2),
          for(final q in questions)Container(
            padding:const EdgeInsets.all(14),margin:const EdgeInsets.only(top:10),
            decoration:BoxDecoration(color:AppColors.bgMuted,borderRadius:BorderRadius.circular(AppRadius.md)),
            child:Text(q,style:AppTextStyles.body1)),
          const SizedBox(height:16),
          Text(_quotaLine(job['quota'] as Map?),style:AppTextStyles.h3),
          const SizedBox(height:6),
          const Text('모든 답변을 받으면 1통을 써요. 부재중은 횟수에서 빼지 않아요. 연결된 시간은 재시도까지 통화마다 분 단위로 올려 계산해요. 횟수나 시간을 다 쓰면 멈춰요.',style:AppTextStyles.body2),
          const SizedBox(height:12),
          const Text('먼저 지원자에게 알리고 약 2분 뒤 070 번호로 전화해요. 동의한 분에게만 질문해요. 음성은 한국에이아이통신을 거쳐 미국 구글에서 실시간 처리하며 녹음하지 않아요.',style:AppTextStyles.body2),
        ]),
        bottom:AppSheetFrame.actions(cancelLabel:'취소',onCancel:()=>Navigator.pop(ctx,false),
          confirmLabel:'${names.length}명에게 전화 요청하기',onConfirm:()=>Navigator.pop(ctx,true)),
      ));
}

/// 사장님 질문 한 칸(60자). 나이·결혼 같은 개인 질문은 서버가 막는다
Widget _extraField(TextEditingController c, VoidCallback onChanged) => TextField(
      controller: c,
      maxLength: 60,
      onChanged: (_) => onChanged(),
      decoration: const InputDecoration(hintText: '내 질문 하나 (예: 주말 마감도 가능하세요?)', counterText: '', isDense: true),
    );

Widget _questionList(List<String> qs) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final q in qs) Padding(padding: const EdgeInsets.only(top: 4), child: Text('· $q', style: AppTextStyles.body2))],
    );

const _intro = '지원자에게 먼저 알리고 약 2분 뒤 아리가 070으로 전화해요. 첫마디에 동의한 경우에만 질문하고, 원하지 않으면 채팅으로 물어봐요. 녹음하지 않아요.'; // 서버 5f0b718c 흐름과 같게(#1672)

/// ① 공고 올리기 직전 — 기본 켜짐. 켜면 onChanged({call:true, extraQuestion}) / 끄면 null
class PhoneInterviewPostCard extends StatefulWidget {
  final ValueChanged<Map<String, dynamic>?> onChanged;
  final Map<String, dynamic>? initial;
  /// 이미 한 번 보여 줬거나 사장님이 껐으면 true — 시트를 다시 열어도 자동으로 켜지 않는다
  final bool touched;
  const PhoneInterviewPostCard({super.key, required this.onChanged, this.initial, this.touched = false});
  @override
  State<PhoneInterviewPostCard> createState() => _PhoneInterviewPostCardState();
}

class _PhoneInterviewPostCardState extends State<PhoneInterviewPostCard> {
  bool _show = false;
  late bool _on = widget.initial?['call'] == true;
  late final _extra = TextEditingController(text: widget.initial?['extraQuestion']?.toString() ?? '');

  @override
  void initState() {
    super.initState();
    PhoneInterviewApi.available().then((v) {
      if (!mounted || !v) return;
      // 12-15 대표 'AI는 켜 둔 채로': 시범 사장님은 처음부터 켜 둔다(직접 끈 뒤 다시 열면 그 값 유지)
      setState(() {
        _show = true;
        if (widget.initial == null && !widget.touched) _on = true;
      });
      if (widget.initial == null && !widget.touched) _emit();
    });
  }

  @override
  void dispose() {
    _extra.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged(_on ? {'call': true, 'extraQuestion': _extra.text.trim()} : null);

  Future<void> _showQuestions() async {
    final previous = _extra.text;
    final saved = await showAppSheet(
      context,
      title: '아리가 물어볼 것',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _questionList(const ['공고 날짜·시간에 일하실 수 있나요?', '비슷한 일 해 보신 적 있으세요?']),
          const SizedBox(height: 10),
          _extraField(_extra, () {}),
          const SizedBox(height: 6),
          const Text('무료 체험 최대 3통 · 총 12분', style: AppTextStyles.caption),
        ],
      ),
      confirmLabel: '저장',
    );
    if (!mounted) return;
    if (saved) {
      _emit();
    } else {
      _extra.text = previous;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _on ? AppColors.primaryLight : AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: AriInterviewIntro(
        title: _on ? '아리가 먼저 물어봐요' : '아리 전화 꺼짐',
        message: _on
            ? '지원자가 오면 2분 전화로 가능한 날짜·경험을 물어보고 결과를 알림으로 드려요'
            : '지원자에게 직접 답장해 주세요',
        onDetails: _on ? _showQuestions : null,
        trailing: Switch.adaptive(
          value: _on,
          activeTrackColor: AppColors.primary,
          onChanged: (v) {
            ClientTrackingService.instance.track('phone_interview_toggle', properties: {'where': 'post', 'on': v});
            setState(() => _on = v);
            _emit();
          },
        ),
      ),
    );
  }
}

/// 지원 직후의 시간 선택. 야간에는 다음 발신 가능 시각을 그대로 안내한다.
class PhoneInterviewWhenSheet extends StatelessWidget {
  const PhoneInterviewWhenSheet({
    super.key,
    required this.scheduledAt,
    this.now,
    required this.sending,
    required this.onChoose,
  });

  final DateTime? scheduledAt;
  final DateTime? now;
  final bool sending;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final instant = now ?? DateTime.now();
    final kst = instant.toUtc().add(const Duration(hours: 9));
    final when = callTimeText(scheduledAt, now: instant);
    final immediate = _imminent(scheduledAt?.toUtc().add(const Duration(hours: 9)), kst);
    return AppSheetFrame(
      title: '지원했어요',
      maxHeightFactor: .94,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: AriInterviewIntro(
              title: '$when 전화가 와요',
              message: '아리 전화면접 · 070-5235-7982',
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '아리가 2분간 근무일과 경험을 묻고 답은 사장님께만 전해요.',
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 6),
          const Text(
            '통화는 녹음하지 않아요. 연결되면 첫마디부터 한국에이아이통신을 통해 미국 구글이 음성을 실시간 처리해요.',
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 14),
          AppPrimaryButton(
            label: immediate ? '지금 받을게요' : '그때 받을게요',
            // 이미 예약된 시각을 수락할 때 재예약 요청을 보내지 않는다.
            onPressed: sending ? null : () => immediate ? onChoose('now') : Navigator.pop(context),
          ),
          if (immediate && canDelayInterview(kst)) ...[
            const SizedBox(height: 8),
            AppGrayButton(label: '30분 뒤에', onPressed: sending ? null : () => onChoose('later')),
          ],
          const SizedBox(height: 8),
          AppGrayButton(label: '채팅으로 답할게요', onPressed: sending ? null : () => onChoose('chat')),
        ],
      ),
    );
  }
}

/// 아리 설정(공고 하나) — 채팅 응대·전화 두 스위치를 한 화면에(12-16 대표 시안 승인). 공고 카드 '아리' 칩·채팅·⋯ 메뉴가 모두 이걸 연다. 저장하면 true
Future<bool> showAriSettingsSheet(BuildContext context, int jobId) => showPhoneInterviewSheet(context, jobId);

Future<bool> showPhoneInterviewSheet(BuildContext context, int jobId) async {
  final got = await Future.wait<Object?>([
    // 통신이 끊기면 던졌다 — 눌러도 아무 일 없이 끝났다(12-16 출시 전 검사)
    PhoneInterviewApi.job(jobId).then<Object?>((v) => v).catchError((_) => null),
    AriService.aiReplyInfo(jobId).then<Object?>((v) => v).catchError((_) => null),
  ]);
  final data = got[0] as Map<String, dynamic>?;
  if (!context.mounted) return false;
  if (data == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('아리 설정을 불러오지 못했어요. 인터넷 연결을 확인하고 다시 눌러 주세요.')),
    );
    return false;
  }
  data['_ai'] = got[1];
  ClientTrackingService.instance.track('phone_interview_sheet_view', properties: {'job_id': jobId});
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _JobSheet(jobId: jobId, data: data),
  );
  return saved == true;
}

class _JobSheet extends StatefulWidget {
  final int jobId;
  final Map<String, dynamic> data;
  const _JobSheet({required this.jobId, required this.data});
  @override
  State<_JobSheet> createState() => _JobSheetState();
}

class _JobSheetState extends State<_JobSheet> {
  late bool _on = widget.data['call'] == true;
  late final Map? _ai = widget.data['_ai'] as Map?;
  late final bool _aiWas = _ai?['enabled'] == true || (_ai != null && _ai['source'] != 'off');
  late bool _aiOn = _aiWas;
  late List _missing = (_ai?['missing'] as List?) ?? const [];
  static const _missName = {'pay': '급여', 'location': '근무지', 'time': '근무 시간', 'description': '상세 설명 50자'};
  late final _extra = TextEditingController(text: widget.data['extraQuestion']?.toString() ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _extra.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // 채팅 응대·전화 모두 외부 AI(Google)로 간다 — 켠 채로 저장하면 동의부터(Apple 5.1.2(i), 12-16 출시 전 검사)
    if ((_aiOn || _on) && !await ensureAiConsent(context)) {
      if (mounted) setState(() => _error = '외부 AI 사용에 동의해야 아리를 켤 수 있어요. 끄고 저장하거나 다시 눌러 동의해 주세요.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_aiOn != _aiWas) {
        try {
          await AriService.setAiReply(widget.jobId, _aiOn);
        } on AriException catch (e) {
          if (e.code == 'AI_REPLY_JOB_INCOMPLETE' && mounted) setState(() => _missing = const ['description']);
          rethrow;
        }
      }
      await PhoneInterviewApi.setJob(widget.jobId, _on, _extra.text.trim());
      ClientTrackingService.instance.track('phone_interview_toggle', properties: {'where': 'job_menu', 'on': _on, 'job_id': widget.jobId});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qs = [
      for (final q in (widget.data['questions'] as List? ?? const []))
        if ((q as Map)['key'] != 'custom') q['q'].toString(),
    ];
    final head = AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700);
    final blocked = _missing.isNotEmpty;
    final quota = widget.data['quota'] as Map?;
    final trial = widget.data['available'] == true && quota?['kind'] == 'trial' &&
        (quota?['left'] == 0 || quota?['minutesLeft'] == 0);
    return AppSheetFrame(
      title: '아리 설정',
      subtitle: _quotaLine(widget.data['quota'] as Map?),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_ai != null) ...[
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('채팅 응대', style: head),
                  const SizedBox(height: 2),
                  const Text('지원하면 아리가 채팅으로 날짜·경험을 먼저 물어봐요', style: AppTextStyles.body2),
                ]),
              ),
              const SizedBox(width: 8),
              Switch.adaptive(
                value: _aiOn && !blocked,
                activeTrackColor: AppColors.primary,
                onChanged: blocked ? null : (v) => setState(() => _aiOn = v),
              ),
            ]),
            // 왜 못 켜는지 그 자리에서(12-16 대표 'AI 응대가 꺼져 있고 이유를 모름')
            if (blocked) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(AppRadius.md)),
                child: Row(children: [
                  Expanded(
                    child: Text('${_missing.map((k) => _missName[k] ?? '$k').join(' · ')}을(를) 채우면 켤 수 있어요',
                        style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
                  ),
                  TextButton(
                    onPressed: () {
                      final nav = Navigator.of(context);
                      nav.pop(false);
                      nav.pushNamed('/edit_job', arguments: widget.jobId.toString());
                    },
                    child: Text('채우기', style: AppTextStyles.body2.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColors.borderSub),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('전화로 물어보기', style: head),
                  const SizedBox(height: 2),
                  const Text(_intro, style: AppTextStyles.body2),
                ]),
              ),
              const SizedBox(width: 8),
              Switch.adaptive(value: _on, activeTrackColor: AppColors.primary, onChanged: (v) => setState(() => _on = v)),
            ],
          ),
          if (trial)
            TextButton(
              onPressed: () async {
                ClientTrackingService.instance.track('subscription_offer_tap', properties: {'source': 'phone_trial'});
                await Navigator.pushNamed(context, '/subscribe', arguments: 'phone_trial');
                if (!mounted) return;
                final latest = await PhoneInterviewApi.job(widget.jobId).catchError((_) => null);
                if (mounted && latest?['quota'] != null) {
                  setState(() => widget.data['quota'] = latest!['quota']);
                }
              },
              child: const Text('무료 체험을 다 썼어요 · 전화 면접 구독 보기'),
            ),
          if (_on) ...[
            const SizedBox(height: 12),
            Text('아리가 물어볼 것', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
            _questionList(qs),
            const SizedBox(height: 10),
            _extraField(_extra, () {}),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ],
        ],
      ),
      bottom: AppSheetFrame.actions(confirmLabel: '저장', loading: _saving, onConfirm: _saving ? null : _save),
    );
  }
}

/// 예약 시각과 현재 시각을 같은 한국 날짜로 비교한다. 기기 시간대와 무관하다.
String callTimeText(Object? iso, {DateTime? now}) {
  const offset = Duration(hours: 9);
  final instant = iso is DateTime ? iso : DateTime.tryParse('${iso ?? ''}');
  if (instant == null) return '예약된 시간에';
  final t = instant.toUtc().add(offset);
  final kst = (now ?? DateTime.now()).toUtc().add(offset);
  final days = DateTime.utc(t.year, t.month, t.day)
      .difference(DateTime.utc(kst.year, kst.month, kst.day)).inDays;
  if (_imminent(t, kst)) return '곧';
  if (t.isBefore(kst)) return '예약된 시간에';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final day = days == 0 ? '오늘' : days == 1 ? '내일' : '${t.month}월 ${t.day}일';
  final minutes = t.minute == 0 ? '' : ' ${t.minute}분';
  return '$day ${t.hour < 12 ? '오전' : '오후'} $h시$minutes쯤';
}

/// ③ 지원자 줄 — 서버 지원자 목록의 call_* 칸(routes/applicants). 결과가 없으면 진행 상태만 한 줄
class PhoneInterviewLine extends StatelessWidget {
  final Map<String, dynamic> raw;
  final VoidCallback? onChanged;
  const PhoneInterviewLine(this.raw, {super.key, this.onChanged});

  static bool has(Map<String, dynamic>? raw) => raw != null && raw['call_id'] != null;

  @override
  Widget build(BuildContext context) {
    final status = raw['call_status']?.toString();
    final summary = (raw['call_summary'] ?? '').toString().trim();
    final head = switch (status) {
      'done' => '전화 면접',
      'partial' => '전화 면접 일부',
      'queued' => '아리가 ${callTimeText(raw['call_scheduled_at'])} 전화해요',
      'calling' || 'inbound' => '아리가 지금 통화 중이에요',
      'no_answer' || 'machine' => raw['call_chat_at'] != null ? '부재중 · 채팅으로 물어봤어요' : '부재중 · 통수 차감 없음',
      'refused' => '전화 대신 채팅으로',
      'failed' => switch (raw['call_reason']) {
        'consent_format' => '면접 오류 · 통화 시간 차감 없음',
        'consent_silent' || 'consent_timeout' => '동의 응답을 확인하지 못했어요',
        'consent_end' => '동의 확인 전 통화 종료',
        _ => '전화 면접을 마치지 못했어요',
      },
      'skipped' => '채팅으로 물어봄',
      _ => null,
    };
    if (head == null) return const SizedBox.shrink();
    final hasResult = summary.isNotEmpty && (status == 'done' || status == 'partial');
    // 시안(design/2026-12-16-ari-call-flow) 지원자 탭: 결과 한 줄 꼬리표 — 끝 초록·안 받음/끊김 주황·예정 회색(파랑은 누르는 것만)
    final missed = const {'no_answer', 'machine', 'refused', 'failed', 'partial'}.contains(status);
    final (Color bg, Color fg) = hasResult && status == 'done'
        ? (AppColors.success.withValues(alpha: 0.1), AppColors.success)
        : missed
        ? (AppColors.warningLight, AppColors.warning)
        : (AppColors.bgMuted, AppColors.textSecondary);
    final text = hasResult ? '${status == 'partial' ? head : '아리 통화 끝'} · $summary' : head;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: hasResult ? () => _openResult(context) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.phone_in_talk_rounded, size: 14, color: fg),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(color: fg, fontWeight: FontWeight.w600)),
                ),
                if (hasResult) Icon(Icons.chevron_right_rounded, size: 14, color: fg),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> get _answers {
    var a = raw['call_answers'];
    if (a is String) {
      try {
        a = jsonDecode(a);
      } catch (_) {
        a = null;
      }
    }
    return [for (final x in (a is List ? a : const [])) if (x is Map) Map<String, dynamic>.from(x)];
  }

  Future<void> _openResult(BuildContext context) async {
    ClientTrackingService.instance.track('phone_interview_result_open', properties: {'call_id': raw['call_id']});
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ResultSheet(callId: int.parse('${raw['call_id']}'), answers: _answers, name: raw['worker_name']?.toString(), partial: raw['call_status'] == 'partial'),
    );
    if (changed == true) onChanged?.call();
  }
}

class _ResultSheet extends StatefulWidget {
  final int callId;
  final List<Map<String, dynamic>> answers;
  final String? name;
  final bool partial;
  const _ResultSheet({required this.callId, required this.answers, required this.partial, this.name});
  @override
  State<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends State<_ResultSheet> {
  late final _answers = [for (final a in widget.answers) {...a}];
  bool _changed = false;

  Future<void> _edit(int i) async {
    final c = TextEditingController(text: _answers[i]['answer']?.toString() ?? '');
    final key = _answers[i]['key'].toString();
    var saving = false;
    // 키보드 높이는 AppSheetFrame이 뺀다 — 여기서 또 빼면 입력칸이 [저장]에 가렸다.
    // 저장이 된 뒤에 닫는다 — 먼저 닫으면 실패할 때 고친 글이 사라졌다(12-16 바텀시트 검사)
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '${_keyLabel[_answers[i]['key']] ?? '답'} 고치기',
        subtitle: '아리가 잘못 들었으면 고쳐 주세요. 원래 답도 남겨 둬요.',
        body: TextField(controller: c, autofocus: true, maxLength: 100, decoration: const InputDecoration(counterText: '')),
        bottom: AppSheetFrame.actions(
          confirmLabel: '저장',
          onConfirm: () async {
            final t = c.text.trim();
            if (t.isEmpty || saving) return;
            saving = true;
            final err = await PhoneInterviewApi.editAnswer(widget.callId, key, t);
            saving = false;
            if (!ctx.mounted) return;
            if (err != null) {
              ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(err)));
              return;
            }
            Navigator.pop(ctx, t);
          },
        ),
      ),
    );
    c.dispose();
    if (text == null || text.isEmpty || !mounted) return;
    ClientTrackingService.instance.track('phone_interview_answer_edit', properties: {'call_id': widget.callId, 'key': _answers[i]['key']});
    setState(() {
      _answers[i] = {..._answers[i], 'orig': _answers[i]['orig'] ?? _answers[i]['answer'], 'answer': text};
      _changed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: AppSheetFrame(
        title: '${widget.name ?? '지원자'} 님 전화 면접',
        subtitle: widget.partial ? '통화가 끝나기 전에 받은 답만 보여 드려요.' : '아리가 들은 답이에요 · 녹음은 없어요',
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, a) in _answers.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_keyLabel[a['key']] ?? '질문', style: AppTextStyles.caption),
                          Text(a['answer']?.toString() ?? '확인 필요', style: AppTextStyles.body1),
                          if ((a['orig'] ?? '').toString().isNotEmpty && a['orig'] != a['answer'])
                            Text('원래 답: ${a['orig']}', style: AppTextStyles.caption),
                        ],
                      ),
                    ),
                    if (!widget.partial) AppTextLink('고치기', gray: true, onPressed: () => _edit(i)),
                  ],
                ),
              ),
            const Text('합격 여부는 사장님이 정해요. 알바생도 이 요약을 볼 수 있어요.', style: AppTextStyles.caption),
          ],
        ),
      ),
    );
  }
}
