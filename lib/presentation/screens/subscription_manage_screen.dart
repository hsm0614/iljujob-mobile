// lib/screens/payment/subscription_manage_screen.dart
import 'dart:async';
import 'package:iljujob/widget/app_ui.dart';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../../data/services/iap_platform.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/constants.dart';
import '../../data/services/ai_api.dart';
import '../../data/services/authenticated_http_client.dart';
import '../widgets/albailju_common.dart';
import '../../config/app_theme.dart';
import '../../data/models/subscription_product_config.dart';
import '../../widget/app_color_icons.dart';
import '../../widget/app_toss.dart';
import 'package:intl/intl.dart';

// ─── 플랜 레이블 ─────────────────────────────────────────────────
String _planLabel(String? plan) {
  switch (plan?.toLowerCase()) {
    case 'lite':
      return '베이직';
    case 'standard':
      return '스탠다드';
    case 'pro':
      return '무제한';
    default:
      return plan?.toUpperCase() ?? '';
  }
}

// ─── 화면 ────────────────────────────────────────────────────────
class SubscriptionManageScreen extends StatefulWidget {
  const SubscriptionManageScreen({super.key});
  @override
  State<SubscriptionManageScreen> createState() =>
      _SubscriptionManageScreenState();
}

class _SubscriptionManageScreenState extends State<SubscriptionManageScreen> {
  bool _loading = true;
  bool _active = false;
  String? _plan;
  String? _entitlementVersion;
  DateTime? _expiresAt;
  bool? _isTrial;
  bool _canceled = false;
  int? _instantRemaining;
  int? _directRemaining;
  int? _pushRemaining;
  StreamSubscription<List<PurchaseDetails>>? _restoreSubscription;
  Timer? _restoreTimeout;
  final Set<String> _restoredPurchaseKeys = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _restoreTimeout?.cancel();
    _restoreSubscription?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final api = AiApi(baseUrl);
      final s = await api.fetchMySubscription();
      if (!mounted) return;
      setState(() {
        _active = s.active;
        _plan = s.plan;
        _entitlementVersion = s.entitlementVersion;
        _expiresAt = s.expiresAt;
        _isTrial = s.isTrial;
        _canceled = s.canceled;
        _instantRemaining = s.instantRemaining;
        _directRemaining = s.directMonthlyRemaining;
        _pushRemaining = s.pushMonthlyRemaining;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openStore() async {
    final Uri url;
    if (Platform.isAndroid) {
      _toast('Android 구독은 PortOne 30일 결제이며 자동 갱신되지 않아요.');
      return;
    } else if (Platform.isIOS) {
      url = Uri.parse('itms-apps://apps.apple.com/account/subscriptions');
    } else {
      _toast('이 플랫폼에서는 지원하지 않아요.');
      return;
    }
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      _toast('스토어를 열 수 없어요.');
    }
  }

  Future<void> _restore() async {
    if (Platform.isAndroid) {
      await _refresh();
      _toast('PortOne 결제 내역을 서버에서 다시 확인했어요.');
      return;
    }
    try {
      await _restoreSubscription?.cancel();
      _restoreTimeout?.cancel();
      _restoredPurchaseKeys.clear();
      _restoreSubscription = iap.purchaseStream.listen(
        _handleRestoredPurchases,
        onError: (_) => _toast('복원 결과를 확인하지 못했어요.'),
      );
      _restoreTimeout = Timer(const Duration(seconds: 30), () {
        _restoreSubscription?.cancel();
        _restoreSubscription = null;
      });
      await iap.restorePurchases();
      _toast('복원을 요청했어요. 스토어 결과를 확인할게요.');
    } catch (e) {
      _toast('복원 실패: $e');
    }
  }

  Future<void> _handleRestoredPurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.status != PurchaseStatus.restored &&
          purchase.status != PurchaseStatus.purchased) {
        continue;
      }
      if (!isSubscriptionProductId(purchase.productID)) continue;
      // 안드로이드는 포트원 결제라 스토어 구매가 올라올 일이 없다.
      // 혹시 올라와도 서버가 google_play 를 받지 않으므로 여기서 끊는다.
      if (!Platform.isIOS) continue;
      final key =
          purchase.purchaseID ??
          '${purchase.productID}-${purchase.transactionDate ?? ''}';
      if (!_restoredPurchaseKeys.add(key)) continue;

