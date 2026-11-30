// lib/presentation/screens/subscription_plans_screen.dart
//
// 알바일주 구독 플랜 선택 화면 (베이직/무제한 — 내부 키는 lite/pro)
import 'dart:async';
import 'package:iljujob/widget/app_ui.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import '../../data/services/iap_platform.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../config/messages.dart';
import '../../data/models/subscription_product_config.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/client_tracking_service.dart';
import 'potrone_screen.dart';

typedef _Plan = SubscriptionProductConfig;
const _plans = subscriptionProductConfigs;

class SubscriptionPlansScreen extends StatefulWidget {
  const SubscriptionPlansScreen({super.key, this.source});

  /// 어디서 들어왔나 — subscription_page_view 의 properties.source (진입점별 전환을 재기 위해)
  final String? source;
  @override
  State<SubscriptionPlansScreen> createState() =>
      _SubscriptionPlansScreenState();
}

class _SubscriptionPlansScreenState extends State<SubscriptionPlansScreen> {
  String _selectedPlan = 'lite';
  bool _processing = false;
  int? _userId;
  String? _companyName;
  String? _companyPhone;
  final InAppPurchasePlatform _iap = iap;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  final Set<String> _handledIds = {};
  final Map<String, String> _storePrices = {};
  String? _paymentAttemptId;
  String? _paymentPlan;

