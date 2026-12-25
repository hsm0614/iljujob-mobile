import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_toss.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../../widget/picker_sheets.dart';
import '../widgets/albailju_common.dart';
import '../screens/mypagescreen/inquiry_screen.dart';
import 'ari_attendance_ui.dart';
import 'ari_guide.dart';
import 'my_work_section.dart' show ariBigTime, ariTrack;
import 'ari_owner_screens.dart' show AriReplaceScreen, shareAriLink;

/// 아리 근무 한 건(#419) — 사장님·알바생 같은 화면. 사장님 응답에만 link_url이 있어 그걸로 쪽을 가린다.
/// 기록(출근·퇴근·쉰 시간). 확인은 사장님 [기록이 맞아요] 하나, 고칠 것은 '기록이 틀려요' 뒤에(12-06 대표).
class AriAssignmentScreen extends StatefulWidget {
  final int id;

  /// 휴대폰 카메라로 사장님 QR을 찍어 앱이 열렸을 때 — 열리자마자 이 QR로 찍는다
  final String? qr;
  final String? qrKind;
  /// 채팅 [확인]에서 열었다 — 사장님 [기록이 맞아요]로 근무가 끝나면 채팅으로 바로 돌아간다(평가 줄이 거기 있다)
  final bool fromChat;
  final bool editMissingOut;
  /// 아리가 화면에서 대신 적는 중(12-11) — 열리면 고치기 시트를 열어 채운다
  final AriGuide? guide;
  const AriAssignmentScreen({super.key, required this.id, this.qr, this.qrKind, this.fromChat = false, this.editMissingOut = false, this.guide});

  @override
  State<AriAssignmentScreen> createState() => _AriAssignmentScreenState();
}

/// albailju://ari/punch?qr=… — 알바생 앱이면 근무를 찾아 QR로 찍는다
Future<void> openAriQrLink(NavigatorState? nav, Uri uri) async {
  final code = uri.queryParameters['qr'];
  if (nav == null || code == null || code.isEmpty) return;
  void say(String m) => ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(SnackBar(content: Text(m)));
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString('userType') != 'worker') return say('알바생 앱에서 찍어 주세요.');
  Map? found;
  try {
    final today = ariTodayYmd();
    final yesterday = ariTodayYmd(DateTime.now().toUtc().subtract(const Duration(days: 1)));
    found =
        (await AriService.me()).where((a) {
          final r = a['record'] as Map;
          return a['status'] == 'active' &&
              a['answer'] != 'no' &&
              r['out_at'] == null &&
              [today, yesterday].contains((a['slot'] as Map)['work_date']);
        }).firstOrNull;
  } catch (e) {
    return say('$e');
  }
  final a = found;
  if (a == null) return say('오늘 근무를 찾지 못했어요.');
  final kind = (a['record'] as Map)['in_at'] == null ? 'in' : 'out';
  nav.push(MaterialPageRoute(builder: (_) => AriAssignmentScreen(id: (a['id'] as num).toInt(), qr: code, qrKind: kind)));
}

class _AriAssignmentScreenState extends State<AriAssignmentScreen> {
  Map<String, dynamic>? _a;
  String? _error;
  bool _busy = false;
  bool _fixOpen = false; // 사장님 '기록이 틀려요'를 눌러 대신 적기·고치기를 펼쳤나

