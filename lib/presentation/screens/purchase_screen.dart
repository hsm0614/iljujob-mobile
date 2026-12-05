// File: lib/presentation/screens/purchase_pass_screen.dart
import 'dart:async';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/widget/app_color_icons.dart';
import 'package:iljujob/widget/app_toss.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../data/services/iap_platform.dart';

import '../../config/constants.dart';
import '../../data/models/pass_product_config.dart';
import '../../data/services/commerce_catalog_service.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/client_tracking_service.dart';
import 'potrone_screen.dart';

// ── 디자인 토큰 ──
// 긴급호출 색(2026-10 빨강→주황). 이름은 호환 때문에 유지

// ── iOS 상품 ID ──
const _kIosInstant = {
  1: 'com.iljujob.pass1',
  3: 'com.iljujob.pass10',
  5: 'com.iljujob.pass20',
  10: 'com.iljujob.pass30',
};
const _kIosUrgent1 = 'com.iljujob.urgent1';
const _kIosInstant7 = 'com.iljujob.pass7d1';

bool _isPassProduct(String id) =>
    _kIosInstant.values.contains(id) ||
    id == _kIosUrgent1 ||
    id == _kIosInstant7;

// 서버는 구독 무제한을 -1로 준다(pass.js).
String _countLabel(int n) => n < 0 ? '무제한' : '$n개';

class _StoreVerifyFailure implements Exception {
  final String message;
  // 400: 다시 보내도 안 되는 거래(번들·상품 불일치 등). 그 외는 재시도 대상.
  final bool permanent;
  const _StoreVerifyFailure(this.message, {required this.permanent});
  @override
  String toString() => message;
}

class PurchasePassScreen extends StatefulWidget {
  final bool fromPostJob;
  /// 0 = 즉시 게시, 1 = 긴급 호출(홈 노출 현황의 '맨 위로 올리기', #393)
  final int initialTab;
  const PurchasePassScreen({super.key, this.fromPostJob = false, this.initialTab = 0});
  @override
  State<PurchasePassScreen> createState() => _PurchasePassScreenState();
}

