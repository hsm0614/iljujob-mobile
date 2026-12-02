import 'dart:async'; // TimeoutException
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Clipboard
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../../../config/constants.dart'; // baseUrl
import '../../../data/services/ai_api.dart'; // fetchMySubscription()
import '../../../data/services/authenticated_http_client.dart';
import '../../../data/services/screen_analytics_service.dart';
import '../../../config/app_theme.dart';
import '../../../config/messages.dart';
import '../../../widget/dev_account_switch.dart';
import '../../../widget/app_ui.dart';
import '../../../widget/app_motion.dart';
import '../../../widget/app_color_icons.dart';
import '../../../data/models/subscription_product_config.dart';
import 'package:intl/intl.dart';
import '../worker_screen/labor_consult_screen.dart';
import '../../agent/ai_manager_screen.dart';

class ClientMyPageScreen extends StatefulWidget {
  const ClientMyPageScreen({super.key});
  @override
  State<ClientMyPageScreen> createState() => _ClientMyPageScreenState();
}

class _ClientMyPageScreenState extends State<ClientMyPageScreen> {
  // ===== Profile State =====
  String companyName = '회사명';
  String managerName = '담당자명';
  String phoneNumber = '전화번호';
  String logoUrl = '';

  // ===== Subscription =====
  bool _subLoading = true;
  SubscriptionStatus? _sub;

  // ===== 이용권 (/api/pass/remain — 즉시게시 -1 = 프로 무제한) =====
  bool _passLoading = true;
  int _instant = 0;
  int _instant7 = 0;
  int _urgent = 0;

  // Helpers
  String _getFullImageUrl(String path) {
    if (path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$baseUrl$path';
  }

  String _formatPhone(String phone) {
    final p = phone.replaceAll(RegExp(r'\D'), '');
    if (p.length == 11) {
      return '${p.substring(0, 3)}-${p.substring(3, 7)}-${p.substring(7)}';
    }
    if (p.length == 10) {
      return '${p.substring(0, 3)}-${p.substring(3, 6)}-${p.substring(6)}';
    }
    return phone;
  }

  Future<String> _phoneRaw() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = (prefs.getString('userPhone') ?? '').replaceAll(
      RegExp(r'\D'),
      '',
    );
    return raw;
  }