  bool get _owner => _a?['link_url'] != null;
  Map get _rec => (_a?['record'] as Map?) ?? const {};
  Map get _slot => (_a?['slot'] as Map?) ?? const {};
  List get _punches => (_a?['punches'] as List?) ?? const [];

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('ari_assignment');
    _load().then((_) {
      if (!mounted) return;
      if (widget.editMissingOut && _owner && _a?['missing_out'] == true && _a?['open_correction'] == null) {
        _correct(missingOut: true);
      }
      final g = widget.guide;
      if (g != null && g.going) {
        if (_a == null || !_owner) {
          g.quit('근무를 못 불러왔어요. 다시 말해 주세요');
        } else if (_a?['open_correction'] != null) {
          g.quit('이 기록은 이미 확인을 기다리고 있어요');
        } else {
          _correct(missingOut: _a?['missing_out'] == true && g.args['in'] == null, guide: g);
        }
      }
      if (widget.qr != null && _a != null) _punch(widget.qrKind ?? 'in', method: 'qr', qr: widget.qr);
    });
  }

  @override
  void dispose() {
    widget.guide?.end();
    super.dispose();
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
      if (!_owner && kind == 'out') return ariClockOutMessage(r);
      return r['already'] == true ? '이미 $hm에 $word했어요.' : '$hm $word을 남겼어요.';
    });
    // QR로 퇴근했으면 쉰 시간만 이어서 묻는다(시트 하나)
    if (!_owner && kind == 'out' && fresh && mounted && _rec['out_at'] != null && _rec['break_min'] == null && ariNeedsBreak(_slot)) {
      if (await _askAriBreak(context, widget.id)) await _load();
    }
  }

  /// 알바생 [퇴근했어요] — 채팅 위 줄과 같은 길(showAriClockOut)
  Future<void> _clockOut() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await showAriClockOut(context, widget.id);
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false); // 중간에 실패해도 버튼이 잠긴 채로 두지 않는다
    }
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
    if (await _askAriBreak(context, widget.id)) await _load();
  }

  /// 공고로 잡힌 근무(채팅 근무 카드에서 온 배정)는 갈게요·못 가요·대타·출퇴근을 채팅에서 한다(묶음 2a, 서버 409 USE_WORK_CONFIRMATION)
  bool get _fromJob => _a?['confirmation_id'] != null;

  Future<void> _openWorkChat() async {
    final a = _a;
    if (a == null) return;
    if (!await openAriWorkChat(context, a, owner: _owner) && mounted) _say('채팅 목록에서 이 가게 채팅을 열어 주세요.');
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
            subtitle: '사장님께 바로 알려요. 결근으로 남지 않아요.',
            closeButton: false,
            body: TextField(
              controller: ctl,
              maxLength: 100,
              decoration: const InputDecoration(labelText: '이유(선택)', hintText: '예) 몸이 안 좋아요'),
            ),
            bottom: ariButtonTheme(ctx, AppSheetFrame.actions(
              cancelLabel: '닫기',
              onCancel: () => Navigator.pop(ctx, false),
              confirmLabel: '못 가요',
              onConfirm: () => Navigator.pop(ctx, true),
            )),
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
      final ok = await showAriChoiceSheet(
        context,
        title: '못 간다고 할까요?',
        message: '사장님께 알려요. 결근으로 남지 않아요.',
        cancelLabel: '닫기',
        confirmLabel: '못 가요',
      );
      if (ok != true) return;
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
      hint: '알바생에게 바로 보여요.',
      initial: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
    );
    if (hm == null) return;
    await _punch(kind, at: ariAt(_slot, hm));
  }

  Future<void> _share(String? link) async {
    if (link != null) await shareAriLink(context, link, '${_a?['company_name']} · ${ariWhen(_slot)} 근무 확인 링크예요.');
  }

  Future<void> _correct({bool missingOut = false, AriGuide? guide}) async {
    final body = await _correctSheet(missingOut, guide);
    if (body == null || !mounted) return guide?.end();
    String? link;
    final ok = await _run(() async {
      final r = await AriService.correct(widget.id, {
        ...body,
        if (guide != null) ...{'source': 'ari', 'ari_summary': '${guide.name}님 출퇴근을 적었어요'}, // '아리가 한 일'에 남는다
      });
      link = r['link_url'] as String?;
      return '정정 요청을 보냈어요. ${_owner ? '알바생' : '사장님'}이 동의하면 바뀌어요.';
    });
    ok ? guide?.saved() : guide?.end();
    if (link != null && mounted) {
      final send = await showAriChoiceSheet(
        context,
        title: '링크를 보내 주세요',
        message: '앱이 없는 분이라 링크로 확인해요.',
        cancelLabel: '나중에',
        confirmLabel: '링크 보내기',
      );
      if (send == true) await _share(link);
    }
  }

  Future<Map<String, dynamic>?> _correctSheet(bool missingOut, [AriGuide? guide]) {
    final origIn = _rec['in_at'] == null ? null : ariHm(_rec['in_at']);
    final origOut = _rec['out_at'] == null ? null : ariHm(_rec['out_at']);
    final origBreak = _rec['break_min'] == null ? '' : '${_rec['break_min']}';
    String? inHm = origIn, outHm = origOut;
    final breakCtl = TextEditingController(text: origBreak);
    final reasonCtl = TextEditingController();
    var filling = false;
    // 아리가 채운다 — 저장은 하지 않고 [확인 요청]·[고치기] 앞에서 멈춘다
    Future<void> fill(BuildContext ctx, StateSetter set) async {
      final g = guide!;
      await g.wait(700);
      for (final (key, at) in [('in', g.args['in']), ('out', g.args['out'])]) {
        if (at == null) continue;
        if (!await g.tap('fix_$key') || !ctx.mounted) return;
        set(() => key == 'in' ? inHm = '$at' : outHm = '$at');
        await g.wait(500);
      }
      if (!missingOut) {
        if (!await g.tap('fix_reason')) return;
        final empty = [if (origIn == null && g.args['in'] != null) '출근', if (origOut == null && g.args['out'] != null) '퇴근'];
        final why = empty.isEmpty ? '찍힌 시간이 달라서 고쳤어요' : '${empty.join('·')} 기록이 비어 있어서 적었어요';
        for (var i = 1; i <= why.length; i++) {
          if (!g.going || !ctx.mounted) return;
          set(() => reasonCtl.text = why.substring(0, i));
          await g.wait(45);
        }
      }
      if (ctx.mounted) g.ready();
    }

    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, set) {
              if (guide != null && !filling) {
                filling = true;
                WidgetsBinding.instance.addPostFrameCallback((_) => fill(ctx, set));
              }
              Widget timeRow(String label, String? v, ValueChanged<String> on) => TossRow(
                label: label,
                trailing: tossValue(v ?? '비어 있어요', color: v == null ? AppColors.textTertiary : AppColors.textPrimary),
                onTap: () async {
                  final hm = await _pickHm(ctx, title: missingOut ? '퇴근 시간' : '$label 시각', initial: v);
                  if (hm != null) set(() => on(hm));
                },
              );
              final newBreak = int.tryParse(breakCtl.text.trim()) ?? (_rec['break_min'] as num?)?.toInt();
              final diff = [
                if (inHm != origIn && inHm != null) ('출근', origIn ?? '없음', inHm!),
                if (outHm != origOut && outHm != null) ('퇴근', origOut ?? '없음', outHm!),
                if (breakCtl.text.trim() != origBreak && breakCtl.text.trim().isNotEmpty)
                  ('쉰 시간', _rec['break_min'] == null ? '없음' : ariBreak(_rec['break_min']), ariBreak(newBreak)),
              ];
              int? worked(String? i, String? o, int? b) => i == null || o == null || b == null
                  ? null
                  : ariWorkedMin(_kstIso(ariAt(_slot, i)), _kstIso(ariAt(_slot, o)), b);
              final before = worked(origIn, origOut, (_rec['break_min'] as num?)?.toInt());
              final after = worked(inHm, outHm, newBreak);
              final bad = after != null && after <= 0; // 퇴근이 출근보다 빠르거나 쉰 시간이 더 길다
              return AppSheetFrame(
                title: missingOut ? '퇴근 시간' : '근무시간 정정',
                subtitle: keepWords('${_owner ? '알바생' : '사장님'}이 동의하면 바뀌어요. 그 전까진 지금 기록이 그대로예요.'),
                bodyPadding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!missingOut) AriSpot('fix_in', child: timeRow('출근', inHm, (v) => inHm = v)),
                    AriSpot('fix_out', child: timeRow(missingOut ? '퇴근 시간' : '퇴근', outHm, (v) => outHm = v)),
                    if (!missingOut) Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: TextField(
                        controller: breakCtl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => set(() {}),
                        decoration: const InputDecoration(labelText: '쉰 시간(분)', hintText: '못 쉬었으면 0'),
                      ),
                    ),
                    if (!missingOut) Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: AriSpot('fix_reason', child: TextField(
                        controller: reasonCtl,
                        maxLength: 300,
                        onChanged: (_) => set(() {}),
                        decoration: const InputDecoration(labelText: '정정 이유(꼭 적어 주세요)', hintText: '예) 퇴근 버튼을 늦게 눌렀어요'),
                      )),
                    ),
                    if (!missingOut && diff.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
                        child: Column(children: [
                          for (final (label, a, b) in [
                            ...diff,
                            if (before != null && after != null && before != after && !bad) ('일한 시간', ariWorkTime(before), ariWorkTime(after)),
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                Text(label, style: AppTextStyles.body2),
                                const SizedBox(width: 12),
                                Expanded(child: Text(keepWords('$a → $b'), textAlign: TextAlign.right, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700))),
                              ]),
                            ),
                        ]),
                      ),
                    if (!missingOut && bad)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: Text('퇴근이 출근보다 늦어야 해요. 시각을 다시 봐 주세요.', style: AppTextStyles.body2.copyWith(color: AppColors.error)),
                      ),
                  ],
                ),
                bottom: AriSpot('fix_ok', child: AppSheetFrame.actions(
                  confirmLabel: missingOut ? '확인 요청' : '정정 요청 보내기',
                  onConfirm:
                      (missingOut ? outHm == null : reasonCtl.text.trim().isEmpty || diff.isEmpty || bad)
                          ? null
                          : () => Navigator.pop(ctx, <String, dynamic>{
                            if (inHm != origIn && inHm != null) 'in_at': ariAt(_slot, inHm!),
                            if (outHm != origOut && outHm != null) 'out_at': ariAt(_slot, outHm!),
                            if (breakCtl.text.trim() != origBreak && breakCtl.text.trim().isNotEmpty)
                              'break_min': int.parse(breakCtl.text.trim()),
                            'reason': missingOut ? '퇴근 시간 누락' : reasonCtl.text.trim(),
                            'version': _rec['version'],
                          }),
                )),
              );
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final parts = a == null ? (notes: const <Widget>[], buttons: const <Widget>[]) : _parts(a);
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AlbailjuAppBar(
        title: a == null ? '아리' : (_owner ? '출퇴근 기록' : '내 출퇴근'),
      ),
      body: a == null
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
                  padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
                  children: [
                    // 기록 한 장 + 그 아래 상태 한 줄. 버튼은 화면 아래 띠에(12-06 대표 '출퇴근 화면 디자인')
                    AriRecordCard(a: a, owner: _owner, footer: parts.notes, onChat: _openWorkChat),
                    if (((a['corrections'] as List?) ?? const []).isNotEmpty) _history(a['corrections'] as List),
                  ],
                ),
              ),
      bottomNavigationBar:
          parts.buttons.isEmpty
              ? null
              : AppBottomBar(
                child: AbsorbPointer(
                  absorbing: _busy,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, b) in parts.buttons.indexed) ...[if (i > 0) const SizedBox(height: 8), b],
                    ],
                  ),
                ),
              ),
    );
  }

  /// 단계 목록을 상태 줄(기록 아래)과 버튼(아래 띠)으로 나눈다
  ({List<Widget> notes, List<Widget> buttons}) _parts(Map a) {
    // 퇴근 누락이어도 퇴근 버튼은 그대로 둔다(12-06 대표 "막지 말아봐") — 안내와 [퇴근 시간 적기]만 더한다
    final actions = [
      if (a['missing_out'] == true) ...[
        _note('퇴근 시간이 비었어요', strong: true),
        if (a['open_correction'] == null) _link('퇴근 시간 적기', () => _correct(missingOut: true)),
      ],
      ..._owner ? _ownerActions(a) : _workerActions(a),
    ];
    final all = actions.where((w) => !identical(w, _gap));
    return (notes: all.whereType<_Note>().toList(), buttons: all.where((w) => w is! _Note).toList());
  }

  // 아래 띠 버튼은 시트 버튼과 같은 52
  Widget _primary(String label, VoidCallback onTap) => AppPrimaryButton(label: label, onPressed: onTap);
  Widget _outline(String label, VoidCallback onTap) => AppGrayButton(label: label, onPressed: onTap, height: 52);
  Widget _pair(Widget left, Widget right) =>
      Row(children: [Expanded(child: left), const SizedBox(width: 8), Expanded(flex: 2, child: right)]);
  /// 보조 길은 글자 링크(회색) — 주 버튼 하나만 눈에 띄게
  Widget _link(String label, VoidCallback onTap) => Center(child: AppTextLink(label, onPressed: onTap, gray: true));
  Widget _note(String s, {bool strong = false}) => _Note(s, strong: strong);
  static const _gap = SizedBox(height: 10);

  /// 출근만 남은 채 예정 퇴근을 지난 분(12시간 안). 아니면 0
  int _lateMin() {
    final start = DateTime.tryParse('${_rec['in_at']}');
    if (start == null || _rec['out_at'] != null || _slot['end_time'] == null) return 0;
    final end = DateTime.parse(_kstIso(ariAt(_slot, '${_slot['end_time']}')));
    final m = DateTime.now().toUtc().difference(end).inMinutes;
    return m > 0 && m < 720 ? m : 0;
  }

  List<Widget> _workerActions(Map a) {
    final steps = ariWorkerSteps(a, _punches);
    final out = <Widget>[];
    if (a['replaces_id'] != null && a['answer'] == 'yes' && a['status'] == 'active') {
      out.add(_note('대신 가기로 했어요. 못 가게 되면 사장님께 직접 알려 주세요.')); // ACCEPTED_LOCKED: 앱에선 못 바꿈
    }
    // 공고 근무는 출근·퇴근이 채팅 위 [출근 확인] → [퇴근했어요] 한 길(12-06 대표). 여기선 안내만
    if (_fromJob && (steps.contains(AriStep.punchIn) || steps.contains(AriStep.punchOut))) {
      out
        ..add(_note('출근·퇴근은 채팅에서 남겨요.'))
        ..add(_outline('채팅 열기', _openWorkChat))
        ..add(_gap);
    }
    for (final s in steps) {
      switch (s) {
        case AriStep.closed:
          out.add(_note('이 근무는 닫혔어요. 다른 분이 맡았거나 부탁이 끝났어요.'));
        case AriStep.declined:
          out.add(_note('못 간다고 답했어요. 사장님께 알렸어요.'));
        case AriStep.cancel:
          out
            ..add(_note(_fromJob ? '공고로 잡힌 근무예요. 못 가게 되면 채팅에서 알려 주세요.' : '갈게요로 답했어요.'))
            ..add(_outline(_fromJob ? '채팅 열기' : '못 가게 됐어요', _cancel))
            ..add(_gap);
        case AriStep.answer:
          out
            ..add(_note(a['replaces_id'] != null ? '대신 오실 수 있어요?' : '이 근무 오실 수 있어요?', strong: true))
            ..add(_pair(_outline('못 가요', () => _answer(false)), _primary('갈게요', () => _answer(true))))
            ..add(_gap);
        case AriStep.punchIn when !_fromJob:
          out
            ..add(_primary('출근했어요', () => _punch('in', method: 'app')))
            ..add(_gap);
        case AriStep.punchOut when !_fromJob:
          out
            ..add(_primary('퇴근했어요', _clockOut))
            ..add(_gap);
        case AriStep.punchIn || AriStep.punchOut:
          break;
        case AriStep.askStart:
          out
            ..add(_primary('몇 시부터 일했는지 적기', _askStart))
            ..add(_gap);
        case AriStep.askBreak:
          out
            ..add(_primary('쉰 시간 답하기', _askBreak))
            ..add(_gap);
        case AriStep.review when _rec['owner_ok_at'] != null && a['open_correction'] == null:
          out.add(_note('근무가 끝났어요.'));
        case AriStep.review:
          // [네, 맞아요]는 내 확인만 남긴다(worker_ok_at). 근무가 끝나는 건 지금처럼 사장님 [기록이 맞아요]
          final corr = _corrections(a, 'worker');
          if (corr != null) {
            out.addAll(corr);
          } else if (_rec['worker_ok_at'] != null) {
            out
              ..add(_note('기록이 맞다고 알렸어요. 사장님이 확인하면 끝나요.'))
              ..add(_link('시간 정정 요청하기', _correct));
          } else if (_rec['in_at'] != null && _rec['out_at'] != null) {
            // 둘 다 같은 무게 — 어느 쪽도 부추기지 않는다
            out
              ..add(_note('실제로 일한 시간이 맞나요?', strong: true))
              ..add(Row(children: [
                Expanded(child: _outline('시간이 달라요', _correct)),
                const SizedBox(width: 8),
                Expanded(child: _outline('네, 맞아요', _workerOk)),
              ]));
          } else {
            out.add(_outline('시간이 달라요', _correct));
          }
      }
    }
    final late = _lateMin();
    if (late >= 10) {
      out.insert(0, _note('예정보다 ${ariMinutes(late)} 지났어요. 일이 먼저 끝났다면 퇴근을 남긴 뒤 실제 시각으로 정정해 주세요.'));
    }
    if (out.isEmpty) out.add(_note('근무일에 채팅에서 [출근 확인]을 눌러 주세요.'));
    return out;
  }

  List<Widget> _ownerActions(Map a) {
    final staff = (a['staff'] as Map?) ?? const {};
    final mine = _punches.whereType<Map>().where((p) => p['side'] == 'owner');
    final offers = ((a['offers'] as List?) ?? const []).whereType<Map>().toList();
    final r = _rec;
    final out = <Widget>[];
    // 사장님 [기록이 맞아요] 뒤 = 근무 끝(서버 completed). 고칠 버튼 없음
    // 채팅 밖(홈 한 줄)에서 열었으면 평가하러 채팅으로 — 공고로 뽑은 알바생만(직원 근무표는 채팅 없음)
    if (r['owner_ok_at'] != null && a['open_correction'] == null) {
      return [_note('근무가 끝났어요.'), if (!widget.fromChat && _fromJob) _outline('채팅에서 평가하기', _openWorkChat)];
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
    // 아리에게 맡기기(12-08): 끝났는데 퇴근이 비었으면 아리가 알바생에게 묻는다(사장님이 누름). 기록은 알바생이 적고 사장님이 확인
    final agent = a['agent_missing'];
    if (agent != null && agent != 'off' && r['in_at'] != null && r['out_at'] == null &&
        a['open_correction'] == null && !const {'before', 'working'}.contains(r['state'])) {
      out
        ..add(a['missing_asked_at'] != null
            ? _note('아리가 ${ariHm(a['missing_asked_at'])}에 퇴근 시각을 물어봤어요. 답이 오면 여기서 확인해요.')
            : staff['has_app'] == true
            ? _primary('아리가 퇴근 시각 물어보기', _askMissing)
            : _note('앱이 없는 분이라 아리가 물어볼 수 없어요. 링크를 보내 주세요.'))
        ..add(_gap);
    }
    if (r['worker_ok_at'] != null && r['owner_ok_at'] == null && a['open_correction'] == null) {
      out.add(_note('알바생이 이 기록이 맞다고 했어요.'));
    }
    final corr = _corrections(a, 'owner');
    if (corr != null) return out..addAll(corr); // 열린 정정이 있으면 그 답이 먼저 — 새로 고치기는 겹쳐 두지 않는다
    if (r['in_at'] != null && r['out_at'] != null) {
      out
        ..add(_primary('기록이 맞아요', _confirm))
        ..add(_gap);
    }
    // 대신 적기·고치기는 '기록이 틀려요' 뒤로. 기록이 빈 채 끝난 근무(needs_check)는 고칠 것뿐이라 바로 보인다
    // 이미 찍힌 시각은 다시 '대신 적기'로 묻지 않는다 — 틀렸으면 [고치기](12-07 대표 "버튼·UI 별로")
    final needIn = a['status'] == 'active' && r['in_at'] == null && !mine.any((p) => p['kind'] == 'in');
    final needOut = a['status'] == 'active' && r['out_at'] == null && !mine.any((p) => p['kind'] == 'out');
    final ownOpen = (a['open_correction'] as Map?)?['by_side'] == 'owner' && a['open_correction']['status'] == 'open';
    if (_fixOpen || r['state'] == 'needs_check') {
      // 빈 시각 적기가 주 버튼(파랑) 하나, 고치기는 회색 글자
      if (needIn && needOut) {
        out.add(_pair(_outline('출근 시각 적기', () => _ownerPunch('in')), _primary('퇴근 시각 적기', () => _ownerPunch('out'))));
      } else if (needIn || needOut) {
        out.add(_primary(needIn ? '출근 시각 적기' : '퇴근 시각 적기', () => _ownerPunch(needIn ? 'in' : 'out')));
      }
      if (!ownOpen) {
        out.add(needIn || needOut ? _link('찍힌 시간 고치기', _correct) : _primary('시간 고치기', _correct));
      }
    } else if (needIn || needOut || !ownOpen) {
      out.add(_link('기록이 틀려요', () => setState(() => _fixOpen = true)));
    }
    // 공고로 뽑은 알바생(근무 카드에 붙음)은 앱으로 지원한 사람 — 링크 안내는 직원 근무표만(12-06 시험)
    if (staff['has_app'] != true && a['confirmation_id'] == null) {
      out
        ..add(_note('앱이 없는 분이라 링크로 답해요.'))
        ..add(_link('확인 링크 보내기', () => _share(a['link_url'] as String?)));
    }
    return out;
  }

  Future<void> _workerOk() => _run(() async {
    await AriService.confirm(widget.id, _rec);
    return '기록이 맞다고 사장님께 알렸어요.';
  });

  /// 상대가 답이 없을 때 — 근무일·가게를 적어 둔 1:1 문의(보내기는 본인이)
  Future<void> _inquiry() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => InquiryScreen(
        title: '근무시간 정정 요청',
        content: '근무일: ${ariWhen(_slot)}\n'
            '${_owner ? '직원: ${(_a?['staff'] as Map?)?['name'] ?? ''}' : '가게: ${_a?['company_name'] ?? ''}'}\n\n'
            '정정 요청에 답이 없어요. 확인 부탁드려요.',
      ),
    ),
  );

  Future<void> _askMissing() => _run(() async {
    await AriService.askMissing(widget.id);
    return '아리가 알바생에게 퇴근 시각을 물어봤어요.';
  });

  /// 사장님 [기록이 맞아요] = 근무 끝(서버 completed, 12-06 §0 '[확인] 하나'). 채팅에서 왔으면 바로 채팅으로(평가 줄)
  Future<void> _confirm() async {
    var done = false;
    // 일정 밖 시간(일찍 옴·늦게 감)은 사장님이 넣어야 급여 시간에 더한다(시프티 기본 규칙, 12-06 대표)
    final pay = _rec['pay'] as Map?;
    final outside = (pay?['outside_min'] as num?)?.toInt() ?? 0;
    bool? include;
    if (outside > 0) {
      final pick = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => AppSheetFrame(
          title: '일정 밖 ${ariWorkTime(outside)}도 일했나요?',
          subtitle: keepWords(
            '예정은 ${_slot['start_time']}~${_slot['end_time']}, 기록은 ${ariHm(_rec['in_at'])}~${ariHm(_rec['out_at'])}예요.'
            '${_rec['worker_ok_at'] != null ? ' 알바생은 이 기록이 맞다고 했어요.' : ''}',
          ),
          bodyPadding: const EdgeInsets.only(bottom: 8),
          body: Column(mainAxisSize: MainAxisSize.min, children: [
            AppSheetTile(
              title: '네, 그 시간도 일했어요',
              subtitle: '급여 시간에 ${ariWorkTime(outside)}을 더해요',
              onTap: () => Navigator.pop(ctx, true),
            ),
            AppSheetTile(
              title: '아니요, 정정을 요청할게요',
              subtitle: '알바생이 동의해야 시간이 바뀌어요',
              onTap: () => Navigator.pop(ctx, false),
            ),
          ]),
        ),
      );
      // 바깥 누르기·뒤로 가기 = 답 안 함 → 확정하지 않고 기록 화면에 남는다(돈이 걸린 선택, 12-06 디자인 검토)
      if (!mounted || pick == null) return;
      if (!pick) return _correct();
      include = true;
    }
    await _run(() async {
      final res = await AriService.confirm(widget.id, _rec, includeOutside: include);
      done = res['completed'] == true;
      return done ? '근무를 마쳤어요.' : '확인했어요.';
    });
    if (done && widget.fromChat && mounted) Navigator.pop(context, true);
  }

  /// 열린 정정이 있으면 그 줄(상대가 고쳤으면 [달라요]/[맞아요], 내가 고쳤으면 기다림 안내). 없으면 null
  List<Widget>? _corrections(Map a, String me) {
    final oc = a['open_correction'] as Map?;
    if (oc == null) return null;
    final other = me == 'owner' ? '알바생' : '사장님';
    final disputed = oc['status'] == 'disputed';
    if (oc['by_side'] == me) {
      return [
        _note(disputed ? '$other이 시간이 다르다고 했어요.' : '$other 확인을 기다려요.', strong: true),
        _note(disputed ? '채팅으로 시간을 맞춘 뒤 다시 요청해 주세요. 지금 기록은 그대로예요.' : '동의하기 전까지 지금 기록이 그대로예요. 답이 늦어도 자동으로 바뀌지 않아요.'),
        if (disputed && _a?['confirmation_id'] != null) _primary('채팅으로 시간 맞추기', _openWorkChat),
        Row(children: [
          if (!disputed && _a?['confirmation_id'] != null) ...[
            Expanded(child: _outline('채팅 열기', _openWorkChat)),
            const SizedBox(width: 8),
          ],
          Expanded(child: _outline('1:1 문의하기', _inquiry)),
        ]),
        if (disputed) _link('다시 정정 요청하기', _correct),
      ];
    }
    return [
      _note(disputed ? '기록이 서로 달라요.' : '$other이 정정을 요청했어요.', strong: true),
      _note(disputed ? '채팅으로 시간을 맞춰 주세요. 동의하기 전까지 지금 기록이 그대로예요.' : '동의하면 요청한 시간으로 바뀌어요.'),
      if (!disputed) ...[
        _primary('요청대로 반영하기', () => _answerCorr(oc, true)),
        _link('시간이 달라요', () => _answerCorr(oc, false)),
      ] else ...[
        // 이미 다르다고 한 뒤다 — 대화가 먼저, 동의는 글자 링크에 한 번 더 묻는다(12-25 Codex)
        if (_a?['confirmation_id'] != null) ...[
          _primary('채팅으로 시간 맞추기', _openWorkChat),
          _outline('다시 정정 요청하기', _correct),
        ] else
          _primary('다시 정정 요청하기', _correct),
        _link('요청한 시간에 동의하기', () => _agreeDisputed(oc)),
      ],
    ];
  }

  Future<void> _agreeDisputed(Map oc) async {
    final changes = ariChanges(oc);
    final ok = await showAppSheet(context,
        title: '요청한 시간으로 바꿀까요?',
        message: changes.isEmpty ? '동의하면 지금 기록이 요청한 시간으로 바뀌어요.' : '${changes.join('\n')}\n동의하면 지금 기록이 바뀌어요.',
        cancelLabel: '취소',
        confirmLabel: '동의하고 바꾸기');
    if (ok && mounted) await _answerCorr(oc, true);
  }

  Future<void> _answerCorr(Map oc, bool agree) => _run(() async {
    await AriService.answerCorrection((oc['id'] as num).toInt(), agree);
    return agree ? '요청한 시간으로 바꿨어요.' : '시간이 다르다고 알렸어요. 지금 기록은 그대로예요.';
  });

  Widget _history(List list) {
    const st = {'open': '답 기다리는 중', 'disputed': '서로 달라요', 'agreed': '반영됨', 'superseded': '새 요청으로 바뀜'};
    return TossCard(
      title: '정정 내역',
      children: [
        for (final c in list.whereType<Map>())
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c['by_side'] == 'owner' ? '사장님' : '알바생'} · ${st[c['status']] ?? ''} · ${ariHm(c['created_at'])}',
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

/// 알바생 [퇴근했어요] 한 번 — 한 번 묻고(잘못 누름 막기) 퇴근을 남기고, 쉰 시간을 아직 안 적었으면 시트 한 장으로 묻는다
/// (12-06 대표 '근무 뒤 단계 줄이기'). 4시간 미만 근무는 쉰 시간을 묻지 않는다. 채팅 위 줄과 근무 화면이 같이 쓴다.
/// 퇴근이 남았으면(이미 남아 있었어도) true
Future<bool> showAriClockOut(BuildContext context, int assignmentId) async {
  final go = await showAriChoiceSheet(context, title: '지금 퇴근할까요?', cancelLabel: '아직이요', confirmLabel: '퇴근했어요');
  if (go != true || !context.mounted) return false;
  final m = ScaffoldMessenger.maybeOf(context);
  final Map<String, dynamic> r;
  try {
    r = await AriService.punch(assignmentId, 'out', method: 'app');
  } catch (e) {
    m?.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
  m?.showSnackBar(SnackBar(content: Text(ariClockOutMessage(r))));
  // 이미 답했으면 묻지 않는다(서버 BREAK_ALREADY)
  final a = await AriService.detail(assignmentId).then<Map?>((a) => a, onError: (_) => null);
  final rec = a?['record'] as Map?;
  if (rec != null && rec['break_min'] == null && ariNeedsBreak((a?['slot'] as Map?) ?? const {}) && context.mounted) {
    await _askAriBreak(context, assignmentId);
  }
  // 퇴근 축하 → 연속 기록(12-07 일주이 순간들). 못 불러오면 조용히 넘어간다(퇴근은 이미 남았다)
  if (r['already'] != true && context.mounted) {
    final done = await AriService.detail(assignmentId).then<Map?>((a) => a, onError: (_) => null);
    final me = await AriService.meSummary().then<Map?>((m) => m, onError: (_) => null);
    if (done != null && context.mounted) {
      HapticFeedback.lightImpact();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => _AriClockOutDone(a: done, streak: (me?['streak'] as Map?) ?? const {}),
        ),
      );
    }
  }
  return true;
}

/// 퇴근 축하: 신나서 깡충(0~5시 퇴근이면 졸린 일주이) · 일한 시간 · 쉰 시간은 답한 만큼만 · 연속 한 줄.
/// [좋아요] → 연속 기록(불꽃 숫자 +1, 이번 주 점). 돈은 아직 알바생 화면에 안 보인다(근무 칸 전체 열 때 켬)
class _AriClockOutDone extends StatefulWidget {
  final Map a;
  final Map streak;
  const _AriClockOutDone({required this.a, required this.streak});

  @override
  State<_AriClockOutDone> createState() => _AriClockOutDoneState();
}

class _AriClockOutDoneState extends State<_AriClockOutDone> {
  static const _flame = Color(0xFFFF8A1F);
  bool _streakStep = false;

  int get _count => (widget.streak['count'] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final rec = (widget.a['record'] as Map?) ?? const {};
    final out = DateTime.tryParse('${rec['out_at']}')?.toUtc().add(const Duration(hours: 9));
    final night = out != null && out.hour < 5;
    final work = (rec['work_min'] as num?)?.toInt() ?? 0;
    final brk = (rec['break_min'] as num?)?.toInt() ?? 0;
    return Scaffold(
      backgroundColor: night ? const Color(0xFFF4F6FB) : AppColors.bgCard,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
          child: Column(
            children: [
              const Spacer(),
              if (!_streakStep) ...[
                Iljui(
                  size: 140,
                  mood: night ? IljuiMood.sleepy : IljuiMood.happy,
                  motion: night ? IljuiMotion.none : IljuiMotion.jump,
                ),
                const SizedBox(height: 14),
                Text(night ? '늦게까지 수고했어요' : '수고했어요!', style: AppTextStyles.h1),
                const SizedBox(height: 4),
                Text(
                  '${widget.a['company_name'] ?? '가게'} · ${ariHm(rec['in_at'])}–${ariHm(rec['out_at'])}',
                  style: AppTextStyles.body2,
                ),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.border, width: 1.5),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Text('일한 시간', style: AppTextStyles.captionBold.copyWith(color: AppColors.textSecondary)),
                      const SizedBox(height: 2),
                      Text(
                        work > 0 ? ariMinutes(work) : '—',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [if (brk > 0) '답한 대로 쉰 $brk분 뺐어요', '사장님이 확인하면 기록이 확정돼요'].join(' · '),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                ),
                if (_count > 0) ...[
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.local_fire_department_rounded, color: _flame, size: 22),
                      const SizedBox(width: 4),
                      Text('$_count번 연속 약속 지켰어요', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: _flame)),
                    ],
                  ),
                ],
              ] else
                _streakView(),
              const Spacer(),
              if (night && !_streakStep)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('푹 쉬어요.', style: AppTextStyles.body2),
                ),
              AppPrimaryButton(
                height: 54,
                onPressed: () {
                  if (!_streakStep && _count > 0) return setState(() => _streakStep = true);
                  Navigator.pop(context);
                },
                label: _streakStep ? '확인' : night ? '잘 자요' : '좋아요',
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 불꽃 숫자가 하나 올라가고, 이번 주 나간 날에 불꽃 점. 근무 없는 날은 안 끊긴다
  Widget _streakView() {
    final days = ((widget.streak['week_days'] as List?) ?? const []).map((e) => '$e').toSet();
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    return Column(
      children: [
        const Icon(Icons.local_fire_department_rounded, color: _flame, size: 96),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: (_count - 1).toDouble(), end: _count.toDouble()),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => Text(
            '${v.round()}',
            style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w700, color: _flame, height: 1),
          ),
        ),
        const SizedBox(height: 4),
        const Text('번 연속 약속 지킴', style: AppTextStyles.h1),
        const SizedBox(height: 4),
        Text('잡힌 날 다 나갔어요. 사장님들이 이런 분을 다시 찾아요.', textAlign: TextAlign.center, style: AppTextStyles.body2),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border, width: 1.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 7; i++)
                    Builder(builder: (_) {
                      final on = days.contains(ariYmd(monday.add(Duration(days: i))));
                      return Column(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: on ? const Color(0xFFFFF1E2) : AppColors.bgMuted,
                              shape: BoxShape.circle,
                            ),
                            child: on ? const Icon(Icons.local_fire_department_rounded, color: _flame, size: 20) : null,
                          ),
                          const SizedBox(height: 4),
                          Text('월화수목금토일'[i], style: AppTextStyles.captionBold.copyWith(color: AppColors.textTertiary)),
                        ],
                      );
                    }),
                ],
              ),
              const SizedBox(height: 10),
              Text('근무 없는 날은 끊기지 않아요', style: AppTextStyles.caption),
            ],
          ),
        ),
      ],
    );
  }
}