class _PurchasePassScreenState extends State<PurchasePassScreen>
    with TickerProviderStateMixin {
  late final TabController _tabCtrl;

  // 잔여
  int remainingInstant = 0;
  int remainingInstant7 = 0;
  int remainingUrgent = 0;
  int _urgentPrice = 13900;
  List<Map<String, dynamic>> _instantOptions = const [];
  bool _catalogReady = false;

  String companyName = '';
  String companyPhone = '';

  final formatter = NumberFormat('#,###');

  // IAP
  final InAppPurchasePlatform _iap = iap;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  Completer<PurchaseDetails>? _purchaseCompleter;
  bool _isPurchasing = false;
  String? _pendingPassType; // 결제 중인 패스 타입
  final Set<String> _handledPurchaseIds = {};
  String? _paymentAttemptId;

  void _trackPayment(String outcome, {String? reason, String? stage}) {
    final attemptId = _paymentAttemptId;
    if (attemptId == null) return;
    ClientTrackingService.instance.track(
      'payment_$outcome',
      attemptId: attemptId,
      properties: {
        'product': _pendingPassType ?? 'pass',
        'provider': Platform.isIOS ? 'app_store' : 'portone',
        if (reason != null) 'reason': reason,
        if (stage != null) 'stage': stage,
      },
    );
    if (outcome == 'success' || outcome == 'cancel' || outcome == 'failed') {
      _paymentAttemptId = null;
    }
  }

  void _beginPayment(String passType) {
    _paymentAttemptId = const Uuid().v4();
    _pendingPassType = passType;
    _trackPayment('tap');
  }

  String formatPrice(int n) => '${formatter.format(n)}원';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1));
    _refreshPassCount();
    _loadCatalog();
    _loadUserInfo();
    // 끝나지 않은 거래는 아래 리스너가 서버 검증 후에 완료한다.
    // 예전엔 화면 진입 시 검증 없이 전부 강제 종료해서, 검증이 실패했던 결제는 이용권 없이 사라졌다.
    if (Platform.isIOS) {
      _purchaseSub = _iap.purchaseStream.listen(
        _onPurchaseUpdated,
        onDone: () => _purchaseSub?.cancel(),
        onError: (e) {
          if (mounted) _showErrorDialog('결제 오류: $e');
        },
      );
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _purchaseSub?.cancel();
    super.dispose();
  }

  bool get _purchaseCompleterIsDone =>
      _purchaseCompleter == null || _purchaseCompleter!.isCompleted;

  // ─── 잔여 조회 ───────────────────────────────────────

  Future<void> _refreshPassCount() async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId') ?? 0;
    final res = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/pass/remain?clientId=$clientId'),
    );
    if (res.statusCode == 200 && mounted) {
      final data = jsonDecode(res.body);
      setState(() {
        remainingInstant =
            int.tryParse('${data['instant'] ?? data['remaining'] ?? 0}') ?? 0;
        remainingUrgent = int.tryParse('${data['urgent'] ?? 0}') ?? 0;
        remainingInstant7 = int.tryParse('${data['instant7'] ?? 0}') ?? 0;
      });
    }
  }

  // iOS는 애플이 실제로 받는 가격을 보여 준다. App Store Connect 가격이 상품표와 달라도
  // 화면 금액과 결제창 금액이 어긋나지 않게(2026-11-20: 5장 화면 36,900원 · 애플 22,000원).
  Future<void> _applyStorePrices(List<Map<String, dynamic>> options) async {
    try {
      final resp = await _iap.queryProductDetails({
        ..._kIosInstant.values,
        _kIosInstant7,
        _kIosUrgent1,
      });
      final won = {
        for (final p in resp.productDetails)
          if (p.currencyCode == 'KRW') p.id: p.rawPrice.round(),
      };
      for (final o in options) {
        final id =
            o['passType'] == 'instant_7d'
                ? _kIosInstant7
                : _kIosInstant[o['count']];
        if (won[id] != null) o['price'] = won[id];
      }
      final urgent = won[_kIosUrgent1];
      if (urgent != null) _urgentPrice = urgent;
    } catch (_) {}
  }

  Future<void> _loadCatalog() async {
    try {
      final products = await const CommerceCatalogService().fetchProducts();
      final options = instantOptionsForCatalog(products);
      if (Platform.isIOS) await _applyStorePrices(options);
      if (mounted) {
        setState(() {
          _instantOptions = options;
          _catalogReady = options.isNotEmpty;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _catalogReady = false);
    }
  }

  Future<void> _loadUserInfo() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      companyName = prefs.getString('companyName') ?? '';
      companyPhone =
          prefs.getString('companyPhone') ?? prefs.getString('userPhone') ?? '';
    });
  }

  // ─── 에러 다이얼로그 ──────────────────────────────────
  void _showErrorDialog(String msg) {
    if (!mounted) return;
    showAppSheet(context, title: '진행하지 못했어요', message: msg);
  }

  // ─── iOS JWS 서버 검증 ────────────────────────────────
  Future<void> _verifyIosOnServer({
    required String productId,
    required String transactionId,
    required String jwsTransaction,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId') ?? 0;
    final res = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/pass/verify-ios'),
      headers: {'Accept': 'application/json'},
      body: {
        'clientId': clientId,
        'productId': productId,
        'transactionId': transactionId,
        'jwsTransaction': jwsTransaction,
      },
    );
    if (res.statusCode != 200) {
      String msg = '검증 실패';
      try {
        msg = jsonDecode(res.body)['message'] ?? msg;
      } catch (_) {}
      throw _StoreVerifyFailure(msg, permanent: res.statusCode == 400);
    }
  }

  // ─── iOS IAP 구매 ─────────────────────────────────────
  Future<void> _buyWithIAP(String productId, String passType) async {
    if (!mounted) return;
    if (_isPurchasing ||
        (_purchaseCompleter != null && !_purchaseCompleter!.isCompleted)) {
      return;
    }

    setState(() => _isPurchasing = true);
    _handledPurchaseIds.clear();
    _beginPayment(passType);
    _purchaseCompleter = Completer<PurchaseDetails>();

    try {
      final available = await _iap.isAvailable();
      if (!available) {
        throw Exception('IAP 서비스를 사용할 수 없습니다 (isAvailable=false)');
      }

      final resp = await _iap.queryProductDetails({productId});

      // 디버그: 콘솔에서 확인
      debugPrint('🛒 IAP query [$productId]');
      debugPrint('  found: ${resp.productDetails.map((p) => p.id).toList()}');
      debugPrint('  notFound: ${resp.notFoundIDs}');
      debugPrint('  error: ${resp.error}');

      if (resp.productDetails.isEmpty) {
        final detail =
            resp.notFoundIDs.isNotEmpty
                ? '스토어에 상품 ID가 없음: ${resp.notFoundIDs}'
                : resp.error != null
                ? '스토어 오류: ${resp.error?.message}'
                : '알 수 없는 오류';
        throw Exception('상품 조회 실패\n$detail');
      }

      _trackPayment('start', stage: 'store_checkout');
      await _iap.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: resp.productDetails.first),
        // 서버 검증과 이용권 지급이 끝난 뒤에만 consume한다.
        // 먼저 consume하면 검증 실패 시 구매를 다시 전달받을 수 없다.
        autoConsume: false,
      );

      await _purchaseCompleter!.future.timeout(const Duration(minutes: 5));
      if (mounted) await _refreshPassCount();
    } catch (e) {
      _trackPayment(
        'failed',
        reason: 'store_or_verification_error',
        stage: 'app_store',
      );
      if (mounted) _showErrorDialog('결제 처리 중 오류: $e');
    } finally {
      _pendingPassType = null;
      _purchaseCompleter = null;
      if (mounted) setState(() => _isPurchasing = false);
    }
  }

  // ─── IAP 이벤트 처리 ─────────────────────────────────
  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.status == PurchaseStatus.pending) {
        if (mounted && !_isPurchasing) setState(() => _isPurchasing = true);
        continue;
      }

      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        // 이 화면은 이용권 상품만 처리한다. 구독 거래는 구독 화면이 검증·완료한다.
        if (!_isPassProduct(p.productID)) continue;
        final purchaseKey =
            p.purchaseID ?? '${p.productID}-${p.transactionDate ?? ''}';
        if (_handledPurchaseIds.contains(purchaseKey)) {
          // 같은 거래 이벤트가 서버 검증 중 다시 올 수 있다. 첫 이벤트가 검증을
          // 끝내기 전에 여기서 완료하면 결제만 끝나고 이용권이 유실될 수 있다.
          continue;
        }
        _handledPurchaseIds.add(purchaseKey);

        try {
          if (Platform.isIOS) {
            final jws = p.verificationData.serverVerificationData;
            if (jws.isEmpty) throw Exception('JWS 트랜잭션이 없습니다.');
            await _verifyIosOnServer(
              productId: p.productID,
              transactionId: p.purchaseID ?? '',
              jwsTransaction: jws,
            );
            if (p.pendingCompletePurchase) await _iap.completePurchase(p);
          }
          if (!_purchaseCompleterIsDone) _purchaseCompleter?.complete(p);
          _trackPayment('success', stage: 'server_verified');

          if (mounted) {
            final isUrgent =
                p.productID == _kIosUrgent1 || _pendingPassType == 'urgent';
            final bought = isUrgent
                ? 'urgent'
                : p.productID == _kIosInstant7
                ? 'instant_7d'
                : 'instant';
            await _refreshPassCount();
            if (widget.fromPostJob) {
              await Future.delayed(const Duration(milliseconds: 600));
              if (mounted) Navigator.pop(context, {'success': true, 'passType': bought});
            } else {
              await _showBought(bought);
            }
          }
        } catch (e) {
          _trackPayment(
            'failed',
            reason: 'server_verification_failed',
            stage: 'fulfillment',
          );
          _handledPurchaseIds.remove(purchaseKey);
          // 영구 실패만 거래를 끝낸다. 네트워크·서버 오류는 끝내지 않아야
          // StoreKit 이 다음에 다시 전달해 이용권을 받을 수 있다.
          if (e is _StoreVerifyFailure &&
              e.permanent &&
              Platform.isIOS &&
              p.pendingCompletePurchase) {
            try {
              await _iap.completePurchase(p);
            } catch (_) {}
          }
          if (!_purchaseCompleterIsDone) _purchaseCompleter?.completeError(e);
          if (mounted) _showErrorDialog('서버 검증 실패: $e');
        }
        continue;
      }

      if (p.status == PurchaseStatus.error ||
          p.status == PurchaseStatus.canceled) {
        _trackPayment(
          p.status == PurchaseStatus.canceled ? 'cancel' : 'failed',
          reason: p.status == PurchaseStatus.error ? 'store_error' : null,
          stage: 'store_checkout',
        );
        if (!_purchaseCompleterIsDone) _purchaseCompleter?.completeError('취소됨');
        if (mounted) setState(() => _isPurchasing = false);
      }
    }
  }

  // ─── Android 결제 검증 ────────────────────────────────
  Future<void> _purchaseWithPortOne({
    required int count,
    required int amount,
    required String passType,
    String? productName,
  }) async {
    if (!mounted || _isPurchasing) return;
    setState(() => _isPurchasing = true);
    _beginPayment(passType);
    try {
      _trackPayment('start', stage: 'portone_checkout');
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => PortonePaymentScreen(
                count: count,
                companyName: companyName,
                companyPhone: companyPhone,
                amount: amount,
                productName: productName,
              ),
        ),
      );
      if (!mounted) return;
      if (result is Map &&
          result['success'] == true &&
          result['imp_uid'] != null) {
        await _verifyAndroidOnServer(
          impUid: result['imp_uid'].toString(),
          count: count,
          passType: passType,
        );
      } else {
        _trackPayment('cancel', stage: 'portone_checkout');
      }
    } catch (_) {
      _trackPayment(
        'failed',
        reason: 'checkout_error',
        stage: 'portone_checkout',
      );
      if (mounted) _showErrorDialog('결제 화면을 불러오지 못했습니다. 잠시 후 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _isPurchasing = false);
    }
  }

  Future<void> _verifyAndroidOnServer({
    required String impUid,
    required int count,
    required String passType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId') ?? 0;
    try {
      final res = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/pass/verify'),
        body: {
          'impUid': impUid,
          'clientId': clientId,
          'platform': 'android',
          'count': count,
          'passType': passType,
        },
      );
      Map<String, dynamic> data = {};
      try {
        data = jsonDecode(res.body);
      } catch (_) {}

      if (res.statusCode == 200 && data['ok'] == true) {
        _trackPayment('success', stage: 'server_verified');
        if (!mounted) return;
        await _refreshPassCount();
        if (widget.fromPostJob) {
          await Future.delayed(const Duration(milliseconds: 600));
          if (mounted) Navigator.pop(context, {'success': true, 'passType': passType});
        } else {
          await _showBought(passType);
        }
      } else {
        _trackPayment(
          'failed',
          reason: 'server_verification_failed',
          stage: 'fulfillment',
        );
        final message = data['message'] ?? '이용권 지급에 실패했습니다.';
        if (mounted) {
          _showErrorDialog('결제는 완료됐으나 지급 오류입니다.\n고객센터에 문의해주세요.\n\n($message)');
        }
      }
    } catch (_) {
      _trackPayment('failed', reason: 'network_error', stage: 'fulfillment');
      if (mounted) _showErrorDialog('네트워크 오류입니다. 잠시 후 다시 시도해주세요.');
    }
  }

  // ─── 긴급 결제 후 구독 넛지 ──────────────────────────
  // 결제 뒤: 스낵바 한 줄(즉시 게시) / 주황 아이콘 상자·'지급 완료!'·파란 구독 상자 시트(긴급)
  // → 공용 완료 화면 하나. 다음 할 일은 공고 올리기 (긴급 직후 구독을 권하던 것은 뺐다)
  Future<void> _showBought(String passType) async {
    if (!mounted) return;
    final urgent = passType == 'urgent';
    final sevenDay = passType == 'instant_7d';
    final r = await showAppSuccess(
      context,
      title:
          urgent
              ? '긴급 호출 이용권을 받았어요'
              : sevenDay
              ? '즉시 게시 7일권을 받았어요'
              : '즉시 게시 이용권을 받았어요',
      message:
          urgent ? '공고를 올린 뒤 근처 알바생에게 바로 연락할 수 있어요' : '공고를 올릴 때 바로 공개할 수 있어요',
      facts: [
        (
          urgent
              ? '보유 긴급 호출'
              : sevenDay
              ? '보유 7일권'
              : '보유 즉시 게시',
          _countLabel(urgent
              ? remainingUrgent
              : sevenDay
              ? remainingInstant7
              : remainingInstant),
        ),
      ],
      primaryLabel: '공고 올리기',
      secondaryLabel: '닫기',
    );
    if (r == 'primary' && mounted) Navigator.pushNamed(context, '/post_job');
  }

  // ─── 즉시 게시 구매 확인 시트 ────────────────────────
  // 고르고 '구매하기' → 확인 시트 → '결제하기'로 같은 결정을 두 번 받던 것을 한 번으로 (2026-10).
  // 금액은 하단 버튼 글자('8,900원 결제하기')가 말한다. 스토어·PortOne 결제창이 마지막 확인이다.
  Future<void> _payInstant(Map<String, dynamic> option) async {
    if (_isPurchasing) return;
    final count = option['count'] as int;
    final price = option['price'] as int;
    final passType = option['passType'] as String;
    if (Platform.isIOS) {
      final productId =
          passType == 'instant_7d' ? _kIosInstant7 : _kIosInstant[count];
      if (productId != null) await _buyWithIAP(productId, passType);
    } else {
      await _purchaseWithPortOne(
        count: count,
        amount: price,
        passType: passType,
        productName:
            passType == 'instant_7d'
                ? '알바일주 즉시게시 7일 이용권'
                : option['days'] == 3
                ? '알바일주 즉시게시 3일 이용권 $count회'
                : null,
      );
    }
  }

  Future<void> _payUrgent() async {
    if (_isPurchasing) return;
    if (Platform.isIOS) {
      await _buyWithIAP(_kIosUrgent1, 'urgent');
    } else {
      await _purchaseWithPortOne(
        count: 1,
        amount: 13900,
        passType: 'urgent',
        productName: '알바일주 긴급 호출 이용권',
      );
    }
  }

  // ─── Build ────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: Text(widget.fromPostJob ? '바로 올리기' : '이용권 구매'),
        bottom: TabBar(
          controller: _tabCtrl,
          // 고른 탭 = 검정 글자 + 파란 밑줄 (토스형 #719)
          labelColor: AppColors.textPrimary,
          unselectedLabelColor: AppColors.textTertiary,
          indicatorColor: AppColors.primary,
          indicatorWeight: 2,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppFontSize.button,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: AppFontSize.button,
          ),
          tabs: const [Tab(text: '즉시 게시'), Tab(text: '긴급 호출')],
        ),
      ),
      body: Column(
        children: [
          // ── TabBarView ──
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                if (!_catalogReady)
                  Center(
                    child: TextButton(
                      onPressed: _loadCatalog,
                      child: const Text('상품 정보를 불러오지 못했어요 · 다시 시도'),
                    ),
                  )
                else
                  PurchaseInstantTab(
                    remainingCount: remainingInstant,
                    remainingSevenDay: remainingInstant7,
                    options: _instantOptions,
                    isPurchasing: _isPurchasing,
                    onSelect: _payInstant,
                    formatPrice: formatPrice,
                    fromPostJob: widget.fromPostJob,
                  ),
                _UrgentTab(
                  remainingCount: remainingUrgent,
                  price: formatPrice(_urgentPrice),
                  isPurchasing: _isPurchasing,
                  onBuy: _payUrgent,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════
// 즉시 게시 탭
// ════════════════════════════════════════════════════════
// 토스형 (#719, 대표 12-02 시안): '가지고 있는 이용권' 흰 카드(3일권·7일권 색 아이콘 줄 + 'N개') →
// 상품 줄(라디오·회색 설명 줄 없이 연한 뱃지, 고른 줄만 연파랑 + 파란 테두리) → 아래 금액이 말하는 결제 버튼.
// 처음부터 1회가 골라져 있다 — 공고 올리기에서 '결제하고 바로 올리기'로 넘어온 사장님이 대부분이다.
// 결제는 [onSelect]로 고른 상품을 넘길 뿐 — 결제·검증·지급은 화면 State가 한다.
class PurchaseInstantTab extends StatefulWidget {
  final int remainingCount;
  final int remainingSevenDay;
  final List<Map<String, dynamic>> options;
  final bool isPurchasing;
  final void Function(Map<String, dynamic> option) onSelect;
  final String Function(int) formatPrice;
  final bool fromPostJob;
  const PurchaseInstantTab({
    super.key,
    this.fromPostJob = false,
    required this.remainingCount,
    required this.remainingSevenDay,
    required this.options,
    required this.isPurchasing,
    required this.onSelect,
    required this.formatPrice,
  });
  @override
  State<PurchaseInstantTab> createState() => _InstantTabState();
}

class _InstantTabState extends State<PurchaseInstantTab> {
  late String _selectedId = widget.options.first['id'] as String;
  // 공고 올리다 넘어온 사장님 10명 중 3명만 상품을 눌렀다(11-23, 30일) — '몇 개 살까요?' 묶음 목록에서 멈췄다.
  // 이 공고 하나를 올리러 온 것이니 1회권만 먼저 보이고 묶음은 접는다.
  late bool _showBundles = !widget.fromPostJob;

  @override
  Widget build(BuildContext context) {
    final opt = widget.options.firstWhere(
      (o) => o['id'] == _selectedId,
      orElse: () => widget.options.first,
    );
    final price = opt['price'] as int;
    final durationPolicy = widget.options.any(
      (o) => o['passType'] == 'instant_7d',
    );
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
            children: [
              TossCard(
                title: '가지고 있는 이용권',
                action: const TossHeaderLink('만료 없음'),
                children: [
                  if (durationPolicy) ...[
                    TossRow(icon: AppColorIcon.instant, label: '즉시 게시 3일권', trailing: tossValue(_countLabel(widget.remainingCount))),
                    TossRow(icon: AppColorIcon.instant7, label: '즉시 게시 7일권', trailing: tossValue(_countLabel(widget.remainingSevenDay))),
                  ] else
                    TossRow(icon: AppColorIcon.instant, label: '즉시 게시 이용권', trailing: tossValue(_countLabel(widget.remainingCount))),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
                child: widget.fromPostJob
                    ? const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('결제하면 이 공고가 바로 공개돼요', style: AppTextStyles.h3),
                        SizedBox(height: 4),
                        Text('무료로 올리면 12시간 뒤에 공개돼요',
                            style: TextStyle(fontSize: 15, color: AppColors.textBody, height: 1.4)),
                      ])
                    : Text(durationPolicy ? '기간과 횟수를 고르세요' : '몇 개 살까요?', style: AppTextStyles.h3),
              ),
              for (final o in widget.options.where((o) => _showBundles || o['count'] == 1))
                _OptionRow(
                  title: '${o['days']}일 · ${o['count']}회',
                  note: _note(o),
                  price: widget.formatPrice(o['price'] as int),
                  selected: _selectedId == o['id'],
                  onTap: () => setState(() => _selectedId = o['id'] as String),
                ),
              if (!_showBundles)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _showBundles = true),
                    child: const Text('여러 개 사면 회당 더 싸요 · 묶음 보기'),
                  ),
                ),
            ],
          ),
        ),
        AppBottomBar(
          child: AppPrimaryButton(
            label: widget.fromPostJob
                ? '${widget.formatPrice(price)} 결제하고 바로 올리기'
                : '${widget.formatPrice(price)} 결제하기',
            loading: widget.isPurchasing,
            onPressed: () => widget.onSelect(opt),
          ),
        ),
      ],
    );
  }

  /// 상품 줄 아래 한 줄 — '인기 · 회당 7,380원 · 17% 할인'. 뱃지 막대가 줄마다 쌓이고 회당가가 일부에만 있었다(12-05 디자인 점수)
  String? _note(Map<String, dynamic> o) {
    final count = o['count'] as int;
    final tag = o['tag'] as String?;
    final d = _discount(o);
    final parts = [
      if (tag != null) tag,
      if (count > 1) '회당 ${widget.formatPrice(((o['price'] as int) / count).floor())}',
      if (count > 1 && d >= 10) '$d% 할인',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  // 1회권(3일) 값 기준 — iOS는 _applyStorePrices가 바꾼 스토어 가격이 options에 들어 있다
  int _discount(Map<String, dynamic> o) {
    final c = o['count'] as int;
    if (c == 1 || o['passType'] == 'instant_7d') return 0;
    final single = widget.options.firstWhere(
      (x) => x['count'] == 1 && x['passType'] != 'instant_7d',
      orElse: () => const {'price': 8900},
    )['price'] as int;
    final full = single * c;
    return full <= 0 ? 0 : (((full - (o['price'] as int)) / full) * 100).round();
  }
}

// ════════════════════════════════════════════════════════
// 긴급 호출 탭
// ════════════════════════════════════════════════════════
// 즉시 게시 탭과 같은 뼈대: 보유 카드 → 상품 줄 하나(이미 골라짐) → 하는 일 세 줄 → 구독 줄.
class _UrgentTab extends StatelessWidget {
  final int remainingCount;
  final bool isPurchasing;
  final VoidCallback onBuy;
  final String price;
  const _UrgentTab({
    required this.remainingCount,
    required this.price,
    required this.isPurchasing,
    required this.onBuy,
  });

  @override
  Widget build(BuildContext context) {
    Widget line(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 3),
            child: Icon(Icons.check_rounded, size: 18, color: AppColors.textPrimary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(t, style: const TextStyle(fontSize: 15, color: AppColors.textPrimary, height: 1.45)),
          ),
        ],
      ),
    );
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
            children: [
              TossCard(
                title: '가지고 있는 이용권',
                action: const TossHeaderLink('만료 없음'),
                children: [
                  TossRow(icon: AppColorIcon.urgent, label: '긴급 호출', trailing: tossValue(_countLabel(remainingCount))),
                ],
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 10, 24, 12),
                child: Text('갑자기 사람이 빌 때', style: AppTextStyles.h3),
              ),
              _OptionRow(title: '1회', price: price, selected: true, onTap: () {}),
              const SizedBox(height: 4),
              TossCard(
                title: '하는 일',
                children: [
                  line('바로 공개되고 24시간 맨 위에 고정돼요'),
                  line('근무지 5km 안에서 활동 많은 알바생 최대 10명에게 메시지를 보내요 · 번호는 공개되지 않아요'),
                  line('아무도 답하지 않으면 이용권을 돌려드려요'),
                  const SizedBox(height: 10),
                ],
              ),
              // V3 구독엔 긴급 호출 이용권이 없다 — '더 저렴'은 비교 대상이 틀린 말이었다. 비슷한 건 직접 연락(월 10·50명)
              TossCard(children: [
                TossRow(
                  icon: AppColorIcon.subscribe,
                  label: '직접 연락이 많다면 구독',
                  trailing: const TossBlueChip('구독 보기'),
                  onTap: () => Navigator.pushNamed(context, '/subscribe', arguments: 'purchase'),
                ),
              ]),
            ],
          ),
        ),
        AppBottomBar(
          child: AppPrimaryButton(
            label: '$price 결제하기',
            loading: isPurchasing,
            onPressed: onBuy,
          ),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════
// 공용 위젯
// ════════════════════════════════════════════════════════
/// 상품 줄 (높이 60) — 고른 줄만 연파랑 바탕 + 파란 테두리. 좁은 폰에선 뱃지가 아래 줄로 내려간다
class _OptionRow extends StatelessWidget {
  final String title;
  final String? note;
  final String price;
  final bool selected;
  final VoidCallback onTap;
  const _OptionRow({
    required this.title,
    this.note,
    required this.price,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.md);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: AppPressScale(
        scale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minHeight: 60),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryLight : AppColors.bgCard,
            borderRadius: radius,
            // 안 고른 줄도 같은 굵기의 투명 테두리 — 고를 때 내용이 밀리지 않게
            border: Border.all(color: selected ? AppColors.primary : Colors.transparent, width: 1.5),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                          if (note != null) ...[
                            const SizedBox(height: 2),
                            Text(note!, style: AppTextStyles.body2),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(price, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()])),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