  void _trackPayment(String outcome, {String? reason, String? stage}) {
    final attemptId = _paymentAttemptId;
    if (attemptId == null) return;
    ClientTrackingService.instance.track(
      'payment_$outcome',
      attemptId: attemptId,
      properties: {
        'product': 'subscription_${_paymentPlan ?? _selectedPlan}',
        'provider': Platform.isIOS ? 'app_store' : 'portone',
        if (reason != null) 'reason': reason,
        if (stage != null) 'stage': stage,
        'source': widget.source ?? 'unknown',
      },
    );
    if (outcome == 'success' || outcome == 'cancel' || outcome == 'failed') {
      _paymentAttemptId = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadUser();
    if (Platform.isIOS) {
      _purchaseSub = _iap.purchaseStream.listen(_onPurchase, onError: (_) {});
      _loadStorePrices();
    }
    ClientTrackingService.instance.track(
      'subscription_page_view',
      properties: {'source': widget.source ?? 'unknown'},
    );
  }

  @override
  void dispose() {
    _purchaseSub?.cancel();
    super.dispose();
  }

  _Plan get _plan => _plans.firstWhere((p) => p.key == _selectedPlan);

  Future<void> _loadStorePrices() async {
    try {
      final response = await _iap.queryProductDetails(
        _plans.map((plan) => plan.iosId).toSet(),
      );
      if (!mounted) return;
      setState(() {
        for (final product in response.productDetails) {
          _storePrices[product.id] = product.price;
        }
      });
    } catch (_) {}
  }

  Future<void> _loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _userId = prefs.getInt('userId');
      _companyName = prefs.getString('companyName');
      _companyPhone = prefs.getString('companyPhone');
    });
  }

  Future<void> _purchase() async {
    if (_processing) return;
    final plan = _plan;
    _paymentAttemptId = const Uuid().v4();
    _paymentPlan = plan.key;
    _trackPayment('tap');
    ClientTrackingService.instance.track(
      'subscription_plan_tap',
      properties: {'plan': plan.key, 'source': widget.source ?? 'unknown'},
    );

    try {
      final status = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/subscription/status'),
      );
      if (status.statusCode != 200 ||
          (jsonDecode(status.body)
                  as Map<String, dynamic>)['v3ProductsPublic'] !=
              true) {
        if (mounted) _showError('새 구독 상품을 준비 중입니다. 잠시 뒤 다시 확인해 주세요.');
        _trackPayment(
          'failed',
          reason: 'product_unavailable',
          stage: 'eligibility',
        );
        return;
      }
    } catch (_) {
      _trackPayment(
        'failed',
        reason: 'status_check_failed',
        stage: 'eligibility',
      );
      if (mounted) _showError('구독 상품 상태를 확인할 수 없습니다. 잠시 뒤 다시 시도해 주세요.');
      return;
    }
    if (!mounted) return;

    if (checkoutProviderForPlatform(isIos: Platform.isIOS) ==
        CheckoutProvider.appStore) {
      await _purchaseStore(plan);
    } else {
      await _purchaseWithPortOne(plan);
    }
  }

  // iOS는 새 v3 상품 ID로 구매하되 화면의 플랜명은 유지한다.
  Future<void> _purchaseStore(_Plan plan) async {
    setState(() => _processing = true);
    try {
      final available = await _iap.isAvailable();
      if (!available) throw Exception('스토어를 사용할 수 없습니다');

      final productId = plan.iosId;
      final resp = await _iap.queryProductDetails({productId});
      if (resp.productDetails.isEmpty) {
        throw Exception('상품 정보를 불러올 수 없습니다. ($productId)');
      }
      await _startStorePurchase(
        PurchaseParam(productDetails: resp.productDetails.first),
      );
    } catch (e) {
      _trackPayment(
        'failed',
        reason: 'store_start_failed',
        stage: 'store_checkout',
      );
      setState(() => _processing = false);
      _showError(e.toString());
    }
  }

  // iOS 결제창 진입은 상품 조회 성공 후에만 센다.
  Future<void> _startStorePurchase(PurchaseParam purchaseParam) async {
    _trackPayment('start', stage: 'store_checkout');
    await _iap.buyNonConsumable(purchaseParam: purchaseParam);
  }

  void _onPurchase(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (!isSubscriptionProductId(p.productID)) continue;
      final purchaseKey =
          p.purchaseID ?? '${p.productID}-${p.transactionDate ?? ''}';
      if (_handledIds.contains(purchaseKey)) continue;

      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        _handledIds.add(purchaseKey);
        final activated = await _activateIosOnServer(p);
        if (activated) {
          _trackPayment('success', stage: 'server_verified');
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        } else {
          _trackPayment(
            'failed',
            reason: 'server_verification_failed',
            stage: 'fulfillment',
          );
          _handledIds.remove(purchaseKey);
        }
      } else if (p.status == PurchaseStatus.error) {
        _trackPayment('failed', reason: 'store_error', stage: 'store_checkout');
        setState(() => _processing = false);
        _showError('결제 중 오류가 발생했어요.');
      } else if (p.status == PurchaseStatus.canceled) {
        _trackPayment('cancel', stage: 'store_checkout');
        setState(() => _processing = false);
      }
    }
  }

  Future<bool> _activateIosOnServer(PurchaseDetails purchase) async {
    final token = purchase.verificationData.serverVerificationData;
    if (token.isEmpty) return false;
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/iap/verify'),
        body: {
          'platform': 'app_store',
          'productId': purchase.productID,
          'purchaseId': purchase.purchaseID,
          'token': token,
          'isReactivation': purchase.status == PurchaseStatus.restored,
        },
      );
      if (!mounted) return resp.statusCode == 200;
      if (resp.statusCode == 200) {
        final isNewProduct = purchase.productID.contains('.v3.');
        ClientTrackingService.instance.track(
          'subscription_success',
          properties: {'product_id': purchase.productID},
        );
        if (isNewProduct) {
          _showSuccess();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('기존 구독이 복원됐어요. 관리 화면에서 혜택을 확인해 주세요.')),
          );
        }
        return true;
      }
      _showError('구독 검증에 실패했어요. 결제는 다시 확인됩니다.');
      return false;
    } catch (_) {
      if (mounted) _showError('서버 연결 오류가 발생했어요. 결제는 다시 확인됩니다.');
      return false;
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _purchaseWithPortOne(_Plan plan) async {
    if (!mounted) return;
    setState(() => _processing = true);
    try {
      final status = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/subscription/status'),
      );
      if (status.statusCode != 200) {
        throw Exception('구독 상태를 확인할 수 없습니다. 잠시 뒤 다시 시도해 주세요.');
      }
      final current = jsonDecode(status.body) as Map<String, dynamic>;
      if (!mounted) return;
      if (current['active'] == true) {
        // 베이직 중 무제한 → 남은 날만큼 차액만 (11-04 A안). 그 외 중복 구매는 계속 막는다
        if (current['plan'] == 'lite' && plan.key == 'pro') {
          await _upgradeWithPortOne();
        } else {
          _trackPayment(
            'failed',
            reason: 'subscription_already_active',
            stage: 'eligibility',
          );
          _showError('현재 구독이 끝난 뒤 새 기간권을 구매해 주세요. 중복 결제를 막기 위해 결제창을 열지 않았어요.');
        }
        return;
      }
      _trackPayment('start', stage: 'portone_checkout');
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => PortonePaymentScreen(
                count: 1,
                companyName: _companyName ?? '알바일주',
                companyPhone: _companyPhone ?? '',
                amount: plan.price,
                productName: '알바일주 ${plan.name} 구독',
              ),
        ),
      );
      if (result is Map && result['imp_uid'] != null) {
        await _activatePortOneOnServer(result['imp_uid']?.toString());
      } else {
        _trackPayment('cancel', stage: 'portone_checkout');
      }
    } catch (_) {
      _trackPayment(
        'failed',
        reason: 'checkout_error',
        stage: 'portone_checkout',
      );
      if (mounted) _showError(Msg.server);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _upgradeWithPortOne() async {
    final q = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/subscription/upgrade-quote'),
    );
    final quote =
        q.statusCode == 200 ? (jsonDecode(q.body) as Map)['quote'] : null;
    if (quote is! Map || !mounted) {
      _trackPayment(
        'failed',
        reason: 'upgrade_quote_unavailable',
        stage: 'eligibility',
      );
      _showError('지금은 업그레이드할 수 없어요. 고객센터로 문의해 주세요.');
      return;
    }
    final amount = (quote['amount'] as num).toInt();
    final days = quote['remainingDays'];
    final go = await showAppSheet(
      context,
      title: '무제한으로 바로 바꿀까요?',
      message:
          '베이직이 $days일 남았어요.\n남은 기간의 차액 ${NumberFormat('#,###').format(amount)}원만 결제하면 지금부터 무제한이에요.\n끝나는 날은 그대로예요.',
      confirmLabel: '${NumberFormat('#,###').format(amount)}원 결제',
      cancelLabel: '닫기',
    );
    if (!go || !mounted) {
      _trackPayment('cancel', stage: 'upgrade_confirmation');
      return;
    }
    ClientTrackingService.instance.track(
      'subscription_upgrade_tap',
      properties: {'amount': amount, 'days': days},
    );
    _trackPayment('start', stage: 'portone_checkout');
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PortonePaymentScreen(
              count: 1,
              companyName: _companyName ?? '알바일주',
              companyPhone: _companyPhone ?? '',
              amount: amount,
              productName: '알바일주 무제한 업그레이드 ($days일)',
            ),
      ),
    );
    if (result is! Map || result['imp_uid'] == null || !mounted) {
      _trackPayment('cancel', stage: 'portone_checkout');
      return;
    }
    final resp = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/subscription/upgrade'),
      body: {'impUid': result['imp_uid'].toString()},
    );
    if (!mounted) return;
    if (resp.statusCode == 200) {
      _trackPayment('success', stage: 'server_verified');
      ClientTrackingService.instance.track(
        'subscription_success',
        properties: {'plan': 'pro', 'upgrade': true},
      );
      _showSuccess();
    } else {
      _trackPayment(
        'failed',
        reason: 'server_verification_failed',
        stage: 'fulfillment',
      );
      final msg = (jsonDecode(resp.body) as Map?)?['message']?.toString();
      _showError(msg ?? '업그레이드에 실패했어요. 고객센터로 문의해 주세요.');
    }
  }

  Future<bool> _activatePortOneOnServer(String? impUid) async {
    if (impUid == null || impUid.isEmpty) return false;
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/subscription/activate'),
        body: {'clientId': _userId, 'plan': _selectedPlan, 'impUid': impUid},
      );
      if (!mounted) return resp.statusCode == 200;
      if (resp.statusCode == 200) {
        _trackPayment('success', stage: 'server_verified');
        ClientTrackingService.instance.track(
          'subscription_success',
          properties: {'plan': _selectedPlan},
        );
        _showSuccess();
        return true;
      }
      _showError('구독 활성화에 실패했어요. 고객센터에 문의해주세요.');
      _trackPayment(
        'failed',
        reason: 'server_verification_failed',
        stage: 'fulfillment',
      );
      return false;
    } catch (_) {
      _trackPayment('failed', reason: 'network_error', stage: 'fulfillment');
      if (mounted) _showError(Msg.server);
      return false;
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    showAppSheet(context, title: '진행하지 못했어요', message: msg);
  }

  void _showSuccess() {
    showModalBottomSheet(
      showDragHandle: false, // 투명 배경에 직접 그린 시트 — 테마 손잡이와 겹친다
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        final bottom = MediaQuery.of(context).viewPadding.bottom;
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.xxl),
            ),
          ),
          padding: EdgeInsets.fromLTRB(20, 28, 20, 24 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  size: 32,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '구독이 시작되었어요!',
                style: TextStyle(
                  fontSize: AppFontSize.h2,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'Jalnan2TTF',
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_plan.name} 플랜의 기간 혜택이 시작됐어요.\n즉시게시·먼저 연락·지도 알림 잔여량을 확인해 주세요.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFontSize.button,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.pop(context, true);
                  },
                  child: const Text('확인'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgBase,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '뒤로',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('구독 플랜'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppColors.border),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 헤더
                    // 60일 페이지 본 28명 중 플랜 누름 5명(11-03). 막연한 '더 빠르게' 대신 따로 살 때와의 비교를 먼저.
                    // '구독이 더 저렴해요'는 베이직(29,000원/3회 = 회당 9,667원)엔 틀린 말이었다(11-15) — 맞는 비교만
                    const Text(
                      '한 달에 공고를\n여러 번 올린다면',
                      style: TextStyle(
                        fontSize: AppFontSize.h2,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '즉시 게시 이용권은 1장 8,900원이에요',
                      style: TextStyle(
                        fontSize: AppFontSize.body2,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // 플랜 카드들
                    ..._plans.map(
                      (plan) => _PlanCard(
                        plan: plan,
                        displayPrice:
                            Platform.isIOS
                                ? (_storePrices[plan.iosId] ?? '가격 확인 중')
                                : null,
                        selected: plan.key == _selectedPlan,
                        onTap: () => setState(() => _selectedPlan = plan.key),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // 비교표
                    _CompareTable(selectedPlan: _selectedPlan),

                    const SizedBox(height: 20),

                    // 유의사항
                    _Notice(isStoreBilling: Platform.isIOS),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),

            // 하단 CTA
            _BottomCta(
              plan: _plan,
              displayPrice:
                  Platform.isIOS
                      ? (_storePrices[_plan.iosId] ?? '가격 확인 중')
                      : null,
              processing: _processing,
              onPurchase: _purchase,
            ),
          ],
        ),
      ),
    );
  }
}