/// 쉰 시간 시트: [30분] [못 쉼] [기타](분 입력). 남겼으면 true
Future<bool> _askAriBreak(BuildContext context, int assignmentId) async {
  final pick = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => AppSheetFrame(
          title: '실제로 얼마나 쉬었나요?',
          subtitle: keepWords('식사와 휴식 시간을 모두 더해 주세요.'),
          bodyPadding: const EdgeInsets.only(bottom: 8),
          // 고르기 시트 = 손가락 하나로 누르는 큰 줄(56)
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (v, label) in const [('none', '못 쉬었어요'), ('30', '30분'), ('other', '직접 적기')])
                AppSheetTile(
                  title: label,
                  trailing: v == 'other' ? const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary) : null,
                  onTap: () => Navigator.pop(ctx, v),
                ),
            ],
          ),
        ),
  );
  if (pick == null || !context.mounted) return false;
  final m = ScaffoldMessenger.maybeOf(context);
  int? minutes;
  if (pick == 'other') {
    minutes = await _askMinutes(context, '몇 분 쉬었어요?');
    if (minutes == null) return false;
  }
  try {
    await AriService.setBreak(assignmentId, pick, minutes);
    m?.showSnackBar(const SnackBar(content: Text('쉰 시간을 남겼어요.')));
    return true;
  } catch (e) {
    m?.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
}