  Future<int?> _clientId() async {
    final prefs = await SharedPreferences.getInstance();
    // 기업 로그인 구조상 clientId가 있을 확률이 높음
    return prefs.getInt('clientId') ?? prefs.getInt('userId');
  }

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('client_my_page');
    _loadProfileInfo();
    _loadSubscription();
    _loadPasses();
  }

  Future<void> _loadPasses() async {
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/pass/remain'),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        _instant = int.tryParse('${d['instant'] ?? d['remaining'] ?? 0}') ?? 0;
        _instant7 = int.tryParse('${d['instant7'] ?? 0}') ?? 0;
        _urgent = int.tryParse('${d['urgent'] ?? 0}') ?? 0;
      }
    } catch (_) {}
    if (mounted) setState(() => _passLoading = false);
  }

  Future<void> _loadSubscription() async {
    try {
      final api = AiApi(baseUrl);
      final s = await api.fetchMySubscription();
      if (!mounted) return;
      setState(() {
        _sub = s;
        _subLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _subLoading = false);
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([_loadProfileInfo(), _loadSubscription(), _loadPasses()]);
  }

  /// '스탠다드 · 12일 남음' / null(구독 안 함) — '구독 관리' 줄 오른쪽 값
  String? _subLine() {
    if (!(_sub?.active ?? false)) return null;
    const names = {'lite': '베이직', 'standard': '스탠다드', 'pro': '무제한'};
    final raw = (_sub!.plan ?? '').toLowerCase();
    final name = names.entries
        .firstWhere((e) => raw.contains(e.key), orElse: () => const MapEntry('', '구독'))
        .value;
    final d = _sub!.expiresAt;
    final left = d == null ? '' : ' · ${d.difference(DateTime.now()).inDays}일 남음';
    return '$name$left';
  }

  Future<void> _loadProfileInfo() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    final cachedCompany = prefs.getString('companyName') ?? '';
    final cachedManager = prefs.getString('userName') ?? '';
    final cachedPhone = prefs.getString('userPhone') ?? '';
    final cachedLogo = prefs.getString('logoUrl') ?? '';

    setState(() {
      companyName = cachedCompany.isNotEmpty ? cachedCompany : '회사명';
      managerName = cachedManager.isNotEmpty ? cachedManager : '담당자명';
      phoneNumber = cachedPhone.isNotEmpty ? cachedPhone : '전화번호';
      logoUrl = cachedLogo;
    });

    final clientId = prefs.getInt('clientId') ?? prefs.getInt('userId');
    if (clientId == null) return;

    try {
      final uri = Uri.parse(
        '$baseUrl/api/client/profile',
      ).replace(queryParameters: {'id': '$clientId'});
      final res = await AuthenticatedHttpClient.get(
        uri,
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode != 200) return;
      final raw = jsonDecode(res.body);
      final data =
          raw is Map<String, dynamic>
              ? ((raw['data'] is Map<String, dynamic>)
                  ? raw['data'] as Map<String, dynamic>
                  : raw)
              : <String, dynamic>{};

      final freshCompany = data['company_name']?.toString().trim() ?? '';
      final freshManager = data['manager_name']?.toString().trim() ?? '';
      final freshPhone = data['phone']?.toString().trim() ?? '';
      final freshLogo = data['logo_url']?.toString().trim() ?? '';

      if (freshCompany.isNotEmpty) {
        await prefs.setString('companyName', freshCompany);
      }
      if (freshManager.isNotEmpty) {
        await prefs.setString('userName', freshManager);
      }
      if (freshPhone.isNotEmpty) {
        await prefs.setString('userPhone', freshPhone);
      }
      if (freshLogo.isNotEmpty) {
        await prefs.setString('logoUrl', freshLogo);
      }

      if (!mounted) return;
      setState(() {
        companyName =
            freshCompany.isNotEmpty
                ? freshCompany
                : freshManager.isNotEmpty
                ? freshManager
                : companyName;
        managerName = freshManager.isNotEmpty ? freshManager : managerName;
        phoneNumber = freshPhone.isNotEmpty ? freshPhone : phoneNumber;
        logoUrl = freshLogo.isNotEmpty ? freshLogo : logoUrl;
      });
    } catch (e) {
      debugPrint('client my profile sync error: $e');
    }
  }

  // =========================
  // Logout / Withdraw
  // =========================

  Future<void> _confirmLogout() async {
    final ok = await showAppSheet(
      context,
      title: '로그아웃할까요?',
      message: '다시 로그인하면 이어서 쓸 수 있어요.',
      confirmLabel: '로그아웃',
      cancelLabel: '취소',
    );
    if (!ok) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();

    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil('/onboarding', (route) => false);
  }

  Future<void> _confirmWithdraw() async {
    final ok = await showAppSheet(
      context,
      title: '정말 탈퇴할까요?',
      message: '남은 이용권이 사라지고 계정을 되돌릴 수 없어요.',
      confirmLabel: '탈퇴하기',
      cancelLabel: '취소',
      destructive: true,
    );
    if (!ok) return;
    await _withdrawAccount();
  }

  Future<http.Response> _deleteWithJsonBody(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String> headers,
  ) async {
    final req = http.Request('DELETE', uri);
    req.headers.addAll(headers);
    req.headers['Content-Type'] = 'application/json';
    req.body = jsonEncode(body);

    final streamed = await req.send().timeout(const Duration(seconds: 8));
    return http.Response.fromStream(streamed);
  }

  Future<void> _withdrawAccount() async {
    final uid = await _clientId(); // 만약 기업이 clientId면 여기도 clientId로 바꾸는 게 더 안전
    final phone = await _phoneRaw();

    if (uid == null || phone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('유저 정보(아이디/전화번호)가 없어서 탈퇴를 진행할 수 없어요.')),
      );
      return;
    }

    final headers = await AuthenticatedHttpClient.authJsonHeaders();

    // 서버가 query로 phone을 요구하는 경우 대응
    final uriQuery = Uri.parse(
      '$baseUrl/api/client/profile?id=$uid&phone=$phone',
    );

    // 서버가 body로 phone을 요구하는 경우 대응
    final uriBody = Uri.parse('$baseUrl/api/client/profile');

    try {
      // 1) query 방식 먼저
      var res = await AuthenticatedHttpClient.delete(
        uriQuery,
      ).timeout(const Duration(seconds: 8));

      // 2) 안 되면 body 방식
      if (res.statusCode < 200 || res.statusCode >= 300) {
        res = await _deleteWithJsonBody(uriBody, {
          'id': uid,
          'phone': phone,
        }, headers);
      }

      final ok = res.statusCode >= 200 && res.statusCode < 300; // 200/204 모두 성공
      if (!ok) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(Msg.withdrawFailed)),
        );
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();

      if (!mounted) return;
      Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamedAndRemoveUntil('/onboarding', (route) => false);
    } on TimeoutException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('서버 응답이 늦어요. 잠시 후 다시 시도해줘')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('탈퇴 중 오류가 발생했어')));
    }
  }

  // #233 사장님→사장님 소개: 추천 코드 = 소개한 사장님 전화번호(서버 apply-referral).
  Future<void> _openReferralSheet() async {
    final prefs = await SharedPreferences.getInstance();
    final myPhone = prefs.getString('userPhone') ?? '';
    final codeCtrl = TextEditingController();
    String? notice;
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: '사장님 소개하기',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('소개받은 사장님이 가입하고 추천인에 내 번호를 넣은 뒤 첫 공고를 올리면, 두 분 모두 즉시 게시 이용권 1장(8,900원 상당)을 받아요. 한 달에 10명까지.',
                  style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: myPhone.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(
                            text: '알바일주에서 단기 알바 구하고 있어요. 가입할 때 추천인에 제 번호 $myPhone 를 넣고 공고를 올리면 우리 둘 다 즉시 게시 이용권 1장을 받아요. https://albailju.co.kr/app?src=owner_referral'));
                        setSheet(() => notice = '복사했어요. 카톡·문자에 붙여 넣어 보내 주세요.');
                      },
                child: const Text('소개 문구 복사'),
              ),
              const SizedBox(height: 24),
              Text('나를 소개해 준 사장님이 있나요?', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(hintText: '소개한 사장님 전화번호'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 52,
                  child: OutlinedButton(
                  onPressed: () async {
                    final code = codeCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
                    if (code.length < 10) return;
                    try {
                      final res = await AuthenticatedHttpClient.postJson(
                        Uri.parse('$baseUrl/api/client/apply-referral'),
                        body: {'referralCode': code},
                      );
                      final msg = (jsonDecode(res.body) as Map)['message']?.toString();
                      setSheet(() => notice = msg ?? '적용했어요.');
                    } catch (_) {
                      setSheet(() => notice = '적용하지 못했어요. 잠시 후 다시 해 주세요.');
                    }
                  },
                  child: const Text('적용'),
                  ),
                ),
              ]),
              if (notice != null) ...[
                const SizedBox(height: 10),
                Text(notice!, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
      ),
    );
    codeCtrl.dispose();
  }

  Future<void> _openPurchasePass() async {
    await Navigator.pushNamed(context, '/purchase-pass');
    if (mounted) _refreshAll();
  }

  Widget _passValue(int n) => _passLoading
      ? const Text('-', style: _valueStyle)
      : n < 0
      ? const Text('무제한', style: _valueStyle)
      : AppCountUp(value: n, suffix: '개', style: _valueStyle);

  // 토스형 (#719, 대표 12-02 시안 A): 회색 바탕 + 흰 카드 묶음, 줄 = 색 아이콘 · 제목 · 오른쪽 굵은 값.
  // 회색 설명 줄은 두지 않는다 — 설명 대신 오른쪽 값(이용권 'N개', 구독 가격, 소개 혜택).
  @override
  Widget build(BuildContext context) {
    final contact = [
      if (managerName != '담당자명' && managerName != companyName) managerName,
      if (phoneNumber != '전화번호') _formatPhone(phoneNumber),
    ].join(' · ');
    final subActive = _sub?.active ?? false;
    final logo = _getFullImageUrl(logoUrl);
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        color: AppColors.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              automaticallyImplyLeading: false,
              backgroundColor: AppColors.bgPage,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 52,
              titleSpacing: 20,
              title: Text('마이', style: AppTextStyles.tabTitle.copyWith(color: AppColors.textPrimary)),
            ),
            SliverList.list(
              children: [
                const SizedBox(height: 4),
                _Card(children: [
                  InkWell(
                    onTap: () async {
                      await Navigator.pushNamed(context, '/edit_profile');
                      if (mounted) _loadProfileInfo();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(children: [
                        logo.isEmpty
                            ? AppColorIcon.store
                            : CircleAvatar(radius: 24, backgroundColor: AppColors.bgMuted, backgroundImage: NetworkImage(logo)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(companyName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                            const SizedBox(height: 2),
                            Text(contact.isEmpty ? '프로필을 채워 주세요' : contact, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                          ]),
                        ),
                        _chevron,
                      ]),
                    ),
                  ),
                  const Divider(height: 1, thickness: 1, indent: 20, endIndent: 20, color: AppColors.bgPage),
                  const SizedBox(height: 4),
                  _Row(icon: AppColorIcon.instant, label: '즉시 게시 이용권', trailing: _passValue(_instant), onTap: _openPurchasePass),
                  if (_instant7 > 0)
                    _Row(icon: AppColorIcon.instant, label: '즉시 게시 7일권', trailing: _passValue(_instant7), onTap: _openPurchasePass),
                  _Row(icon: AppColorIcon.urgent, label: '긴급 호출 이용권', trailing: _passValue(_urgent), onTap: _openPurchasePass),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _openPurchasePass,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.bgMuted,
                          foregroundColor: AppColors.textPrimary,
                          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                        ),
                        child: const Text('이용권 사기'),
                      ),
                    ),
                  ),
                ]),
                // 알바일주 주력 = AI 알바 채용 (2026-11-12 대표) — 매니저 설정을 위에
                _Card(title: 'AI 일주 매니저', children: [
                  _Row(
                    icon: AppColorIcon.aiManager,
                    label: 'AI 매니저 설정',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiManagerScreen())),
                  ),
                  _Row(
                    icon: AppColorIcon.labor,
                    label: 'AI 노무 상담',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LaborConsultScreen())),
                  ),
                ]),
                _Card(title: '혜택', children: [
                  _Row(
                    icon: AppColorIcon.subscribe,
                    label: subActive ? '구독 관리' : '구독하기',
                    trailing: subActive
                        ? (_subLoading || _subLine() == null ? null : _valueText(_subLine()!))
                        : _BlueChip(_lowestSubPrice()),
                    onTap: () async {
                      await Navigator.pushNamed(context, subActive ? '/subscription/manage' : '/subscribe', arguments: 'mypage');
                      if (mounted) _refreshAll();
                    },
                  ),
                  _Row(
                    icon: AppColorIcon.referral,
                    label: '사장님 소개하기',
                    trailing: _valueText('즉시 게시 1장씩', color: AppColors.primary),
                    onTap: _openReferralSheet,
                  ),
                ]),
                _Card(children: [
                  _Row(icon: AppColorIcon.notice, label: '알림 설정', onTap: () => Navigator.pushNamed(context, '/notifications')),
                  _Row(icon: AppColorIcon.support, label: '고객센터', onTap: () => Navigator.pushNamed(context, '/support')),
                  _Row(icon: AppColorIcon.announce, label: '공지사항', onTap: () => Navigator.pushNamed(context, '/notices')),
                  _Row(icon: AppColorIcon.event, label: '이벤트', onTap: () => Navigator.pushNamed(context, '/events')),
                ]),
                _Card(children: [
                  _Row(icon: AppColorIcon.report, label: '신고 내역', onTap: () => Navigator.pushNamed(context, '/report-history')),
                  _Row(icon: AppColorIcon.block, label: '차단한 사용자', onTap: () => Navigator.pushNamed(context, '/blocked-users')),
                ]),
                _Card(children: [
                  _Row(icon: AppColorIcon.terms, label: '약관 및 정책', onTap: () => Navigator.pushNamed(context, '/terms-list')),
                  const AppBizInfoRow(),
                ]),
                const DevAccountSwitchButton(),
                // 계정 행동은 맨 아래 작은 글자로 (알바생 마이와 같음)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _confirmLogout,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          textStyle: AppTextStyles.body2,
                        ),
                        child: const Text('로그아웃'),
                      ),
                      const Text('|', style: AppTextStyles.caption),
                      TextButton(
                        onPressed: _confirmWithdraw,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          textStyle: AppTextStyles.body2,
                        ),
                        child: const Text('회원 탈퇴'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 앱에 있는 구독 상품 중 가장 싼 값 — '월 29,000원부터'
String _lowestSubPrice() {
  if (subscriptionProductConfigs.isEmpty) return '보기';
  final min = subscriptionProductConfigs.map((p) => p.price).reduce((a, b) => a < b ? a : b);
  return '월 ${NumberFormat('#,###').format(min)}원부터';
}

const _valueStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary);
const _chevron = Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary);

Widget _valueText(String s, {Color color = AppColors.textPrimary}) =>
    Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: _valueStyle.copyWith(color: color));

/// 흰 카드 한 묶음 (모서리 20, 좌우 12). 제목이 있으면 굵은 17 머리글.
class _Card extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const _Card({this.title, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Material(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.only(bottom: title == null ? 6 : 8, top: title == null ? 6 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text(title!, style: AppTextStyles.h3),
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// 줄 한 개 — 색 아이콘 · 제목 · 오른쪽 값(없으면 ›)
class _Row extends StatelessWidget {
  final Widget icon;
  final String label;
  final Widget? trailing;
  final VoidCallback onTap;
  const _Row({required this.icon, required this.label, this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          icon,
          const SizedBox(width: 14),
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
          ),
          const SizedBox(width: 8),
          trailing == null ? _chevron : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: trailing),
        ]),
      ),
    ),
  );
}

/// 오른쪽 파란 작은 버튼 모양(줄 전체가 눌림)
class _BlueChip extends StatelessWidget {
  final String label;
  const _BlueChip(this.label);

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary)),
  );
}
