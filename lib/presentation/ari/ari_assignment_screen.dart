import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_toss.dart';
import '../../widget/app_ui.dart';
import 'ari_owner_screens.dart' show AriReplaceScreen, shareAriLink;

/// 아리 근무 한 건(#419) — 사장님·알바생 같은 화면. 사장님 응답에만 link_url이 있어 그걸로 쪽을 가린다.
/// 기록(출근·퇴근·쉰 시간)과 어느 길로 찍혔는지, 누가 확인할 차례인지, [맞아요]/[달라요]/[고치기].
class AriAssignmentScreen extends StatefulWidget {
  final int id;

  /// 휴대폰 카메라로 사장님 QR을 찍어 앱이 열렸을 때 — 열리자마자 이 QR로 찍는다
  final String? qr;
  final String? qrKind;
  const AriAssignmentScreen({super.key, required this.id, this.qr, this.qrKind});

  @override
  State<AriAssignmentScreen> createState() => _AriAssignmentScreenState();
}

/// 알바생이 [출근했어요]/[퇴근했어요]를 누르고 카메라로 가는 동안 기억해 두는 것(10분)
({int id, String kind, DateTime at})? ariPendingQr;

/// albailju://ari/punch?qr=… — 알바생 앱이면 근무를 찾아 QR로 찍는다
Future<void> openAriQrLink(NavigatorState? nav, Uri uri) async {
  final code = uri.queryParameters['qr'];
  if (nav == null || code == null || code.isEmpty) return;
  void say(String m) => ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(SnackBar(content: Text(m)));
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString('userType') != 'worker') return say('알바생 앱에서 찍어 주세요.');
  var p = ariPendingQr;
  ariPendingQr = null;
  if (p == null || DateTime.now().difference(p.at).inMinutes >= 10) {
    try {
      final today = ariTodayYmd();
      final yesterday = ariTodayYmd(DateTime.now().toUtc().subtract(const Duration(days: 1)));
      final a =
          (await AriService.me()).where((a) {
            final r = a['record'] as Map;
            return a['status'] == 'active' &&
                a['answer'] != 'no' &&
                r['out_at'] == null &&
                [today, yesterday].contains((a['slot'] as Map)['work_date']);
          }).firstOrNull;
      if (a == null) return say('오늘 근무를 찾지 못했어요.');
      p = (
        id: (a['id'] as num).toInt(),
        kind: (a['record'] as Map)['in_at'] == null ? 'in' : 'out',
        at: DateTime.now(),
      );
    } catch (e) {
      return say('$e');
    }
  }
  nav.push(MaterialPageRoute(builder: (_) => AriAssignmentScreen(id: p!.id, qr: code, qrKind: p.kind)));
}

class _AriAssignmentScreenState extends State<AriAssignmentScreen> {
  Map<String, dynamic>? _a;
  String? _error;
  bool _busy = false;