String ariWon(num v) => v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// KST 'YYYY-MM-DD HH:mm'(서버에 보내는 모양) → 절대시각 ISO
String _kstIso(String kst) =>
    DateTime.parse('${kst.replaceFirst(' ', 'T')}:00Z').subtract(const Duration(hours: 9)).toIso8601String();

/// 출근~퇴근에서 쉰 시간을 뺀 분(서버와 같이 1분 미만은 버림). 하나라도 없으면 null
int? ariWorkedMin(Object? inAt, Object? outAt, Object? breakMin) {
  final i = DateTime.tryParse('${inAt ?? ''}'), o = DateTime.tryParse('${outAt ?? ''}');
  return i == null || o == null || breakMin is! num ? null : o.difference(i).inMinutes - breakMin.toInt();
}

/// 정정 요청 비교: 항목 · 지금 기록 · 요청 내용. 바뀌는 칸만 주황
class AriCorrectionTable extends StatelessWidget {
  final Map record, oc;
  const AriCorrectionTable({super.key, required this.record, required this.oc});

  @override
  Widget build(BuildContext context) {
    final before = (oc['before'] as Map?) ?? const {}, after = (oc['after'] as Map?) ?? const {};
    // 정정은 바꾼 칸만 반영한다 — 나머지는 지금 기록 그대로(서버 answerCorrection과 같은 규칙)
    Object? next(String k) => before[k] == after[k] ? record[k] : after[k];
    String hm(Object? v) => v == null ? '없음' : ariHm(v);
    String brk(Object? v) => v == null ? '답 전' : v == 0 ? '없음' : ariMinutes((v as num).toInt());
    String min(int? v) => v == null ? '—' : ariWorkTime(v);
    final now = ariWorkedMin(record['in_at'], record['out_at'], record['break_min']);
    final then = ariWorkedMin(next('in_at'), next('out_at'), next('break_min'));
    TableRow line(String label, String a, String b, {bool head = false}) {
      final base = head ? AppTextStyles.caption : AppTextStyles.body1;
      final changed = !head && a != b;
      return TableRow(children: [
        Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Text(label, style: head ? base : AppTextStyles.body2)),
        Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(a, maxLines: 1, style: base))),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: changed ? BoxDecoration(color: _orangeBg, borderRadius: BorderRadius.circular(AppRadius.xs)) : null,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(b, maxLines: 1, style: changed ? base.copyWith(fontWeight: FontWeight.w700, color: _orangeFg) : base)),
          ),
        ),
      ]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Table(
          columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(4), 2: FlexColumnWidth(4)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            line('항목', '지금 기록', '요청 내용', head: true),
            line('출근', hm(record['in_at']), hm(next('in_at'))),
            line('퇴근', hm(record['out_at']), hm(next('out_at'))),
            line('쉰 시간', brk(record['break_min']), brk(next('break_min'))),
            line('일한 시간', min(now), min(then)),
          ],
        ),
        if ('${oc['reason'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(keepWords('이유: ${oc['reason']}'), style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
        ],
      ],
    );
  }

  static const _orangeBg = Color(0xFFFDF1DF), _orangeFg = Color(0xFFB45309);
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