      final token = purchase.verificationData.serverVerificationData;
      if (token.isEmpty) {
        _restoredPurchaseKeys.remove(key);
        continue;
      }
      try {
        final response = await AuthenticatedHttpClient.postJson(
          Uri.parse('$baseUrl/api/iap/verify'),
          body: {
            'platform': 'app_store',
            'productId': purchase.productID,
            'purchaseId': purchase.purchaseID,
            'token': token,
            'isReactivation': true,
          },
        );
        if (response.statusCode != 200) {
          _restoredPurchaseKeys.remove(key);
          if (mounted) _toast('구독 복원 검증에 실패했어요.');
          continue;
        }
        if (purchase.pendingCompletePurchase) {
          await iap.completePurchase(purchase);
        }
        if (mounted) {
          await _refresh();
          _toast('구독 권리를 복원했어요.');
        }
        _restoreTimeout?.cancel();
        await _restoreSubscription?.cancel();
        _restoreSubscription = null;
      } catch (_) {
        _restoredPurchaseKeys.remove(key);
        if (mounted) _toast('서버 연결 오류로 복원을 확인하지 못했어요.');
      }
    }
  }

  String _remainText() {
    final ex = _expiresAt;
    if (ex == null) return '-';
    final diff = ex.difference(DateTime.now());
    if (diff.isNegative) return '만료됨';
    final d = diff.inDays;
    final h = diff.inHours % 24;
    if (d > 0) return 'D-$d';
    if (h > 0) return '$h시간 남음';
    return '${diff.inMinutes % 60}분 남음';
  }

  String _expiresText() {
    final ex = _expiresAt;
    if (ex == null) return '-';
    final d = ex.toLocal();
    return '${d.year}.${_p(d.month)}.${_p(d.day)}';
  }

  static String _p(int n) => n.toString().padLeft(2, '0');

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // 토스형 (#719, 대표 12-02 시안): 왕관 + 플랜 카드(결제일·남은 기간 줄) → 남은 혜택 숫자 칸 → 색 아이콘 메뉴 줄.
  // 회색 설명 줄 대신 오른쪽 값, 맨 아래 안내문은 '해지하면 · 기간 끝까지 사용' 줄로.
  @override
  Widget build(BuildContext context) {
    final label = _planLabel(_plan);
    final plan = subscriptionProductConfigs.where((p) => p.key == _plan?.toLowerCase()).firstOrNull;
    final pro = subscriptionProductConfigs.where((p) => p.key == 'pro').firstOrNull;
    final hasRemaining = _entitlementVersion == 'v3' &&
        (_instantRemaining != null || _directRemaining != null || _pushRemaining != null);
    final benefits = _active
        ? subscriptionBenefitLabels(_plan?.toLowerCase(), _entitlementVersion)
        : const <String>[];
    final title = !_active
        ? '구독하지 않았어요'
        : label.isEmpty
        ? '구독 중'
        : '$label 구독 중';
    // iOS 자동 갱신만 '다음 결제일'. Android(PortOne 30일)·해지 예약은 '만료일'
    final renews = Platform.isIOS && !_canceled;

    // '3 / 4회' — 전체 횟수는 앱 상품표(catalog와 같은 값)
    TossStat remain(String k, int? left, int? total, String unit) => TossStat(
      k,
      Text.rich(TextSpan(children: [
        TextSpan(text: '${left ?? 0}'),
        TextSpan(
          text: total == null || total <= 0 ? unit : ' / $total$unit',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textTertiary),
        ),
      ])),
    );

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AlbailjuAppBar(
        title: '구독 관리',
        actions: [
          IconButton(
            tooltip: '새로고침',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body:
          _loading
              ? const AppSkeletonList(rows: 4)
              : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
                  children: [
                    TossCard(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                        child: Row(
                          children: [
                            AppColorIcon.crown,
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary, letterSpacing: -0.4)),
                            ),
                            if (_isTrial == true) ...[
                              const SizedBox(width: 6),
                              const TossBadge('체험 중', tone: TossBadgeTone.green),
                            ],
                            if (_active && _entitlementVersion == 'legacy_v1') ...[
                              const SizedBox(width: 6),
                              const TossBadge('기존 혜택 유지'),
                            ],
                          ],
                        ),
                      ),
                      if (_active) ...[
                        TossRow(icon: AppColorIcon.calendar, label: renews ? '다음 결제일' : '만료일', trailing: tossValue(_expiresText())),
                        TossRow(icon: AppColorIcon.clock, label: '남은 기간', trailing: tossValue(_remainText())),
                      ] else
                        const Padding(
                          padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
                          child: Text('구독하면 즉시 게시와 먼저 연락하기를 매달 쓸 수 있어요',
                              style: TextStyle(fontSize: 15, color: AppColors.textBody, height: 1.4)),
                        ),
                    ]),
                    if (hasRemaining)
                      TossCard(title: '이번 기간 남은 혜택', children: [
                        const SizedBox(height: 10),
                        TossStats([
                          _instantRemaining == -1 || (plan?.unlimitedInstant ?? false)
                              ? TossStat.text('즉시 게시', '무제한')
                              : remain('즉시 게시', _instantRemaining, plan?.instantCredits, '회'),
                          remain('먼저 연락', _directRemaining, plan?.directMonthly, '명'),
                          remain('지도 알림', _pushRemaining, plan?.pushMonthly, '회'),
                        ]),
                        const SizedBox(height: 12),
                      ])
                    else if (benefits.isNotEmpty)
                      // 체험·기존(legacy) 구독은 남은 수가 없어 혜택 글자 목록으로
                      TossCard(title: '혜택', children: [
                        for (final b in benefits)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 3),
                                  child: Icon(Icons.check_rounded, size: 18, color: AppColors.textPrimary),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(b, style: const TextStyle(fontSize: 15, color: AppColors.textPrimary, height: 1.45))),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                      ]),
                    TossCard(children: [
                      // 베이직 → 무제한: 지금은 구독 중이면 플랜 화면으로 가는 길이 없었다. 결제는 플랜 화면이 한다(차액 결제 포함)
                      if (_active && _plan?.toLowerCase() == 'lite' && pro != null)
                        TossRow(
                          icon: AppColorIcon.instant,
                          label: '${pro.name} 플랜',
                          trailing: TossBlueChip('월 ${NumberFormat('#,###').format(pro.price)}원'),
                          onTap: () async {
                            final result = await Navigator.pushNamed(context, '/subscribe', arguments: 'manage');
                            if (mounted && result == true) await _refresh();
                          },
                        ),
                      if (_active || !Platform.isIOS)
                        TossRow(
                          icon: AppColorIcon.appStore,
                          label: Platform.isIOS ? '구독 변경·해지' : '결제 방식 안내',
                          trailing: tossValue(Platform.isIOS ? 'App Store' : '30일 · 자동 결제 없음'),
                          onTap: _openStore,
                        ),
                      TossRow(
                        icon: AppColorIcon.restore,
                        label: Platform.isIOS ? '구매 복원' : '결제 상태 다시 확인',
                        onTap: _restore,
                      ),
                      TossRow(
                        icon: AppColorIcon.mail,
                        label: '구독 문의',
                        onTap:
                            () => launchUrl(
                              Uri(
                                scheme: 'mailto',
                                path: 'support@albailju.co.kr',
                                queryParameters: {
                                  'subject': '[알바일주] 구독 문의',
                                  'body': '문의 내용을 입력해주세요.',
                                },
                              ),
                            ),
                      ),
                      if (_active)
                        TossRow(
                          icon: AppColorIcon.info,
                          label: Platform.isIOS ? '해지하면' : '기간이 끝나면',
                          trailing: tossValue(Platform.isIOS ? '기간 끝까지 사용' : '다시 결제해 이어 쓰기'),
                        ),
                    ]),
                  ],
                ),
              ),
      bottomNavigationBar:
          !_loading && !_active
              ? AppBottomBar(
                child: AppPrimaryButton(
                  label: '구독 플랜 보기',
                  onPressed: () async {
                    final result = await Navigator.pushNamed(context, '/subscribe', arguments: 'manage');
                    if (!mounted) return;
                    if (result == true) {
                      await _refresh();
                      _toast('구독을 시작했어요');
                    }
                  },
                ),
              )
              : null,
    );
  }
}

