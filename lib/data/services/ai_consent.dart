import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../widget/app_color_icons.dart';
import '../../widget/app_toss.dart';
import '../../widget/app_ui.dart';
import 'authenticated_http_client.dart';

/// 외부 AI(Google Gemini) 사용 동의 — Apple 5.1.2(i)(12-08 앱 총괄).
/// AI로 보내는 입구(아리 부탁·답장 추천·공고 대신 쓰기·사진 공고·노무 상담·AI 검색 등)는 부르기 전에 [ensureAiConsent]를 거친다.
/// 동의는 계정별로 서버(/api/user/ai-consent)에 남아 다른 기기에서 다시 묻지 않는다. [안 쓸래요]면 AI 입구만 이 안내로 막는다.
class AiConsent {
  static String? _for; // 어느 계정 값인지(계정을 바꾸면 다시 묻는다)
  static bool? _consent;

  static Future<String> _who() async {
    final p = await SharedPreferences.getInstance();
    return '${p.getString('userType')}:${p.get('userId')}';
  }

  /// true 동의 · false 안 씀 · null 아직 안 물음(또는 못 읽음)
  static Future<bool?> status() async {
    final who = await _who();
    if (_for == who) return _consent;
    try {
      final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/user/ai-consent'));
      if (r.statusCode == 200) {
        _consent = (jsonDecode(r.body) as Map)['consent'] as bool?;
        _for = who;
      }
    } catch (_) {}
    return _for == who ? _consent : null;
  }

  /// 기다릴 필요 없는 곳(자동으로 뜨는 답장 추천)용 — 이미 읽어 둔 값만
  static bool get agreedNow => _consent == true;
  /// '안 쓸래요'라고 답한 사장님 — AI를 켜 둔 채로 시작하지 않는다
  static bool get declinedNow => _consent == false;

  static Future<void> set(bool agree) async {
    _consent = agree;
    _for = await _who();
    try {
      await AuthenticatedHttpClient.postJson(Uri.parse('$baseUrl/api/user/ai-consent'), body: {'agree': agree});
    } catch (_) {} // 못 남겨도 이번 선택은 지킨다 — 다음에 서버 값으로 다시 맞춘다
  }
}

// 개인정보처리방침 제9조 5호·제31조 4(12-15 시행, backend docs 2026-12-08-privacy-ai-gemini-draft.md)와 같은 말로
const _aiConsentMessage =
    '아리 답·공고 초안·답장 추천·번역·노무 질문 답은 Google의 AI(Gemini)가 만들어요. '
    '이때 부탁한 글·올린 사진과, 답에 필요한 가게·근무 정보(직원 이름 등)를 Google로 보내요(국외 이전).\n'
    '안 써도 다른 기능은 그대로 쓸 수 있고, 마이 > 외부 AI 사용(아리)에서 언제든 끌 수 있어요.';

/// AI를 부르기 전에 한 줄: `if (!await ensureAiConsent(context)) return;`
/// 동의했으면 바로 true. 아니면(처음이거나 전에 안 쓴다고 했으면) 안내 시트를 띄운다.
Future<bool> ensureAiConsent(BuildContext context) async {
  if (await AiConsent.status() == true) return true;
  await WidgetsBinding.instance.endOfFrame; // 화면이 열리며 바로 부르는 곳(면접 준비·급여 리포트·공고 살리기)도 그린 뒤에 띄운다
  if (!context.mounted) return false;
  final answer = await showAppChoiceSheet(
    context,
    title: '외부 AI를 써도 될까요?',
    message: _aiConsentMessage,
    confirmLabel: '동의하고 쓰기',
    cancelLabel: '안 쓸래요',
  );
  if (answer == null) return false; // 바깥 누르기 — 아무 답도 안 함
  await AiConsent.set(answer);
  return answer;
}

/// 마이 화면 '외부 AI 사용' 켜기·끄기 한 줄
class AiConsentRow extends StatefulWidget {
  const AiConsentRow({super.key});

  @override
  State<AiConsentRow> createState() => _AiConsentRowState();
}

class _AiConsentRowState extends State<AiConsentRow> {
  bool _on = false;

  @override
  void initState() {
    super.initState();
    AiConsent.status().then((v) {
      if (mounted) setState(() => _on = v == true);
    });
  }

  Future<void> _toggle(bool v) async {
    if (v) {
      if (!await ensureAiConsent(context)) return;
    } else {
      await AiConsent.set(false);
    }
    if (mounted) setState(() => _on = v);
  }

  @override
  Widget build(BuildContext context) => TossRow(
    icon: AppColorIcon.aiManager,
    label: '외부 AI 사용(아리)',
    onTap: () => _toggle(!_on),
    trailing: Switch.adaptive(value: _on, activeTrackColor: AppColors.primary, onChanged: _toggle),
  );
}

/// 앱을 열 때 한 번 — AI를 켜려면 마이까지 가야 했다(12-14 대표 "AI 켜게 많이 유도").
/// 아직 한 번도 안 물은 사장님(서버 ai_consent NULL, 최근 30일 33명 중 24명)에게만. [나중에]면 7일 뒤 다시.
/// 띄웠으면 true(하루 한 장 규칙에 쓴다).
Future<bool> maybeShowAiIntro(BuildContext context, {required void Function(String, Map<String, dynamic>) track}) async {
  if (await AiConsent.status() != null) return false;
  final prefs = await SharedPreferences.getInstance();
  final until = prefs.getInt('ai_intro_skip_until') ?? 0;
  if (DateTime.now().millisecondsSinceEpoch < until || !context.mounted) return false;
  final free = DateTime.now().toUtc().isBefore(DateTime.utc(2027, 1, 14, 15));
  Widget row(IconData icon, String title, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 22, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              Text(sub, style: AppTextStyles.body2),
            ]),
          ),
        ]),
      );
  track('ai_intro_view', const {});
  final agree = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: '지원자 응대, 아리에게 맡겨 볼까요?',
      subtitle: free ? '1월 14일까지 모든 공고 무료예요' : null,
      closeButton: false,
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        row(Icons.forum_outlined, '지원자 첫 응대', '지원하면 가능 날짜·경험을 먼저 묻고 정리해 드려요'),
        row(Icons.auto_awesome_outlined, '답장 추천', '채팅에서 보낼 말을 골라 드려요'),
        row(Icons.edit_note_rounded, '공고 대신 쓰기', '메모·사진만 주시면 공고 칸을 채워요'),
        const SizedBox(height: 4),
        Text(_aiConsentMessage, style: AppTextStyles.caption),
      ]),
      bodyPadding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      bottom: AppSheetFrame.actions(
        cancelLabel: '나중에',
        onCancel: () => Navigator.pop(ctx, false),
        confirmLabel: '동의하고 켜기',
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    ),
  );
  track('ai_intro_answer', {'answer': agree == true ? 'agree' : 'later'});
  if (agree == true) {
    await AiConsent.set(true);
  } else {
    // '안 쓸래요'로 굳히지 않는다 — 7일 뒤 다시(마이·각 기능 입구에서는 그대로 물음)
    await prefs.setInt('ai_intro_skip_until', DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch);
  }
  return true;
}