/// 근무 화면 상태 한 줄(기록 아래). [strong]이면 묻는 말(굵게)
class _Note extends StatelessWidget {
  final String text;
  final bool strong;
  const _Note(this.text, {this.strong = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
    child: Text(
      text,
      style:
          strong
              ? AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)
              : AppTextStyles.body1.copyWith(color: AppColors.textBody),
    ),
  );
}

/// 근무 한 건 기록 카드 — 누구 · 언제 · 출근·퇴근·쉰 시간 세 줄(찍힌 길·확인 차례는 안 보임, 12-06 대표).
/// 값은 오른쪽 정렬 고정폭 숫자, 빈 값은 옅은 '—'. 고친 값이 열려 있으면 그 내용. [footer]는 근무 화면의 상태 줄
class AriRecordCard extends StatelessWidget {
  final Map a;
  final bool owner;
  final VoidCallback? onTap;
  final List<Widget> footer;
  final VoidCallback? onChat;
  const AriRecordCard({super.key, required this.a, required this.owner, this.onTap, this.footer = const [], this.onChat});

  @override
  Widget build(BuildContext context) {
    final r = (a['record'] as Map?) ?? const {};
    // 알바생은 출근 전·일하는 중·퇴근 뒤 모두 '내 출퇴근' 시안 모양(12-08 승인, 12-09 대표 "다가오는 근무 누르면 나오는 창도")
    if (!owner) return _WorkerRecord(a: a, onChat: onChat, footer: footer);
    final slot = (a['slot'] as Map?) ?? const {};
    final staff = (a['staff'] as Map?) ?? const {};
    final state = '${a['state'] ?? r['state']}'; // 배정 state가 있으면 그것(못 와요·대타 찾는 중·닫힘)
    final tone = switch (state) {
      'confirmed' => TossBadgeTone.green,
      'finding' => TossBadgeTone.orange,
      'cant_come' || 'disputed' => TossBadgeTone.orange,
      _ => TossBadgeTone.neutral,
    };
    final oc = a['open_correction'] as Map?;
    final place = '${slot['place'] ?? ''}'.trim();
    // 사장님에겐 답이 '갈게요'가 아닐 때만(확정 꼬리표와 겹친다)
    final answer = owner && a['answer'] != 'yes' ? ariAnswerLabel[a['answer']] : null;

    Widget row(String label, String? value) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 7, 20, 7),
      child: Row(
        children: [
          Expanded(child: Text(keepWords(label), style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary))),
          const SizedBox(width: 8),
          Text(
            value ?? '—',
            style: TextStyle(
              fontSize: AppFontSize.title,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: value == null ? AppColors.textTertiary : AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    String? hm(Object? iso) => iso == null ? null : ariHm(iso);
    final sub = AppTextStyles.body2.copyWith(color: AppColors.textBody);

    final card = TossCard(
      title: owner ? '${staff['name'] ?? ''}' : '${a['company_name'] ?? ''}',
      action: Padding(
        padding: const EdgeInsets.only(right: 12),
        // 사장님·알바생 같은 꼬리표 '확정 → 출근함 → 끝남'(12-06 대표)
        child: TossBadge(ariStateLabel[state] ?? state, tone: tone),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Text(
            [
              '${ariDay('${slot['work_date']}')} · ${slot['start_time']}~${slot['end_time']}',
              if (answer != null) answer,
              if (a['status'] == 'closed') '닫힘',
            ].join(' · '),
            style: sub,
          ),
        ),
        // 장소: 대타 부탁 받은 사람은 어디로 가는지 몰랐다(교차 검토 #5)
        if (place.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: sub),
          ),
        const SizedBox(height: 10),
        row('출근', hm(r['in_at'])),
        row('퇴근', hm(r['out_at'])),
        row('쉰 시간', r['break_min'] == null ? null : ariBreak(r['break_min'])),
        if (r['pay'] is Map) ...[
          row((r['pay']['outside_min'] ?? 0) > 0 && r['pay']['outside_ok'] == null ? '급여 시간 · 검토 중' : '급여 시간', ariWorkTime(r['pay']['paid_min'])),
          if (r['pay_krw'] is num) ...[
            row('기본급 참고', '${ariWon(r['pay_krw'] as num)}원'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(keepWords('수당·공제 전이에요. 실제 입금액과 다를 수 있어요.'), style: sub),
            ),
          ],
          if ((r['pay']['outside_min'] ?? 0) > 0 && r['pay']['outside_ok'] != true)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                '일정 밖 ${ariWorkTime(r['pay']['outside_min'])}은 ${r['pay']['outside_ok'] == false ? '빼고 계산했어요' : '아직 급여 시간에 넣지 않았어요. 기록을 확인할 때 정해요'}',
                style: sub,
              ),
            ),
        ],
        if (oc != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  oc['status'] == 'disputed' ? '기록이 서로 달라요' : '${oc['by_side'] == 'owner' ? '사장님' : '알바생'}이 정정을 요청했어요',
                  style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                AriCorrectionTable(record: r, oc: oc),
              ],
            ),
          ),
        if (footer.isNotEmpty) ...[const SizedBox(height: 8), ...footer],
        const SizedBox(height: 6),
      ],
    );
    return onTap == null ? card : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}