  bool get _owner => _a?['link_url'] != null;
  Map get _rec => (_a?['record'] as Map?) ?? const {};
  Map get _slot => (_a?['slot'] as Map?) ?? const {};
  List get _punches => (_a?['punches'] as List?) ?? const [];

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.qr != null && _a != null) _punch(widget.qrKind ?? 'in', method: 'qr', qr: widget.qr);
    });
  }

  Future<void> _load() async {
    try {
      final a = await AriService.detail(widget.id);
      if (mounted) setState(() => (_a = a, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// 버튼 하나 처리: 겹쳐 누르기 막기 · 서버 말 그대로 보여 주기 · 끝나면 다시 불러오기
  Future<bool> _run(Future<String?> Function() f) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var ok = false;
    try {
      final m = await f();
      ok = true;
      if (m != null && mounted) _say(m);
    } catch (e) {
      if (mounted) _say('$e');
      if (e is AriException && e.code == 'USE_WORK_CONFIRMATION') unawaited(_openWorkChat());
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
    return ok;
  }

  ({String kind, DateTime at})? _lastPunch; // 같은 버튼 연달아 누르기 막기(같은 초 두 번이면 서버가 BAD_RANGE로 남긴다)

  Future<void> _punch(String kind, {String? method, String? qr, String? at}) async {
    final now = DateTime.now();
    final last = _lastPunch;
    if (_busy || (last != null && last.kind == kind && now.difference(last.at) < const Duration(seconds: 2))) return;
    _lastPunch = (kind: kind, at: now);
    final word = kind == 'in' ? '출근' : '퇴근';
    var fresh = false;
    await _run(() async {
      final r = await AriService.punch(widget.id, kind, method: _owner ? null : method, qr: qr, at: at);
      final p = r['punch'] as Map;
      final hm = ariHm(p['stated_at'] ?? p['server_at']);
      fresh = r['already'] != true && r['duplicate'] != true;
      return r['already'] == true ? '이미 $hm에 $word했어요.' : '$hm $word을 남겼어요.';
    });
    // 퇴근 뒤 이어서 묻기: 몇 시부터(출근이 비었을 때) → 쉰 시간
    if (!_owner && kind == 'out' && fresh && mounted && _a != null) {
      final steps = ariWorkerSteps(_a!, _punches);
      if (steps.contains(AriStep.askStart)) await _askStart();
      if (!mounted || _a == null) return;
      if (ariWorkerSteps(_a!, _punches).contains(AriStep.askBreak)) await _askBreak();
    }
  }

  Future<void> _workerPunch(String kind) async {
    if (_busy) return;
    final word = kind == 'in' ? '출근' : '퇴근';
    ariPendingQr = (id: widget.id, kind: kind, at: DateTime.now());
    final noQr = await showAppSheet(
      context,
      title: '가게 QR을 찍어 주세요',
      message:
          '사장님 휴대폰의 QR을 내 휴대폰 카메라로 찍으면 알바일주가 열리면서 $word이 남아요. '
          'QR이 없으면 앱으로만 남길 수 있어요(사장님이 따로 확인해요).',
      cancelLabel: 'QR 찍을게요',
      confirmLabel: 'QR 없이 $word',
    );
    if (!noQr || !mounted) return;
    ariPendingQr = null;
    await _punch(kind, method: 'app');
  }

  Future<void> _askStart() async {
    final hm = await _pickHm(
      context,
      title: '오늘 실제로 몇 시부터 일했나요?',
      hint: '예정 ${_slot['start_time']} (참고)',
      requireTouch: true,
    );
    if (hm == null) return;
    await _punch('in', method: 'app', at: ariAt(_slot, hm));
  }

  Future<void> _askBreak() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '실제로 얼마나 쉬었나요?',
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('일하는 도중, 일을 맡지 않고 자유롭게 쉰 시간이에요. 답하지 않으면 빼지 않아요.', style: AppTextStyles.body2),
                const SizedBox(height: 12),
                for (final (v, label) in const [('30', '30분'), ('other', '다른 시간만큼'), ('none', '못 쉬었어요')])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton(onPressed: () => Navigator.pop(ctx, v), child: Text(label)),
                    ),
                  ),
              ],
            ),
          ),
    );
    if (pick == null || !mounted) return;
    int? minutes;
    if (pick == 'other') {
      minutes = await _askMinutes(context, '몇 분 쉬었나요?');
      if (minutes == null) return;
    }
    await _run(() async {
      await AriService.setBreak(widget.id, pick, minutes);
      return '쉰 시간을 남겼어요.';
    });
  }

  /// 공고로 잡힌 근무(근무 약속에서 온 배정)는 갈게요·못 가요·대타를 채팅의 근무 약속에서 한다(묶음 2a, 서버 409 USE_WORK_CONFIRMATION)
  bool get _fromJob => _a?['confirmation_id'] != null;

  Future<void> _openWorkChat() async {
    final a = _a;
    if (a == null) return;
    final me = _owner ? null : (await SharedPreferences.getInstance()).getInt('userId');
    final roomId = await AriService.workChatRoom(a, workerId: me).catchError((_) => null);
    if (!mounted) return;
    if (roomId == null) return _say('채팅 목록에서 이 가게와의 근무 약속을 열어 주세요.');
    // 이름 없이 열면 머리에 '상대방'만 보였다(12-05 시험) — 푸시로 여는 길처럼 방 정보를 받아 넘긴다
    final info = await AriService.chatJobInfo(roomId);
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pushNamed(
      '/chat-room',
      arguments: <String, dynamic>{
        'chatRoomId': roomId,
        'jobInfo': {'id': (a['slot'] as Map?)?['job_id'], ...info},
      },
    );
  }

  /// '갈게요' 뒤 못 가게 됐을 때 — 한 번 더 묻고, 이유는 선택
  Future<void> _cancel() async {
    if (_fromJob) return _openWorkChat();
    final ctl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '못 가게 됐나요?',
            closeButton: false,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('사장님께 바로 알려요. 결근으로 남지 않고, 사장님이 대신 갈 사람을 찾아요.', style: AppTextStyles.body2),
                const SizedBox(height: 12),
                TextField(
                  controller: ctl,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: '이유(선택)', hintText: '예) 몸이 안 좋아요'),
                ),
              ],
            ),
            bottom: AppSheetFrame.actions(
              cancelLabel: '닫기',
              onCancel: () => Navigator.pop(ctx, false),
              confirmLabel: '못 가요',
              onConfirm: () => Navigator.pop(ctx, true),
            ),
          ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await AriService.answer(widget.id, false, reason: ctl.text.trim());
      return '사장님께 알렸어요.';
    });
  }

  Future<void> _answer(bool yes) async {
    if (_fromJob) return _openWorkChat();
    if (!yes) {
      final ok = await showAppSheet(
        context,
        title: '못 간다고 할까요?',
        message: '사장님께 알려요. 결근으로 남지 않아요.',
        cancelLabel: '닫기',
        confirmLabel: '못 가요',
      );
      if (!ok) return;
    }
    await _run(() async {
      final r = await AriService.answer(widget.id, yes);
      if (!yes) return '사장님께 알렸어요.';
      return r['filled'] == true ? '대신 가기로 정해졌어요. 고마워요!' : '갈게요로 답했어요.';
    });
  }

  Future<void> _ownerPunch(String kind) async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    final hm = await _pickHm(
      context,
      title: '${kind == 'in' ? '출근' : '퇴근'} 시각 대신 적기',
      hint: '직원에게 바로 보이고, 다르면 직원이 고칠 수 있어요.',
      initial: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    );
    if (hm == null) return;
    await _punch(kind, at: ariAt(_slot, hm));
  }

  Future<void> _share(String? link) async {
    if (link != null) await shareAriLink(context, link, '${_a?['company_name']} · ${ariWhen(_slot)} 근무 확인 링크예요.');
  }

  Future<void> _correct() async {
    final body = await _correctSheet();
    if (body == null || !mounted) return;
    String? link;
    await _run(() async {
      final r = await AriService.correct(widget.id, body);
      link = r['link_url'] as String?;
      return '고쳤어요. 상대가 [맞아요] 하면 반영돼요.';
    });
    if (link != null && mounted) {
      final send = await showAppSheet(
        context,
        title: '링크를 보내 주세요',
        message: '앱이 없는 분이에요. 링크로 고친 기록을 보고 맞아요·달라요를 눌러요.',
        cancelLabel: '나중에',
        confirmLabel: '링크 보내기',
      );
      if (send) await _share(link);
    }
  }

  Future<Map<String, dynamic>?> _correctSheet() {
    final origIn = _rec['in_at'] == null ? null : ariHm(_rec['in_at']);
    final origOut = _rec['out_at'] == null ? null : ariHm(_rec['out_at']);
    final origBreak = _rec['break_min'] == null ? '' : '${_rec['break_min']}';
    String? inHm = origIn, outHm = origOut;
    final breakCtl = TextEditingController(text: origBreak);
    final reasonCtl = TextEditingController();
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, set) {
              Widget timeRow(String label, String? v, ValueChanged<String> on) => TossRow(
                label: label,
                trailing: tossValue(v ?? '비어 있어요', color: v == null ? AppColors.textTertiary : AppColors.textPrimary),
                onTap: () async {
                  final hm = await _pickHm(ctx, title: '$label 시각', initial: v);
                  if (hm != null) set(() => on(hm));
                },
              );
              return AppSheetFrame(
                title: '기록 고치기',
                bodyPadding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Text('처음 찍힌 기록은 그대로 남고, 상대가 [맞아요] 하면 고친 값이 반영돼요.', style: AppTextStyles.body2),
                    ),
                    timeRow('출근', inHm, (v) => inHm = v),
                    timeRow('퇴근', outHm, (v) => outHm = v),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextField(
                        controller: breakCtl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(labelText: '쉰 시간(분)', hintText: '못 쉬었으면 0'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextField(
                        controller: reasonCtl,
                        maxLength: 300,
                        onChanged: (_) => set(() {}),
                        decoration: const InputDecoration(labelText: '고치는 이유(꼭 적어 주세요)', hintText: '예) 퇴근 버튼을 늦게 눌렀어요'),
                      ),
                    ),
                  ],
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: '고치기',
                  onConfirm:
                      reasonCtl.text.trim().isEmpty
                          ? null
                          : () => Navigator.pop(ctx, <String, dynamic>{
                            if (inHm != origIn && inHm != null) 'in_at': ariAt(_slot, inHm!),
                            if (outHm != origOut && outHm != null) 'out_at': ariAt(_slot, outHm!),
                            if (breakCtl.text.trim() != origBreak && breakCtl.text.trim().isNotEmpty)
                              'break_min': int.parse(breakCtl.text.trim()),
                            'reason': reasonCtl.text.trim(),
                            'version': _rec['version'],
                          }),
                ),
              );
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: Text(a == null ? '아리' : (_owner ? '근무 한 건' : '내 근무'))),
      body:
          a == null
              ? (_error == null
                  ? const AppSkeletonList(rows: 3)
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
                  padding: EdgeInsets.fromLTRB(0, 12, 0, 24 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    AriRecordCard(a: a, punches: _punches, owner: _owner),
                    TossCard(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                          child: AbsorbPointer(
                            absorbing: _busy,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _owner ? _ownerActions(a) : _workerActions(a),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (((a['corrections'] as List?) ?? const []).isNotEmpty) _history(a['corrections'] as List),
                  ],
                ),
              ),
    );
  }

  Widget _primary(String label, VoidCallback onTap) => AppPrimaryButton(label: label, onPressed: onTap, height: 48);
  Widget _outline(String label, VoidCallback onTap) =>
      SizedBox(height: 48, child: OutlinedButton(onPressed: onTap, child: Text(label, maxLines: 1)));
  Widget _pair(Widget left, Widget right) =>
      Row(children: [Expanded(child: left), const SizedBox(width: 8), Expanded(flex: 2, child: right)]);
  Widget _note(String s) =>
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: AppTextStyles.body2));
  static const _gap = SizedBox(height: 10);

  List<Widget> _workerActions(Map a) {
    final steps = ariWorkerSteps(a, _punches);
    final out = <Widget>[];
    if (a['replaces_id'] != null && a['answer'] == 'yes' && a['status'] == 'active') {
      out.add(_note('대신 가기로 했어요. 못 가게 되면 사장님께 직접 알려 주세요.')); // ACCEPTED_LOCKED: 앱에선 못 바꿈
    }
    for (final s in steps) {
      switch (s) {
        case AriStep.closed:
          out.add(_note('이 근무는 닫혔어요. 다른 분이 맡았거나 부탁이 끝났어요.'));
        case AriStep.declined:
          out.add(_note('못 간다고 답했어요. 사장님께 알렸어요.'));
        case AriStep.cancel:
          out
            ..add(_note(_fromJob ? '공고로 잡힌 근무예요. 못 가게 되면 채팅의 근무 약속에서 알려 주세요.' : '갈게요로 답했어요.'))
            ..add(_outline(_fromJob ? '근무 약속 열기' : '못 가게 됐어요', _cancel))
            ..add(_gap);
        case AriStep.answer:
          out
            ..add(Text(a['replaces_id'] != null ? '대신 오실 수 있어요?' : '이 근무 오실 수 있어요?', style: AppTextStyles.h3))
            ..add(_gap)
            ..add(_pair(_outline('못 가요', () => _answer(false)), _primary('갈게요', () => _answer(true))))
            ..add(_gap);
        case AriStep.punchIn:
          out
            ..add(_primary('출근했어요', () => _workerPunch('in')))
            ..add(_gap);
        case AriStep.punchOut:
          out
            ..add(_outline('퇴근했어요', () => _workerPunch('out')))
            ..add(const SizedBox(height: 6))
            ..add(_note('출근을 못 찍었어도 퇴근은 남길 수 있어요.'));
        case AriStep.askStart:
          out
            ..add(_note('출근 기록이 비어 있어요.'))
            ..add(_primary('오늘 몇 시부터 일했는지 적기', _askStart))
            ..add(_gap);
        case AriStep.askBreak:
          out
            ..add(_note('쉰 시간: 아직 답 없음(일한 시간에서 빼지 않아요)'))
            ..add(_outline('실제로 쉰 시간 답하기', _askBreak))
            ..add(_gap);
        case AriStep.review:
          out.addAll(_review(a, 'worker'));
      }
    }
    if (out.isEmpty) out.add(_note('근무 3시간 전부터 출근을 찍을 수 있어요.'));
    return out;
  }

  List<Widget> _ownerActions(Map a) {
    final staff = (a['staff'] as Map?) ?? const {};
    final mine = _punches.whereType<Map>().where((p) => p['side'] == 'owner');
    final offers = ((a['offers'] as List?) ?? const []).whereType<Map>().toList();
    final out = <Widget>[];
    // 공고로 채용한 근무: 채용·계약·노쇼는 채팅의 근무 약속이 원본(묶음 2a) — 서버가 방을 알려 줄 때만
    if (a['chat_room_id'] != null) {
      out
        ..add(_outline('채팅 보기', _openWorkChat))
        ..add(_gap);
    }
    if (a['status'] == 'active' && a['answer'] == 'no' && a['replaces_id'] == null) {
      if (offers.isNotEmpty) {
        out.add(_note('물어본 분: ${offers.map((o) => '${o['name']}(${ariAnswerLabel[o['answer']] ?? ''})').join(', ')}'));
      }
      out
        ..add(
          _primary('대신 갈 사람 찾기', () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => AriReplaceScreen(assignmentId: widget.id)),
            );
            _load();
          }),
        )
        ..add(_gap);
    }
    if (a['status'] == 'active') {
      final needIn = !mine.any((p) => p['kind'] == 'in');
      final needOut = !mine.any((p) => p['kind'] == 'out');
      if (needIn || needOut) {
        out
          ..add(
            Row(
              children: [
                if (needIn) Expanded(child: _outline('출근 대신 적기', () => _ownerPunch('in'))),
                if (needIn && needOut) const SizedBox(width: 8),
                if (needOut) Expanded(child: _outline('퇴근 대신 적기', () => _ownerPunch('out'))),
              ],
            ),
          )
          ..add(_gap);
      }
    }
    // 공고로 뽑은 알바생(근무 약속에 붙음)은 앱으로 지원한 사람 — 링크 안내는 직원 근무표만(12-06 시험)
    if (staff['has_app'] != true && a['confirmation_id'] == null) {
      out
        ..add(_note('앱이 없는 분이에요. 링크로 갈게요·못 가요, 출퇴근, 고치기를 해요.'))
        ..add(_outline('링크 보내기', () => _share(a['link_url'] as String?)))
        ..add(_gap);
    }
    out.addAll(_review(a, 'owner'));
    return out;
  }

  /// [맞아요]/[달라요]/[고치기] — 사장님·알바생 같은 규칙
  List<Widget> _review(Map a, String me) {
    final oc = a['open_correction'] as Map?;
    final r = _rec;
    final out = <Widget>[];
    if (oc != null && oc['by_side'] != me) {
      out
        ..add(Text(oc['status'] == 'disputed' ? '확인 중이에요. 고친 값이 맞으면 [맞아요]' : '상대가 고친 값이 맞나요?', style: AppTextStyles.h3))
        ..add(_gap)
        ..add(
          oc['status'] == 'open'
              ? _pair(_outline('달라요', () => _answerCorr(oc, false)), _primary('맞아요', () => _answerCorr(oc, true)))
              : _primary('맞아요', () => _answerCorr(oc, true)),
        )
        ..add(_gap);
    } else if (oc != null) {
      out.add(
        _note(
          oc['status'] == 'disputed' ? '상대가 달라요라고 했어요. 일치하는 시간까지는 인정되고, 차이만 확인 중이에요.' : '상대 확인을 기다려요. 맞다고 하면 반영돼요.',
        ),
      );
    } else if (r['in_at'] != null && r['out_at'] != null) {
      if (r['${me}_ok_at'] == null) {
        out
          ..add(
            _primary(
              '기록이 맞아요',
              () => _run(() async {
                final res = await AriService.confirm(widget.id, (r['version'] as num).toInt());
                // 사장님 [맞아요] = 근무 완료(서버 completed, 12-06 §0 '[확인] 하나')
                return res['completed'] == true ? '근무를 마쳤어요.' : '맞아요를 남겼어요.';
              }),
            ),
          )
          ..add(_gap);
      } else {
        out.add(_note(r['state'] == 'confirmed' ? '양쪽이 확인했어요.' : '맞아요를 눌렀어요. 상대 확인을 기다려요.'));
      }
    }
    if (!(oc != null && oc['by_side'] == me && oc['status'] == 'open')) out.add(_outline('고치기', _correct));
    return out;
  }

  Future<void> _answerCorr(Map oc, bool agree) => _run(() async {
    final r = await AriService.answerCorrection((oc['id'] as num).toInt(), agree);
    if (!agree) return '달라요를 남겼어요. 일치하는 시간까지는 인정돼요.';
    // 양쪽 확인 여부는 서버 both_ok 그대로(다른 칸이 그사이 바뀌었으면 다시 [맞아요])
    return r['both_ok'] == true ? '고친 값으로 양쪽 확인됐어요.' : '고친 값을 반영했어요. 다른 기록이 바뀌어서 양쪽이 다시 [맞아요]를 눌러 주세요.';
  });

  Widget _history(List list) {
    const st = {'open': '확인 대기', 'disputed': '확인 중', 'agreed': '반영', 'superseded': '새로 고쳐서 대체'};
    return TossCard(
      title: '고친 기록',
      children: [
        for (final c in list.whereType<Map>())
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c['by_side'] == 'owner' ? '사장님' : '직원'} · ${st[c['status']] ?? ''} · ${ariHm(c['created_at'])}',
                  style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
                ),
                Text('이유: ${c['reason']}', style: AppTextStyles.body2),
                for (final d in ariChanges(c)) Text(d, style: AppTextStyles.body2),
              ],
            ),
          ),
      ],
    );
  }
}

