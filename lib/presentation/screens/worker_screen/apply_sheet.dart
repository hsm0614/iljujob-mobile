import 'package:flutter/material.dart';

import '../../../config/app_theme.dart';
import '../../../utils/publish_timing.dart' show kstNow;
import '../../phone_interview/phone_interview.dart' show interviewNotice;
import '../../../widget/app_kit.dart';
import '../../../widget/app_ui.dart';
import 'quick_resume_sheet.dart';
import '../../../data/models/job.dart';
import 'posting_calendar.dart';

/// 목록의 '지원하기' → 조건과 (선택) 내 정보를 한 창에서 보고 [지원 보내기] 한 번 (#2369).
/// 닫으면 아무것도 보내지 않는다. 고른 값은 [chosen]에 바로 담겨 닫았다 다시 열어도 남는다.
/// [onSend]는 다시 보낼 수 있는 실패면 이유를, 창을 닫아도 되면 null을 준다.
Future<void> showApplySheet(
  BuildContext context, {
  required String title,
  required String pay,
  required String days,
  required String hours,
  required String place,
  required bool phoneInterview,
  PostingDays? schedule,
  bool chatOnly = false,
  ValueChanged<bool>? onChatOnly,
  required Future<Map<String, dynamic>?> profile,
  required Map<String, dynamic> chosen,
  required Future<String?> Function() onSend,
  VoidCallback? onOptionsOpen,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ApplySheet(
    title: title,
    pay: pay,
    days: days,
    hours: hours,
    place: place,
    phoneInterview: phoneInterview,
    schedule: schedule,
    chatOnly: chatOnly,
    onChatOnly: onChatOnly,
    profile: profile,
    chosen: chosen,
    onSend: onSend,
    onOptionsOpen: onOptionsOpen,
  ),
);

/// '12월 31일(목) ~ 1월 2일(토)'이 '1월 2일'과 '(토)'로 갈라지지 않게 날짜마다 한 덩이로 묶는다
String keepDates(String s) {
  if (s.contains('\n')) return s.split('\n').map(keepDates).join('\n');
  // 떨어진 날짜는 쉼표 다음과 지원 조건 앞에서 줄바꿈을 허용한다.
  if (s.contains(', ') || s.contains(' · ')) return keepWords(s);
  return s
      .split(' ~ ')
      .map((d) => d.replaceAll(' ', '\u00A0').characters.join('\u2060'))
      .join(' ~\u00A0');
}

class _ApplySheet extends StatefulWidget {
  final String title, pay, days, hours, place;
  final bool phoneInterview;
  final PostingDays? schedule;
  final bool chatOnly;
  final ValueChanged<bool>? onChatOnly;
  final Future<Map<String, dynamic>?> profile;
  final Map<String, dynamic> chosen;
  final Future<String?> Function() onSend;
  final VoidCallback? onOptionsOpen;

  const _ApplySheet({
    required this.title,
    required this.pay,
    required this.days,
    required this.hours,
    required this.place,
    required this.phoneInterview,
    this.schedule,
    required this.chatOnly,
    this.onChatOnly,
    required this.profile,
    required this.chosen,
    required this.onSend,
    this.onOptionsOpen,
  });

  @override
  State<_ApplySheet> createState() => _ApplySheetState();
}

class _ApplySheetState extends State<_ApplySheet> {
  final _optionsKey = GlobalKey();
  Map<String, dynamic>? _profile;
  bool _open = false;
  bool _sending = false;
  late bool _chatOnly = widget.chatOnly;
  bool get _short => MediaQuery.sizeOf(context).height < 650;
  String? _error;

  /// 이력서를 숨긴 사람에게는 더 적으라고 하지 않는다 — 적어도 사장님에게 안 보인다
  bool get _private => _profile != null && !resumeShared(_profile!);

  /// 비어 있는 칸만 묻는다. 이미 적은 값은 여기서 바꾸지 않는다
  List<ResumeQuestion> get _questions => _profile == null || _private
      ? const []
      : [for (final q in resumeQuestions) if (resumeBlank(_profile!, q.key)) q];

  @override
  void initState() {
    super.initState();
    widget.profile.then((p) {
      if (mounted) setState(() => _profile = p);
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.onSend();
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  void _toggleOptions() {
    setState(() => _open = !_open);
    if (!_open) return;
    widget.onOptionsOpen?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _optionsKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 200));
    });
  }

  void _pick(ResumeQuestion q, Object value) => setState(() {
    final c = widget.chosen;
    if (!q.multi) {
      c[q.key] == value ? c.remove(q.key) : c[q.key] = value;
      return;
    }
    final picked = '${c[q.key] ?? ''}'.split(',').toSet();
    if (!picked.remove(value)) picked.add('$value');
    final all = [for (final v in q.options.keys) if (picked.contains(v)) v];
    all.isEmpty ? c.remove(q.key) : c[q.key] = all.join(',');
  });

  bool _picked(ResumeQuestion q, Object value) => q.multi
      ? '${widget.chosen[q.key] ?? ''}'.split(',').contains(value)
      : widget.chosen[q.key] == value;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: AppSheetFrame(
      title: '지원 전 확인',
      maxHeightFactor: _short ? .97 : .85,
      onClose: _sending ? null : () => Navigator.pop(context),
      closeTooltip: '보내지 않고 닫기',
      bodyPadding: EdgeInsets.symmetric(horizontal: _short ? 12 : 20),
      body: IgnorePointer(
        ignoring: _sending,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              keepWords(widget.title),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
            ),
            // 급여가 가장 무겁다(DESIGN)
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.pay,
                    style: (_short ? AppTextStyles.h3 : AppTextStyles.h2).copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (_short && (widget.schedule?.days.length ?? 0) > 3)
                  PostingCalendarLink(widget.schedule!, compact: true),
              ],
            ),
            if (!_short) const SizedBox(height: 8),
            Container(
              padding: EdgeInsets.symmetric(horizontal: _short ? 8 : 14, vertical: 4),
              decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Column(
                children: [
                  _row('일정', [keepDates(widget.days)], schedule: _short ? null : widget.schedule),
                  _row('시간', [widget.hours]),
                  const Divider(height: 1, thickness: 1, color: AppColors.border),
                  _row('장소', [keepWords(widget.place)]),
                ],
              ),
            ),
            if (_short && widget.phoneInterview && !_chatOnly)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('동의하면 녹음 없이 답만 전해요.', style: AppTextStyles.body2),
              ),
            const SizedBox(height: 10),
            Text('사장님에게 보이는 정보', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              keepWords(
                _private
                    ? '이름과 연락처가 보여요. 공개를 꺼 둔 이력서는 보이지 않아요.'
                    : _questions.isEmpty
                    ? '이름과 연락처, 공개한 이력서가 보여요.'
                    : '이름과 연락처, 공개한 이력서가 보여요. 빈칸이 있어도 지원할 수 있어요.',
              ),
              style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
            ),
            if (_questions.isNotEmpty) ..._options(),
          ],
        ),
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_short)
            Text(
              keepWords(_private ? '사장님께 이름·연락처 전달' : '이름·연락처·공개 이력서를 사장님께'),
              style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600),
            ),
          // 전화 고지는 스크롤 아래로 숨지 않게 버튼 바로 위에 붙인다
          if (widget.phoneInterview)
            InterviewChoice(
              chatOnly: _chatOnly,
              onChanged:
                  _sending || widget.onChatOnly == null
                      ? null
                      : (value) {
                        setState(() => _chatOnly = value);
                        widget.onChatOnly!(value);
                      },
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  keepWords(_error!),
                  style: AppTextStyles.body2.copyWith(color: AppColors.error, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          AppPrimaryButton(
            onPressed: _sending ? null : _send,
            label:
                _sending
                    ? '보내는 중…'
                    : _error == null
                    ? '지원 보내기'
                    : '다시 보내기',
          ),
        ],
      ),
    ),
  );

  Widget _row(String label, List<String> lines, {PostingDays? schedule}) => Padding(
    padding: EdgeInsets.symmetric(vertical: _short ? 0 : 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 2, right: 12), child: Text(label, style: AppTextStyles.body2)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final l in lines)
                Text(
                  l,
                  style: (_short ? AppTextStyles.body2 : AppTextStyles.body1).copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (schedule != null && schedule.days.length > 3) PostingCalendarLink(schedule),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _options() {
    final n = widget.chosen.length;
    return [
      Align(
        key: _optionsKey,
        alignment: Alignment.centerLeft,
        child: Semantics(
          expanded: _open,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: EdgeInsets.zero,
              foregroundColor: AppColors.primaryDark,
            ),
            iconAlignment: IconAlignment.end,
            icon: Icon(_open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 20),
            onPressed: _toggleOptions,
            label: Text(_open ? '선택 항목 접기' : n > 0 ? '내 정보 $n개 선택 · 수정' : '내 정보 추가하기 (선택)'),
          ),
        ),
      ),
      if (_open) ...[
        Text(
          keepWords('선택한 내용은 지원할 때 내 프로필에도 저장돼요.'),
          style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
        ),
        for (final q in _questions) ...[
          const SizedBox(height: 12),
          Text(q.label, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              for (final o in q.options.entries)
                AppFilterPill(o.value, selected: _picked(q, o.key), onTap: () => _pick(q, o.key)),
            ],
          ),
        ],
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 48), padding: EdgeInsets.zero),
            onPressed: _toggleOptions,
            child: const Text('선택 마치고 접기'),
          ),
        ),
      ],
    ];
  }
}

class InterviewChoice extends StatelessWidget {
  final bool chatOnly;
  final ValueChanged<bool>? onChanged;
  const InterviewChoice({super.key, required this.chatOnly, required this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                chatOnly ? '아리 채팅' : '아리 전화면접',
                style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                foregroundColor: AppColors.primaryDark,
              ),
              onPressed: onChanged == null ? null : () => onChanged!(!chatOnly),
              child: Text(chatOnly ? '전화로 받을게요' : '채팅으로 받을게요'),
            ),
          ],
        ),
        Text(
          chatOnly
              ? '전화 없이 채팅으로만 물어봐요.'
              : MediaQuery.sizeOf(context).height < 650
              ? interviewNotice(kstNow())
              : '${interviewNotice(kstNow())} 동의하면 녹음 없이 답만 사장님께 전해요. 통화가 어려우면 채팅으로 이어가요.',
          style: AppTextStyles.body2,
        ),
      ],
    ),
  );
}
