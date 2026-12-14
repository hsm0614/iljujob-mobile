import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/presentation/screens/TermsDetailScreen.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/push_permission.dart';

/// 알바생 동의 받기 — 카카오·애플 가입에는 약관 화면이 없었다.
/// 2026-11 실측: 최근 60일 카카오 가입 1,396명 중 위치 동의 61명(4%), 애플 0명.
/// 위치·광고성 정보 동의가 없으면 근처 공고 알림 대상에서 빠진다.
class _Item {
  final String key, label, asset, title;
  final bool required;
  const _Item(this.key, this.label, this.asset, this.title, {this.required = false});
}

const _terms = _Item('terms', '[필수] 서비스 이용약관 및 커뮤니티 정책', 'assets/terms/terms_of_service.txt', '서비스 이용약관', required: true);
const _privacy = _Item('privacy', '[필수] 개인정보 수집 및 이용', 'assets/terms/privacy_policy.txt', '개인정보 처리방침', required: true);
const _location = _Item('location', '위치기반서비스 이용', 'assets/terms/location_terms.txt', '위치기반서비스 이용약관');
const _marketing = _Item('marketing', '공고 추천 알림(광고성 정보) 수신', 'assets/terms/marketing_terms.txt', '마케팅 수신 동의');

const _askedKey = 'worker_nearby_consent_asked_v1';

/// 카카오·애플 신규 가입 직후. 필수 항목에 동의해야 닫힌다.
/// [client]: 사장님 간편가입도 약관 화면이 없었다(12-15 검토) — 위치 없이 약관·개인정보 필수, 혜택 알림 선택.
Future<void> showSignupConsentSheet(BuildContext context, {bool client = false}) async {
  final agreed = await _show(
    context,
    title: '알바일주 이용에 동의해 주세요',
    message: null,
    items: [
      _terms,
      _privacy,
      if (!client) const _Item('location', '[필수] 위치기반서비스 이용', 'assets/terms/location_terms.txt', '위치기반서비스 이용약관', required: true),
      client
          ? const _Item('marketing', '[선택] 혜택·소식(광고성 정보) 수신', 'assets/terms/marketing_terms.txt', '마케팅 수신 동의')
          : const _Item('marketing', '[선택] 공고 추천 알림(광고성 정보) 수신', 'assets/terms/marketing_terms.txt', '마케팅 수신 동의'),
    ],
    confirmLabel: '동의하고 시작하기',
    dismissible: false,
  );
  if (agreed == null || !context.mounted) return;
  if (!client) return _save(context, agreed, 'signup_social');
  // 사장님 약관·개인정보는 서버가 간편가입 때 이미 1로 적는다 — 여기선 광고성 동의만 저장
  if (!agreed.contains('marketing')) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final res = await AuthenticatedHttpClient.postJson(Uri.parse('$baseUrl/api/client/marketing-consent'), body: {'agreed': true});
    if (res.statusCode == 200) {
      final now = DateTime.now();
      messenger.showSnackBar(SnackBar(content: Text('알바일주 혜택·소식 수신에 동의하셨어요 (${now.year}. ${now.month}. ${now.day}.)')));
    }
  } catch (_) {}
}

/// 기존 알바생: 위치·광고성 정보 동의가 없으면 홈에서 한 번. 보여줬으면 true.
Future<bool> maybeShowNearbyConsentSheet(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_askedKey) ?? false) return false;
  final workerId = prefs.getInt('userId');
  if (workerId == null) return false;

  Map<String, dynamic> p;
  try {
    final res = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/worker/profile?id=$workerId'));
    if (res.statusCode != 200) return false;
    p = jsonDecode(res.body) as Map<String, dynamic>;
  } catch (_) {
    return false;
  }
  bool on(Object? v) => v == 1 || v == true;
  final items = [
    if (!on(p['agreed_location'])) _location,
    if (!on(p['agreed_marketing'])) _marketing,
  ];
  if (items.isEmpty) {
    await prefs.setBool(_askedKey, true);
    return false;
  }
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
  prefs.setBool(_askedKey, true); // 기다리지 않는다 — 아래 context 사용 전에 비동기 틈을 두지 않기 위해

  final agreed = await _show(
    context,
    title: '근처에 새 일급 공고가 올라오면\n바로 알려드릴까요?',
    message: '일급 알바는 하루 안에 마감되는 경우가 많아요.\n내 위치 근처 공고만 골라 앱 알림으로 보내 드려요.',
    items: items,
    confirmLabel: '알림 받기',
    dismissible: true,
  );
  ScreenAnalyticsService.instance.logEvent('worker_consent_sheet', params: {
    'result': agreed == null ? 'later' : agreed.join(','),
  });
  if (agreed == null || !context.mounted) return true;
  await _save(context, agreed, 'home_sheet');
  if (agreed.contains('marketing')) await requestPushPermission(source: 'consent_sheet');
  return true;
}