/// 시각 고르기(숫자판, picker_sheets 공용). [requireTouch]면 누르기 전엔 [정하기]가 꺼져 있다(미리 골라 두지 않기).
Future<String?> _pickHm(
  BuildContext context, {
  required String title,
  String? initial,
  String? hint,
  bool requireTouch = false,
}) async {
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  final init =
      initial == null
          ? TimeOfDay(hour: now.hour, minute: now.minute)
          : TimeOfDay(hour: int.parse(initial.substring(0, 2)), minute: int.parse(initial.substring(3, 5)));
  final t = await pickTimeSheet(context, title: title, hint: hint, initial: init, requireInput: requireTouch);
  return t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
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

/// 공고 근무(근무 카드에 붙음)의 채팅방을 연다 — 출근·퇴근은 채팅 한 길(12-06 대표). 방을 못 찾으면 false
/// 계정·방마다 따로인 채팅 초안 자리(채팅방과 같이 쓴다)
String chatDraftKey(SharedPreferences p, Object roomId) => 'chat_draft_${p.getString('userType')}_${p.getInt('userId')}_$roomId';

Future<bool> openAriWorkChat(BuildContext context, Map a, {bool owner = false, String? draft}) async {
  final me = owner ? null : (await SharedPreferences.getInstance()).getInt('userId');
  final roomId = await AriService.workChatRoom(a, workerId: me).catchError((_) => null);
  if (roomId == null || !context.mounted) return false;
  // 이름 없이 열면 머리에 '상대방'만 보였다(12-05 시험) — 푸시로 여는 길처럼 방 정보를 받아 넘긴다
  final info = await AriService.chatJobInfo(roomId);
  if (!context.mounted) return false;
  if (draft != null) {
    // 채팅방이 여는 초안 자리에 넣는다. 쓰던 글이 있으면 그 글을 지키고 건드리지 않는다
    final p = await SharedPreferences.getInstance();
    final key = chatDraftKey(p, roomId);
    if ((p.getString(key) ?? '').isEmpty) await p.setString(key, draft);
    if (!context.mounted) return false;
  }
  await Navigator.of(context, rootNavigator: true).pushNamed(
    '/chat-room',
    arguments: <String, dynamic>{
      'chatRoomId': roomId,
      'jobInfo': {'id': (a['slot'] as Map?)?['job_id'], ...info},
    },
  );
  return true;
}

/// 알바생 '내 출퇴근' 퇴근 뒤(12-08 대표 승인 시안 design/2026-12-08-record-detail) — 급여 시간 하나 크게,
/// 출근→퇴근→사장님 확인 세 칸, 어떻게 계산했는지, 현장·채팅. 고친 값은 맨 위 상자.
class _WorkerRecord extends StatelessWidget {
  final Map a;
  final VoidCallback? onChat;
  final List<Widget> footer;
  const _WorkerRecord({required this.a, this.onChat, this.footer = const []});

  static int? _min(String? hm) {
    final p = (hm ?? '').split(':');
    return p.length == 2 ? (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0) : null;
  }

  @override
  Widget build(BuildContext context) {
    final r = (a['record'] as Map?) ?? const {};
    final slot = (a['slot'] as Map?) ?? const {};
    final pay = (r['pay'] as Map?) ?? const {};
    final oc = a['open_correction'] as Map?;
    final ok = r['owner_ok_at'] != null && oc == null;
    final ownerFixed = oc != null && oc['by_side'] == 'owner';
    final disputed = oc?['status'] == 'disputed';
    final before = r['in_at'] == null, working = !before && r['out_at'] == null;
    final inHm = before ? '' : ariHm(r['in_at']), outHm = before || working ? '' : ariHm(r['out_at']);
    final worked = before
        ? 0
        : (working ? DateTime.now() : DateTime.parse('${r['out_at']}')).difference(DateTime.parse('${r['in_at']}')).inMinutes;
    final paid = (pay['paid_min'] as num?)?.toInt();
    final outside = (pay['outside_min'] as num?)?.toInt() ?? 0;
    // 일정 밖 시간을 넣을지 사장님이 아직 안 정했다 — 급여 시간은 서버 값 그대로, 확정이 아님만 말한다
    final reviewing = outside > 0 && pay['outside_ok'] == null;
    final brk = (r['break_min'] as num?)?.toInt();
    // 일찍·늦게 나눠 보이기 — 계산이 서버 값과 맞을 때만
    final s0 = _min('${slot['start_time']}'), e0 = _min('${slot['end_time']}'), i0 = _min(inHm), o0 = _min(outHm);
    String? split;
    if (s0 != null && e0 != null && i0 != null && o0 != null) {
      final end = e0 <= s0 ? e0 + 1440 : e0, out = o0 < i0 ? o0 + 1440 : o0;
      final early = (s0 - i0).clamp(0, 1440), late = (out - end).clamp(0, 1440);
      if (early + late == outside) split = [if (early > 0) '일찍 $early분', if (late > 0) '늦게 $late분'].join(' · ');
    }
    final state = '${a['state'] ?? r['state'] ?? ''}';
    final s1 = _min('${slot['start_time']}'), e1 = _min('${slot['end_time']}');
    final planned = s1 == null || e1 == null ? null : (e1 <= s1 ? e1 + 1440 : e1) - s1;
    final (chip, tone) = before || working
        ? (ariStateLabel[state] ?? (working ? '일하는 중' : '출근 전'),
           switch (state) {
             'confirmed' => TossBadgeTone.green,
             'finding' => TossBadgeTone.orange,
             'cant_come' || 'disputed' => TossBadgeTone.orange,
             _ => working ? TossBadgeTone.green : TossBadgeTone.neutral,
           })
        : ok
        ? ('확인 끝', TossBadgeTone.green)
        : oc?['status'] == 'disputed'
        ? ('서로 달라요', TossBadgeTone.orange)
        : ownerFixed
        ? ('답해 주세요', TossBadgeTone.orange)
        : oc != null
        ? ('정정 요청 보냄', TossBadgeTone.neutral)
        : ('사장님 확인 전', TossBadgeTone.neutral);
    final sub = disputed
        ? '채팅으로 시간을 맞춰 주세요'
        : before
        ? '출근하면 여기서 시간이 쌓여요'
        : working
        ? '$inHm 출근 · 퇴근하면 사장님께 확인을 보내요'
        : ok
        ? '사장님이 ${ariHm(r['owner_ok_at'])}에 확인했어요'
        : ownerFixed
        ? '동의하기 전까지 지금 기록이 그대로예요'
        : oc != null
        ? '사장님이 답하면 알려 드릴게요'
        : '사장님이 확인하면 기록이 끝나요';
    final ink = ok ? const Color(0xFF047857) : AppColors.textPrimary;
    final place = '${slot['place'] ?? ''}'.trim();

    Widget box({required Widget child, Color? color}) => Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(color: color ?? AppColors.bgCard, borderRadius: BorderRadius.circular(20)),
      child: child,
    );
    Widget calc(String label, String value, {String? small, bool minus = false, bool total = false}) => Padding(
      padding: EdgeInsets.symmetric(vertical: total ? 0 : 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTextStyles.body1.copyWith(color: total ? AppColors.textPrimary : AppColors.textSecondary, fontWeight: total ? FontWeight.w700 : null)),
                if (small != null && small.isNotEmpty) Text(small, style: KitText.label.copyWith(color: AppColors.textTertiary)),
              ],
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: total ? 18 : 15,
              fontWeight: FontWeight.w700,
              color: minus ? AppColors.textSecondary : AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        if (oc != null)
          box(
            color: ownerFixed || disputed ? const Color(0xFFFFF4E8) : AppColors.bgCard,
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    disputed ? '기록이 서로 달라요' : ownerFixed ? '사장님이 정정을 요청했어요' : '정정 요청을 보냈어요',
                    style: KitText.name,
                  ),
                  if (disputed)
                    Text(keepWords('${ownerFixed ? '사장님이 요청한' : '내가 요청한'} 시간과 비교해 보세요. 지금 기록은 그대로예요.'), style: AppTextStyles.body2),
                  const SizedBox(height: 4),
                  AriCorrectionTable(record: r, oc: oc),
                ],
              ),
            ),
          ),
        box(
          color: ok ? const Color(0xFFECFDF5) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Iljui(size: 48, mood: ownerFixed ? IljuiMood.normal : IljuiMood.happy, motion: IljuiMotion.pop),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TossBadge(chip, tone: tone), // 옆에 두면 큰 글씨에서 날짜가 네 줄로 꺾였다
                        const SizedBox(height: 4),
                        Text('${a['company_name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: KitText.name),
                        Text('${ariDay('${slot['work_date']}')} · ${slot['start_time']}–${slot['end_time']}', style: KitText.meta),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(before ? '근무 시간' : working ? '출근부터 지금까지' : reviewing ? '급여 시간 · 일정 밖 검토 중' : '급여 시간', style: KitText.meta.copyWith(fontWeight: FontWeight.w700)),
              if (before && planned != null)
                Text.rich(ariBigTime(planned, '', ink))
              else if (working)
                Text.rich(ariBigTime(worked, '', ink))
              else if (paid != null)
                Text.rich(ariBigTime(paid, '', ink))
              else
                Text('계산 전', style: KitText.name),
              if (!before && !working && r['pay_krw'] is num) Text('기본급 참고 ${ariWon(r['pay_krw'] as num)}원', style: KitText.name),
              Text(sub, style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary)),
              const SizedBox(height: 18),
              if (before || working)
                ariTrack(
                  ('출근', before ? '${slot['start_time'] ?? ''}' : inHm, before ? 'now' : 'done'),
                  ('퇴근', '${slot['end_time'] ?? ''}', working ? 'now' : ''),
                  ('사장님 확인', '', ''),
                  working ? 0.5 : 0,
                  0,
                )
              else
                ariTrack(
                  ('출근', inHm, 'done'),
                  ('퇴근', outHm, 'done'),
                  ('사장님 확인', ok ? ariHm(r['owner_ok_at']) : disputed ? '시간 맞추는 중' : ownerFixed ? '내 답 기다림' : '기다리는 중', ok ? 'done' : ownerFixed || disputed ? 'late' : 'now'),
                  1,
                  ok ? 1 : 0,
                ),
            ],
          ),
        ),
        if (footer.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(children: footer)),
        if (!before && !working && paid != null)
          box(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('어떻게 계산했나요', style: KitText.name),
                const SizedBox(height: 4),
                calc('출근부터 퇴근까지', ariWorkTime(worked), small: '$inHm – $outHm'),
                calc('쉰 시간', brk == null ? '답 전' : brk == 0 ? '없음' : '-${ariWorkTime(brk)}', minus: true),
                if (outside > 0)
                  pay['outside_ok'] == true
                      ? calc('일정 밖 ${ariWorkTime(outside)}', '포함', small: '사장님이 넣었어요')
                      : calc(reviewing ? '일정 밖 · 검토 중' : '일정 밖', '-${ariWorkTime(outside)}', small: split, minus: true),
                const Divider(height: 20, color: AppColors.border),
                calc(reviewing ? keepWords('급여 시간 · 검토 중') : '급여 시간', ariWorkTime(paid), total: true),
                if (r['pay_krw'] is! num && (reviewing || oc != null)) ...[
                  const SizedBox(height: 10),
                  calc('기본급 참고', reviewing ? '검토 뒤 계산' : '정정 뒤 계산', total: true),
                ],
                if (r['pay_krw'] is num) ...[
                  const SizedBox(height: 10),
                  calc('기본급 참고', '${ariWon(r['pay_krw'] as num)}원', total: true),
                  Text(keepWords('수당·공제 전이에요. 실제 입금액과 다를 수 있어요.'), style: AppTextStyles.body2),
                ],
                if (outside > 0 && pay['outside_ok'] != true)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0xFFFFF4E8), borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      pay['outside_ok'] == false
                          ? '일정 밖 ${ariWorkTime(outside)}은 사장님이 빼기로 했어요.'
                          : '일정 밖 ${ariWorkTime(outside)}은 사장님이 아직 검토 중이라 빼고 계산했어요. 넣으면 ${ariWorkTime(paid + outside)}이 돼요.',
                      style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
                    ),
                  ),
              ],
            ),
          ),
        if (place.isNotEmpty)
          box(
            child: Row(
              children: [
                const Icon(Icons.place_outlined, size: 20, color: AppColors.textSecondary),
                const SizedBox(width: 8),
                Expanded(child: Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: KitText.name)),
                if (onChat != null) AppHeadPill('채팅', filled: false, onPressed: onChat),
              ],
            ),
          ),
      ],
    );
  }
}