// ── 플랜 카드 ─────────────────────────────────────────────
// 플랜별 색(프로 주황·라이트 회색 테두리)·그림자·아이콘 칩 4개 → 큰 선택 규칙(연파랑+파란 테두리) 하나.
// 칩 내용은 아래 비교표와 같아서 카드엔 핵심 세 가지만 한 줄로.
class _PlanCard extends StatelessWidget {
  final _Plan plan;
  final String? displayPrice;
  final bool selected;
  final VoidCallback onTap;
  const _PlanCard({
    required this.plan,
    required this.displayPrice,
    required this.selected,
    required this.onTap,
  });

  // 따로 살 때와 비교 (pass_product_config: 1장 8,900 · 3장 24,900 · 10장 69,900).
  // 무제한: 13건 = 69,900+24,900 = 94,800 < 95,000, 14건부터 따로 사는 게 더 비싸다.
  // ponytail: 가격이 바뀌면 손으로 고친다 — 상품표에서 계산하는 건 가격이 다시 바뀔 때.
  static const _anchor = {
    // 4회 = 회당 7,250원 < 이용권 1장 8,900원 (11-23 3→4회)
    'lite': '즉시 게시 1회 7,250원 — 이용권 1장(8,900원)보다 저렴하고 먼저 연락 10명까지',
    'pro': '한 달 공고 14건부터 따로 사는 것보다 저렴해요',
  };