Future<void> _save(BuildContext context, Set<String> agreed, String source) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final res = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/worker/consents'),
      body: {for (final k in agreed) k: true, 'source': source},
    );
    // 광고성 정보 수신 동의 처리 결과 통지(정보통신망법 제50조 ⑦): 전송자·일자·처리 내용
    if (res.statusCode == 200 && agreed.contains('marketing')) {
      final now = DateTime.now();
      messenger.showSnackBar(SnackBar(
        content: Text('알바일주 공고 추천 알림 수신에 동의하셨어요 (${now.year}. ${now.month}. ${now.day}.)'),
      ));
    }
  } catch (_) {
    // 저장 실패 시 다음 홈 진입 때 다시 묻지 않는다 — 알림 설정에서 켤 수 있다.
  }
}

Future<Set<String>?> _show(
  BuildContext context, {
  required String title,
  required String? message,
  required List<_Item> items,
  required String confirmLabel,
  required bool dismissible,
}) {
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    builder: (ctx) => PopScope(
      canPop: dismissible,
      child: _ConsentBody(
        title: title,
        message: message,
        items: items,
        confirmLabel: confirmLabel,
        dismissible: dismissible,
      ),
    ),
  );
}

class _ConsentBody extends StatefulWidget {
  final String title;
  final String? message;
  final List<_Item> items;
  final String confirmLabel;
  final bool dismissible;
  const _ConsentBody({
    required this.title,
    required this.message,
    required this.items,
    required this.confirmLabel,
    required this.dismissible,
  });

  @override
  State<_ConsentBody> createState() => _ConsentBodyState();
}

class _ConsentBodyState extends State<_ConsentBody> {
  final Set<String> _checked = {};

  bool get _all => _checked.length == widget.items.length;
  bool get _canConfirm =>
      _checked.isNotEmpty && widget.items.where((i) => i.required).every((i) => _checked.contains(i.key));

  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: widget.title,
      closeButton: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.message != null)
            Text(widget.message!, style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 16),
          ConsentAllCard(
            label: '모두 동의하기',
            selected: _all,
            onTap: () => setState(() {
              final next = !_all;
              _checked.clear();
              if (next) _checked.addAll(widget.items.map((i) => i.key));
            }),
          ),
          const SizedBox(height: 6),
          for (final item in widget.items)
            ConsentRow(
              label: item.label,
              checked: _checked.contains(item.key),
              onChanged: (v) => setState(() => v ? _checked.add(item.key) : _checked.remove(item.key)),
              onView: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => TermsDetailScreen(filePath: item.asset, title: item.title)),
              ),
            ),
        ],
      ),
      bodyPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      bottom: AppSheetFrame.actions(
        cancelLabel: widget.dismissible ? '나중에' : null,
        onCancel: () => Navigator.pop(context),
        confirmLabel: widget.confirmLabel,
        onConfirm: _canConfirm ? () => Navigator.pop(context, Set<String>.of(_checked)) : null,
      ),
    );
  }
}

/// 동의 시트의 '전체 동의' 큰 선택 카드(고르면 연파랑 + 파란 테두리). 가입 약관 시트와 같이 쓴다.
class ConsentAllCard extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const ConsentAllCard({super.key, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        checked: selected,
        child: AppSelectCard(
          selected: selected,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                  size: 24,
                  color: selected ? AppColors.primary : AppColors.textDisabled,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: AppTextStyles.h3.copyWith(fontSize: AppFontSize.buttonLg))),
              ],
            ),
          ),
        ),
      );
}

/// 동의 항목 한 줄: 체크 + 이름 + 회색 '보기'. 파랑은 체크한 표시와 아래 버튼에만.
class ConsentRow extends StatelessWidget {
  final String label;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final VoidCallback onView;
  const ConsentRow({
    super.key,
    required this.label,
    required this.checked,
    required this.onChanged,
    required this.onView,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        checked: checked,
        child: InkWell(
          onTap: () => onChanged(!checked),
          child: Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Row(
              children: [
                Icon(Icons.check_rounded, size: 20, color: checked ? AppColors.primary : AppColors.textDisabled),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: AppTextStyles.body1)),
                AppTextLink('보기', gray: true, onPressed: onView),
              ],
            ),
          ),
        ),
      );
}