/// 정정 전 → 후 바뀐 줄만
List<String> ariChanges(Map c) {
  final b = (c['before'] as Map?) ?? const {}, f = (c['after'] as Map?) ?? const {};
  return [
    if (b['in_at'] != f['in_at']) '출근 ${ariHm(b['in_at'])} → ${ariHm(f['in_at'])}',
    if (b['out_at'] != f['out_at']) '퇴근 ${ariHm(b['out_at'])} → ${ariHm(f['out_at'])}',
    if (b['break_min'] != f['break_min']) '쉰 시간 ${ariBreak(b['break_min'])} → ${ariBreak(f['break_min'])}',
  ];
}

/// 근무 한 건 기록 카드 — 출근·퇴근·쉰 시간, 찍힌 길, 일치/확인 중 시간, 누가 확인할 차례
class AriRecordCard extends StatelessWidget {
  final Map a;
  final List punches;
  final bool owner;
  final VoidCallback? onTap;
  const AriRecordCard({super.key, required this.a, this.punches = const [], required this.owner, this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = (a['record'] as Map?) ?? const {};
    final slot = (a['slot'] as Map?) ?? const {};
    final staff = (a['staff'] as Map?) ?? const {};
    final state = '${a['state'] ?? r['state']}'; // 배정 state가 있으면 그것(못 와요·대타 찾는 중·닫힘)
    final tone = switch (state) {
      'confirmed' => TossBadgeTone.green,
      'finding' => TossBadgeTone.blue,
      'cant_come' || 'disputed' || 'needs_check' => TossBadgeTone.orange,
      _ => TossBadgeTone.neutral,
    };
    final m = (r['minutes'] as Map?) ?? const {};
    final agreed = (m['agreed'] as num?)?.toInt();
    final pending = (m['pending'] as num?)?.toInt() ?? 0;
    final next = switch (r['next']) {
      'owner' => owner ? '내 확인 차례' : '사장님 확인 차례',
      'worker' => owner ? '직원 확인 차례' : '내 확인 차례',
      'both' => '둘 다 확인 차례',
      _ => null,
    };
    final oc = a['open_correction'] as Map?;

    List<Widget> punchLines(String kind) => [
      for (final p in punches.whereType<Map>().where((p) => p['kind'] == kind))
        Text(
          [
            if (p['stated_at'] != null) ...[
              '${ariHm(p['server_at'])}에 적음',
              '적어 준 시각 ${ariHm(p['stated_at'])}',
            ] else
              ariHm(p['server_at']),
            ariMethodLabel[p['method']] ?? '${p['method']}',
            if (p['method'] != 'owner') p['side'] == 'owner' ? '사장님' : '본인',
          ].join(' · '),
          style: AppTextStyles.caption,
        ),
    ];

    Widget row(String label, String value, [List<Widget> sub = const []]) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 64, child: Text(label, style: AppTextStyles.body2)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(value, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)), ...sub],
            ),
          ),
        ],
      ),
    );

    final card = TossCard(
      title: owner ? '${staff['name'] ?? ''}' : '${a['company_name'] ?? ''}',
      action: Padding(
        padding: const EdgeInsets.only(right: 12),
        // 사장님 꼬리표는 '확정 → 출근함'(12-06 아리 정리). 알바생 말은 그대로
        child: TossBadge(
          (owner ? const {'before': '확정', 'working': '출근함', 'needs_check': '끝남', 'waiting': '끝남', 'confirmed': '끝남'}[state] : null) ??
              ariStateLabel[state] ??
              state,
          tone: tone,
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Text(
            // 장소: 대타 부탁 받은 사람은 어디로 가는지 몰랐다(교차 검토 #5)
            '${ariWhen(slot)}${'${slot['place'] ?? ''}'.trim().isEmpty ? '' : ' · ${slot['place']}'}${owner ? ' · ${ariAnswerLabel[a['answer']] ?? ''}' : ''}${a['status'] == 'closed' ? ' · 닫힘' : ''}',
            style: AppTextStyles.body2,
          ),
        ),
        row('출근', ariHm(r['in_at']), punchLines('in')),
        row('퇴근', ariHm(r['out_at']), punchLines('out')),
        row('쉰 시간', ariBreak(r['break_min'])),
        if (agreed != null && (agreed > 0 || pending > 0))
          row('일한 시간', pending > 0 ? '${ariMinutes(agreed)} 일치 · ${ariMinutes(pending)} 확인 중' : ariMinutes(agreed)),
        if (next != null && !owner) row('확인', next), // 사장님은 [기록이 맞아요] 버튼이 곧 이 말
        if (oc != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 6, 20, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${oc['by_side'] == 'owner' ? '사장님' : '직원'}이 고쳤어요 · ${oc['status'] == 'disputed' ? '확인 중' : '확인 대기'}',
                  style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
                ),
                Text('이유: ${oc['reason']}', style: AppTextStyles.body2),
                for (final d in ariChanges(oc)) Text(d, style: AppTextStyles.body2),
              ],
            ),
          ),
      ],
    );
    return onTap == null ? card : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

