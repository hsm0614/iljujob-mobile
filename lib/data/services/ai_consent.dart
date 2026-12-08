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
