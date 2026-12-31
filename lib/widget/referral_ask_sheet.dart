import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';

/// 가입 직후 "알바일주를 어디서 알게 되셨어요?" 한 번 누르기(12-01 대표).
/// iPhone 설치는 애플이 사람 단위 출처를 주지 않아 자기신고로 메운다.
/// 키는 서버 lib/acquisition.js REFERRAL_SOURCES와 같다(utm_source 이름).
const _pendingKey = 'referral_ask_pending_v1';

const _sources = <(String, String)>[
  ('instagram', '인스타그램'),
  ('youtube', '유튜브'),
  ('threads', '스레드'),
  ('naver_blog', '네이버 블로그'),
  ('community', '네이버 카페·커뮤니티'),
  ('web_search', '네이버·구글 검색'),
  ('store_search', '앱스토어·플레이 검색'),
  ('friend', '지인 소개'),
  ('sms', '문자·알림톡'),
  ('offline', '현수막·전단'),
  ('owner_link', '사장님이 보낸 링크'), // 알바생만
  ('etc', '기타'),
];

/// 가입 완료 지점에서 부른다. 시트는 홈에 처음 도착했을 때 띄운다(가입 흐름을 막지 않게).
Future<void> markReferralAskPending() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingKey, true);
  } catch (_) {}
}

/// 홈에서 부른다. 가입 직후 한 번만. 띄웠으면 true(시트가 닫힐 때까지 기다린다).
Future<bool> maybeShowReferralAsk(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (!(prefs.getBool(_pendingKey) ?? false)) return false;
  final role = prefs.getString('userType');
  if (role != 'worker' && role != 'client') return false;
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
  prefs.remove(_pendingKey); // 기다리지 않는다 — 아래 context 사용 전에 비동기 틈을 두지 않기 위해

  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _ReferralAskBody(isWorker: role == 'worker'),
  );
  ScreenAnalyticsService.instance.logEvent(
    'referral_ask',
    params: {'answer': picked ?? 'skip'},
  );
  if (picked == _codePick) {
    if (context.mounted) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ReferralCodeSheet(submit: (code) => _applyCode(role!, code)),
      );
    }
  } else if (picked != null) {
    final path = role == 'worker' ? 'worker' : 'client';
    try {
      await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/$path/referral'),
        body: {'source': picked},
      );
    } catch (_) {} // 실패는 조용히 — 다시 묻지 않는다
  }
  return true;
}

const _codePick = 'code';

/// 적용됐으면 null, 아니면 보여 줄 말. 사장님은 추천인 전화번호도 되고, 알바생은 제휴 코드만 된다.
Future<String?> _applyCode(String role, String code) async {
  final isWorker = role == 'worker';
  try {
    final res = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/${isWorker ? 'worker/referral' : 'client/apply-referral'}'),
      body: isWorker ? {'source': code} : {'referralCode': code},
    );
    if (res.statusCode == 200) return null;
    if (res.statusCode == 400) {
      if (isWorker) return '없는 추천인 코드예요. 다시 확인해 주세요.';
      final message = (jsonDecode(res.body) as Map)['message'];
      if (message is String) return message;
    }
  } catch (_) {}
  return '지금은 적용하지 못했어요. 다시 눌러 주세요.';
}

/// 추천인 코드 넣기(12-31 대표). 틀리면 시트를 닫지 않고 그 자리에서 알려 준다.
class ReferralCodeSheet extends StatefulWidget {
  final Future<String?> Function(String code) submit;
  const ReferralCodeSheet({super.key, required this.submit});

  @override
  State<ReferralCodeSheet> createState() => _ReferralCodeSheetState();
}

class _ReferralCodeSheetState extends State<ReferralCodeSheet> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final code = _controller.text.trim();
    if (code.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.submit(code);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context);
    messenger?.showSnackBar(const SnackBar(content: Text('추천인 코드를 확인했어요.')));
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: '추천인 코드를 넣어 주세요',
      closeButton: false,
      body: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 20,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _confirm(),
        decoration: InputDecoration(labelText: '추천인 코드', errorText: _error, errorMaxLines: 2, counterText: ''),
      ),
      bodyPadding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      bottom: AppSheetFrame.actions(
        cancelLabel: '건너뛰기',
        onCancel: () => Navigator.pop(context),
        confirmLabel: '확인',
        onConfirm: _confirm,
        loading: _busy,
      ),
    );
  }
}

class _ReferralAskBody extends StatelessWidget {
  final bool isWorker;
  const _ReferralAskBody({required this.isWorker});

  @override
  Widget build(BuildContext context) {
    final items = _sources.where((s) => isWorker || s.$1 != 'owner_link');
    return AppSheetFrame(
      title: '알바일주를 어디서 알게 되셨어요?',
      subtitle: '하나만 눌러 주세요. 더 좋은 곳에 알바일주를 알리는 데 써요.',
      closeButton: false,
      bodyPadding: const EdgeInsets.only(top: 6, bottom: 8),
      body: Column(
        children: [
          AppSheetTile(title: '추천인 코드가 있어요', onTap: () => Navigator.pop(context, _codePick)),
          for (final source in items)
            AppSheetTile(title: source.$2, onTap: () => Navigator.pop(context, source.$1)),
        ],
      ),
      bottom: SizedBox(
        height: 48,
        child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('건너뛰기')),
      ),
    );
  }
}