/// 1분 단위 시각 고르기. [requireTouch]면 바퀴를 돌리기 전엔 [고르기]가 꺼져 있다(미리 골라 두지 않기).
Future<String?> _pickHm(
  BuildContext context, {
  required String title,
  String? initial,
  String? hint,
  bool requireTouch = false,
}) {
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  final init =
      initial == null
          ? DateTime(2000, 1, 1, now.hour, now.minute)
          : DateTime(2000, 1, 1, int.parse(initial.substring(0, 2)), int.parse(initial.substring(3, 5)));
  var picked = init;
  var touched = !requireTouch;
  String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => AppSheetFrame(
                title: title,
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hint != null) Text(hint, style: AppTextStyles.body2),
                    SizedBox(
                      height: 200,
                      child: CupertinoDatePicker(
                        mode: CupertinoDatePickerMode.time,
                        initialDateTime: init,
                        onDateTimeChanged: (d) => set(() => (picked = d, touched = true)),
                      ),
                    ),
                  ],
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: touched ? '${hm(picked)}로 적기' : '시각을 돌려 골라 주세요',
                  onConfirm: touched ? () => Navigator.pop(ctx, hm(picked)) : null,
                ),
              ),
        ),
  );
}

Future<int?> _askMinutes(BuildContext context, String title) {
  final ctl = TextEditingController();
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, set) => AppSheetFrame(
                title: title,
                body: TextField(
                  controller: ctl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => set(() {}),
                  decoration: const InputDecoration(suffixText: '분', hintText: '예) 45'),
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: '남기기',
                  onConfirm: (int.tryParse(ctl.text) ?? 0) < 1 ? null : () => Navigator.pop(ctx, int.parse(ctl.text)),
                ),
              ),
        ),
  );
}