  @override
  Widget build(BuildContext context) {
    final summary = [
      plan.unlimitedInstant ? '즉시 게시 무제한' : '즉시 게시 ${plan.instantCredits}회',
      '먼저 연락 ${plan.directMonthly}명',
      plan.aiJobMonthly < 0 ? 'AI 공고문 무제한' : 'AI 공고문 ${plan.aiJobMonthly}회',
    ].join(' · ');
    final price =
        displayPrice ?? '${NumberFormat('#,###').format(plan.price)}원';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppSelectCard(
        selected: selected,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 22,
                color: selected ? AppColors.primary : AppColors.textDisabled,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          plan.name,
                          style: AppTextStyles.body1.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (plan.recommended) ...[
                          const SizedBox(width: 6),
                          const JobSignalBadge(label: '추천'),
                        ],
                        const Spacer(),
                        Text(
                          displayPrice == '가격 확인 중' ? price : '$price/월',
                          style: AppTextStyles.body1.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(summary, style: AppTextStyles.body2),
                    const SizedBox(height: 6),
                    Text(
                      keepWords(_anchor[plan.key] ?? ''),
                      style: AppTextStyles.body2.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 비교표 ────────────────────────────────────────────────
class _CompareTable extends StatelessWidget {
  final String selectedPlan;
  const _CompareTable({required this.selectedPlan});

  static const _rows = [
    ['즉시 게시', '월 4회', '무제한'],
    ['먼저 연락', '월 10명', '월 50명'],
    ['공고당 연락', '10명', '20명'],
    ['지도 알림', '월 2회', '월 8회'],
    ['공고당 알림', '1회', '2회'],
    ['AI 공고문', '월 3회', '무제한'],
    // 서버 lib/aiEntitlement.js — 2027-01-15부터 무료 사장님은 막히고 구독은 모든 공고에서 쓴다
    ['AI 지원자 응대', '포함', '포함'],
    ['자동 대타', '포함', '포함'],
    ['공고 살리기 고치기', '포함', '포함'],
    ['근로계약서', '월 10건', '무제한'],
    ['단골 다시 부르기', '무제한', '무제한'],
    ['우선 상담', '-', '포함'],
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        children: [
          // 헤더
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              color: AppColors.bgMuted,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadius.lg - 1),
              ),
            ),
            child: const Row(
              children: [
                Expanded(flex: 2, child: SizedBox()),
                Expanded(
                  child: Center(
                    child: Text(
                      '베이직',
                      style: TextStyle(
                        fontSize: AppFontSize.caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '무제한',
                      style: TextStyle(
                        fontSize: AppFontSize.caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ..._rows.asMap().entries.map((e) {
            final i = e.key;
            final row = e.value;
            return Container(
              decoration: BoxDecoration(
                border:
                    i < _rows.length - 1
                        ? const Border(
                          bottom: BorderSide(
                            color: AppColors.border,
                            width: 0.5,
                          ),
                        )
                        : null,
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: Text(
                        row[0],
                        style: const TextStyle(
                          fontSize: AppFontSize.meta,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  ...List.generate(2, (col) {
                    final val = row[col + 1];
                    final isNone = val == '-';
                    return Expanded(
                      child: Center(
                        child:
                            isNone
                                ? const Text(
                                  '-',
                                  style: TextStyle(
                                    fontSize: AppFontSize.meta,
                                    color: AppColors.textDisabled,
                                  ),
                                )
                                : Text(
                                  val,
                                  style: const TextStyle(
                                    fontSize: AppFontSize.meta,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ── 유의사항 ─────────────────────────────────────────────
class _Notice extends StatelessWidget {
  const _Notice({required this.isStoreBilling});
  final bool isStoreBilling;
  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: AppFontSize.caption,
      color: AppColors.textSecondary,
      height: 1.6,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '유의사항',
            style: TextStyle(
              fontSize: AppFontSize.meta,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isStoreBilling
                ? '• 구독은 App Store에서 자동 갱신됩니다.'
                : '• Android는 PortOne 30일 결제이며 자동 갱신되지 않습니다.',
            style: style,
          ),
          const Text('• 제공량은 결제 기간마다 초기화되며 이월되지 않습니다.', style: style),
          const Text('• 구독 취소 시 만료일까지 혜택이 유지됩니다.', style: style),
          const Text('• 결제는 구독 선택 즉시 이루어집니다.', style: style),
        ],
      ),
    );
  }
}

// ── 하단 CTA ─────────────────────────────────────────────
class _BottomCta extends StatelessWidget {
  final _Plan plan;
  final String? displayPrice;
  final bool processing;
  final VoidCallback onPurchase;
  const _BottomCta({
    required this.plan,
    required this.displayPrice,
    required this.processing,
    required this.onPurchase,
  });

  // 버튼 글자는 행동만, 얼마·어떻게 결제되는지는 버튼 위 한 줄 (공고 올리기 결제 버튼과 같은 규칙)
  @override
  Widget build(BuildContext context) {
    final checking = displayPrice == '가격 확인 중';
    final price =
        displayPrice ?? '${NumberFormat('#,###').format(plan.price)}원';
    final note =
        checking
            ? 'App Store 가격을 확인하고 있어요'
            : Platform.isIOS
            ? '매월 $price 자동 결제 · 언제든 해지할 수 있어요'
            : '$price · 30일 이용 · 자동으로 다시 결제되지 않아요';
    return AppBottomBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(note, style: AppTextStyles.body2, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          AppPrimaryButton(
            label: '${plan.name} 구독하기',
            loading: processing,
            onPressed: onPurchase,
          ),
        ],
      ),
    );
  }
}
