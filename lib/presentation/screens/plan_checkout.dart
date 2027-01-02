// 바로 공개 이용권·구독 결제 한 곳 (가격 V4, 12-05). 게시 시트와 '내 이용권·구독' 화면이 같이 쓴다.
// 예전 이용권 구매·구독 플랜 화면에 있던 결제·검증 코드를 그대로 옮겼다 — 상품 ID만 바뀌었다.
//  - iOS: App Store 결제 → 서버 검증(이용권 /api/pass/verify-ios, 구독 /api/iap/verify) → 검증 뒤에만 거래 완료
//  - Android: PortOne 결제창 → 서버 검증(이용권 /api/pass/verify, 구독 /api/subscription/activate, 30일·자동 갱신 없음)
// iOS 거래 수신은 앱에 하나만 둔다(ensureListening — 사장님 메인 화면이 켠다). 끝나지 않은 거래는 어느 화면에 있든
// 다음 실행 때 검증·완료된다. 시트·화면은 start()로 '결과 받을 곳'만 등록한다(같은 거래를 두 번 검증하지 않게).
// 성공은 서버가 분명히 성공이라고 할 때만(ok:true 등). 안드로이드 PortOne이 아직 '결제 전'이면 imp_uid를 기기에
// 남겨 두고 시트·화면을 열 때 다시 확인한다 — 그동안 공고를 유료로 올리지 않는다.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../config/constants.dart';
import '../../data/models/subscription_product_config.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/billing_service.dart';
import '../../data/services/client_tracking_service.dart';
import '../../data/services/iap_platform.dart';
import '../../widget/app_ui.dart';
import 'potrone_screen.dart';

enum CheckoutResult { success, cancel, fail, pending }

/// 애플 3.1.2(c): 자동 갱신 구독 결제 버튼 근처에 이용약관(EULA)·개인정보처리방침 링크(12-16 반려).
/// '내 이용권·구독' 화면과 공고 게시 시트가 같이 쓴다
class SubscriptionLegalLinks extends StatelessWidget {
  const SubscriptionLegalLinks({super.key});

  static const eulaUrl = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';
  static const privacyUrl = 'https://albailju.co.kr/privacy';
  static Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.center, children: [
        TextButton(onPressed: () => _open(eulaUrl), child: const Text('이용약관(EULA)')),
        TextButton(onPressed: () => _open(privacyUrl), child: const Text('개인정보처리방침')),
      ]);
}

const _pendingKey = 'pending_portone_payments';
const _pendingProductKey = 'pending_purchase_products'; // {상품 id: 시각} — 결제 확인 중인 상품들. 화면을 닫아도 남는다
const pendingPurchaseTtl = Duration(hours: 24); // 안전 만료(서버 확인이 끝나면 그 전에 풀린다)
const pendingPurchaseLabel = '결제 확인 중이에요';

/// 결제는 됐는데 서버 확인이 늦어지는 상품. 같은 상품은 확정될 때까지 다시 사지 못한다.
bool isPendingPurchaseLive(DateTime? at, DateTime now) => at != null && now.difference(at) < pendingPurchaseTtl;
const notPaidYetMessage = "결제 확인이 늦어지고 있어요. 잠시 뒤 '내 이용권·구독'에서 다시 확인해 주세요";

/// 이용권(소모성) 상품 — 옛 앱에서 산 묶음·7일권·긴급도 거래가 남아 있으면 검증·지급한다
const passProductIds = {
  'com.iljujob.pass1',
  'com.iljujob.pass1_barogo50', // 추천인 첫 결제 반값 — 서버가 이 버전(iOS 3.0.49)부터만 보여 준다
  'com.iljujob.pass10',
  'com.iljujob.pass20',
  'com.iljujob.pass30',
  'com.iljujob.pass7d1',
  'com.iljujob.urgent1',
};

class _VerifyFailure implements Exception {
  const _VerifyFailure(this.message, {required this.permanent, this.notPaidYet = false, this.conflict = false});
  final String message;

  /// PortOne이 아직 paid가 아니다(서버 200 {status} 또는 구독 402) — 나중에 다시 확인
  final bool notPaidYet;

  /// 구독 활성화 200 {conflict:'different_plan_active'} — 서버가 지금 구독을 늘려 줬다. 끝난 결과(다시 확인 안 함)
  final bool conflict;

  /// 400: 다시 보내도 안 되는 거래. 그 외는 StoreKit이 다시 전달하도록 거래를 끝내지 않는다
  final bool permanent;
  @override
  String toString() => message;
}

class PlanCheckout {
  PlanCheckout({required this.source, this.onRecovered, this.onPassRecovered, this.storeQuery});

  /// 실제 구매 없이 스토어 조회 실패와 재시도를 검증할 수 있다.
  final Future<ProductDetailsResponse> Function(Set<String>)? storeQuery;

  /// 어디서 결제했나 — payment_attempt_* 의 source
  final String source;

  /// 이번에 시작하지 않은 거래(지난번 검증 실패·복원)를 지급했을 때
  final VoidCallback? onRecovered;

  /// 위와 같은데 되살린 것이 바로 공개 이용권(단건)일 때만 한 번 더 부른다
  final VoidCallback? onPassRecovered;

  // 앱에 하나뿐인 iOS 거래 수신기와 그 상태
  static StreamSubscription<List<PurchaseDetails>>? _globalSub;
  static final Set<String> _handled = {};
  static final List<PlanCheckout> _observers = [];

  /// 지금 결제창을 띄워 결과를 기다리는 쪽
  static PlanCheckout? _active;

  /// 결제 확인 중인 상품별 시각(앱 전체 공유). 화면이 바뀌어도 유지되고 SharedPreferences에도 남는다.
  /// 상품마다 따로라 한 상품의 대기가 다른 상품의 것을 덮거나 지우지 않는다.
  static final ValueNotifier<Map<String, DateTime>> pending = ValueNotifier(const {});

  /// 이 상품이 지금 결제 확인 중인가(24시간 지나면 풀린다)
  static bool isPending(String productId) => isPendingPurchaseLive(pending.value[productId], DateTime.now().toUtc());

  static Future<void> loadPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingProductKey);
      if (raw == null) return;
      final now = DateTime.now().toUtc();
      final m = <String, DateTime>{};
      (jsonDecode(raw) as Map).forEach((k, v) {
        final at = DateTime.tryParse('$v')?.toUtc();
        if (at != null && isPendingPurchaseLive(at, now)) m['$k'] = at;
      });
      pending.value = m;
    } catch (_) {}
  }

  static Future<void> _savePendingMap(Map<String, DateTime> m) async {
    pending.value = m;
    final prefs = await SharedPreferences.getInstance();
    if (m.isEmpty) {
      await prefs.remove(_pendingProductKey);
    } else {
      await prefs.setString(_pendingProductKey, jsonEncode({for (final e in m.entries) e.key: e.value.toIso8601String()}));
    }
  }

  static Future<void> _setPending(String productId) =>
      _savePendingMap({...pending.value, productId: DateTime.now().toUtc()});

  /// 이 상품의 대기만 푼다
  static Future<void> clearPending(String productId) {
    if (!pending.value.containsKey(productId)) return Future.value();
    return _savePendingMap({...pending.value}..remove(productId));
  }

  Completer<CheckoutResult>? _waiting;
  String? _waitingStoreId;
  String? _failMessage;
  String? _failTitle;
  String? _outcome;
  String? _attemptId;
  PlanProduct? _product;

  /// iOS 스토어 가격('8,900원'). 화면 금액과 결제창 금액이 어긋나지 않게(2026-11-20 5장 36,900원 · 애플 22,000원)
  final Map<String, ProductDetails> _storePrices = {};
  int _priceRequest = 0;
  bool _checkingPrices = false;
  bool get checkingPrices => _checkingPrices;

  bool get busy => _attemptId != null;

  /// 로그인한 사장님 앱이 켜질 때 한 번. 여러 번 불러도 수신기는 하나다.
  static void ensureListening() {
    if (_globalSub == null && Platform.isIOS) {
      _globalSub = iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    }
    loadPending().then((_) => retryPendingPortOne());
  }

  /// 시트·화면이 열릴 때 — 결과 받을 곳 등록 + 늦은 PortOne 결제 다시 확인
  void start() {
    _observers.add(this);
    ensureListening();
  }

  void dispose() {
    _observers.remove(this);
    if (identical(_active, this)) _active = null;
    final w = _waiting;
    if (w != null && !w.isCompleted) w.complete(CheckoutResult.cancel);
  }

  static void _notifyRecovered({bool pass = false}) {
    for (final o in List.of(_observers)) {
      o.onRecovered?.call();
      if (pass) o.onPassRecovered?.call();
    }
  }

  // ─── 늦은 PortOne 결제(아직 paid 아님) — 기기에 남겨 두고 다시 확인 ───
  static Future<void> _savePending(Map<String, dynamic> body, String path, String productId) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingKey) ?? [];
    list.add(jsonEncode({'path': path, 'body': body, 'pid': productId, 'at': DateTime.now().toUtc().toIso8601String()}));
    await prefs.setStringList(_pendingKey, list);
  }

  static bool _retrying = false;

  /// 남은 늦은 결제를 다시 확인한다. 지급되면 지우고 열린 화면에 알린다. 3일 지나거나 서버가 거절(400·409)하면 지운다.
  static Future<void> retryPendingPortOne() async {
    if (_retrying) return;
    _retrying = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_pendingKey) ?? const [];
      if (list.isEmpty) return;
      final keep = <String>[];
      var recovered = false;
      var passRecovered = false;
      final settled = <String>{}; // 지급됐거나 서버가 거절했거나 3일이 지나 끝난 상품
      final stillWaiting = <String>{};
      for (final raw in list) {
        String? pid;
        try {
          final e = jsonDecode(raw) as Map<String, dynamic>;
          pid = e['pid'] as String?;
          final at = DateTime.tryParse('${e['at']}');
          if (at == null || DateTime.now().toUtc().difference(at) > const Duration(days: 3)) {
            if (pid != null) settled.add(pid);
            continue;
          }
          await _verify(e['path'] as String, Map<String, dynamic>.from(e['body'] as Map));
          recovered = true;
          if (pid != null) settled.add(pid);
          if (e['path'] == '/api/pass/verify') passRecovered = true;
        } on _VerifyFailure catch (f) {
          if (!f.permanent) {
            keep.add(raw);
            if (pid != null) stillWaiting.add(pid);
          } else if (pid != null) {
            settled.add(pid);
          }
        } catch (_) {
          keep.add(raw);
          if (pid != null) stillWaiting.add(pid);
        }
      }
      await prefs.setStringList(_pendingKey, keep);
      // 그 상품의 기록이 모두 끝났을 때만 그 상품의 대기를 푼다
      for (final pid in settled.difference(stillWaiting)) {
        await clearPending(pid);
      }
      if (keep.isEmpty && settled.isEmpty && list.isNotEmpty) await _savePendingMap(const {}); // 상품 표시 없는 옛 기록
      if (recovered) _notifyRecovered(pass: passRecovered);
    } finally {
      _retrying = false;
    }
  }

  Future<void> loadStorePrices(Iterable<PlanProduct> products) async {
    if (!Platform.isIOS && storeQuery == null) return;
    final request = ++_priceRequest;
    _storePrices.clear();
    _checkingPrices = true;
    try {
      final ids = products.map((p) => p.iosProductId).whereType<String>().where((id) => id.isNotEmpty).toSet();
      if (ids.isEmpty) return;
      final query = storeQuery ?? iap.queryProductDetails;
      final resp = await query(ids).timeout(const Duration(seconds: 8));
      if (request != _priceRequest || resp.error != null) return;
      for (final id in ids) {
        final product = _uniqueStoreItem(resp, id);
        if (product != null) _storePrices[id] = product;
      }
    } catch (_) {
      // 확인되지 않은 금액은 표시하거나 판매하지 않는다.
    } finally {
      if (request == _priceRequest) _checkingPrices = false;
    }
  }

  static ProductDetails? _uniqueStoreItem(ProductDetailsResponse response, String id) {
    if (response.error != null || response.notFoundIDs.contains(id)) return null;
    final items = response.productDetails.where((item) => item.id == id);
    return items.length == 1 ? items.first : null;
  }

  String get priceStatus => checkingPrices ? '확인 중' : '확인 실패';
  String priceLabel(PlanProduct? p, {String prefix = ''}) {
    final price = confirmedPrice(p);
    return price == null ? priceStatus : '$prefix$price';
  }

  String? confirmedPrice(PlanProduct? p) {
    if (p == null || p.amount <= 0 || (!p.isSubscription && p.id != 'instant_1')) return null;
    if (!Platform.isIOS && storeQuery == null) return wonLabel(p.amount);
    final item = _storePrices[p.iosProductId];
    if (item == null || checkingPrices || item.rawPrice <= 0 || !item.rawPrice.isFinite ||
        item.currencyCode.trim().isEmpty) {
      return null;
    }
    if (!p.isSubscription && !const {'com.iljujob.pass1', 'com.iljujob.pass1_barogo50'}.contains(item.id)) return null;
    if (item.currencyCode == 'KRW') return item.rawPrice == p.amount ? wonLabel(p.amount) : null;
    return item.price.trim().isEmpty ? null : item.price;
  }

  String instantExtra(PlanProduct? pass) {
    final price = confirmedPrice(pass);
    return price == null ? '바로 공개 별도' : '바로 공개 건당 $price 별도';
  }

  // ─── 계측: payment_attempt_start → payment_attempt_result(success|cancel|fail|error) ───
  void _track(String event, {String? result, String? reason}) {
    final p = _product;
    ClientTrackingService.instance.track(
      event,
      attemptId: _attemptId,
      properties: {
        'payment_attempt_id': _attemptId,
        'product': p?.id,
        if (p?.plan != null) 'plan': p!.plan,
        'provider': Platform.isIOS ? 'app_store' : 'portone',
        'source': source,
        if (result != null) 'result': result,
        if (reason != null) 'reason': reason,
      },
    );
  }

  CheckoutResult _finish(CheckoutResult r, {String? reason, bool error = false}) {
    if (_attemptId == null) return r;
    _track(
      'payment_attempt_result',
      result: error ? 'error' : _outcome == 'auth_interrupted' ? 'interrupted' : r.name,
      reason: r == CheckoutResult.pending ? 'not_paid_yet' : reason,
    );
    if (r == CheckoutResult.success && _product?.isSubscription == true) {
      // 운영 대시보드(구독 전환)가 보는 이벤트
      ClientTrackingService.instance.track(
        'subscription_success',
        properties: {'plan': _product?.plan, 'product_id': _product?.id, 'source': source},
      );
    }
    _attemptId = null;
    return r;
  }

  void _resolve(CheckoutResult r, {String? message}) {
    final w = _waiting;
    if (w == null || w.isCompleted) return;
    _failMessage = message;
    w.complete(r);
  }

  /// 결제하고 지급까지 끝나면 success. 오류는 여기서 시트로 알린다.
  Future<CheckoutResult> buy(BuildContext context, PlanProduct product) async {
    if (busy) return CheckoutResult.cancel;
    if (isPending(product.id)) return CheckoutResult.pending; // 이전 결제 확인이 끝나기 전엔 같은 상품을 다시 사지 않는다
    if (confirmedPrice(product) == null) return CheckoutResult.fail;
    _attemptId = const Uuid().v4();
    _product = product;
    _failMessage = null;
    _failTitle = null;
    _outcome = null;
    _track('payment_attempt_start');
    try {
      if (product.isSubscription) {
        final st = await _subscriptionStatus();
        final active = st?.active;
        // 안드로이드(PortOne 30일)는 같은 구독을 다시 사면 지금 끝나는 날에서 30일 늘어난다(서버). 다른 구독·iOS는 막는다
        final extend = active == true && !Platform.isIOS && st!.plan == product.plan;
        if (active != false && !extend) {
          if (context.mounted) {
            await showAppSheet(
              context,
              title: active == true ? '이미 구독 중이에요' : '구독 상태를 확인하지 못했어요',
              message:
                  active == true
                      ? '지금 구독이 끝난 뒤 바꿀 수 있어요.'
                      : '두 번 결제되지 않게 결제창을 열지 않았어요. 잠시 뒤 다시 시도해 주세요.',
            );
          }
          return _finish(
            CheckoutResult.fail,
            reason: active == true ? 'subscription_already_active' : 'status_check_failed',
          );
        }
      }
      final CheckoutResult r;
      if (Platform.isIOS) {
        r = await _buyStore(product);
      } else {
        if (!context.mounted) return _finish(CheckoutResult.cancel, reason: 'left_screen');
        r = await _buyPortOne(context, product);
      }
      if (r == CheckoutResult.pending && context.mounted) {
        await showAppSheet(context, title: '결제를 확인하고 있어요', message: notPaidYetMessage);
      }
      if (r == CheckoutResult.fail && context.mounted) {
        await showAppSheet(
          context,
          title: _failTitle ?? '진행하지 못했어요',
          message: _failMessage ?? '결제를 마치지 못했어요. 잠시 뒤 다시 시도해 주세요.',
        );
      }
      if (r == CheckoutResult.pending) {
        await _setPending(product.id);
      } else {
        await clearPending(product.id);
      }
      return _finish(r, reason: _outcome ?? (r == CheckoutResult.fail ? 'verification_failed' : null));
    } catch (e) {
      if (context.mounted) {
        await showAppSheet(context, title: '진행하지 못했어요', message: '결제를 시작하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      }
      return _finish(CheckoutResult.fail, reason: e is TimeoutException ? 'store_timeout' : 'checkout_error', error: true);
    } finally {
      _waiting = null;
      _waitingStoreId = null;
      if (identical(_active, this)) _active = null;
    }
  }

  /// 구독 상태(active·plan). null = 확인 실패
  Future<({bool active, String? plan})?> _subscriptionStatus() async {
    try {
      final r = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/subscription/status'),
      ).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final m = jsonDecode(r.body) as Map;
      return (active: m['active'] == true, plan: m['plan']?.toString().toLowerCase());
    } catch (_) {
      return null;
    }
  }

  // ─── iOS ─────────────────────────────────────────────
  Future<CheckoutResult> _buyStore(PlanProduct p) async {
    final id = p.iosProductId;
    if (id == null) throw StateError('iOS 상품 ID 없음: ${p.id}');
    final shown = _storePrices[id];
    if (!await iap.isAvailable()) throw StateError('App Store를 쓸 수 없어요');
    final resp = await iap.queryProductDetails({id}).timeout(const Duration(seconds: 8));
    final current = _uniqueStoreItem(resp, id);
    if (shown == null || current == null || !identical(_storePrices[id], shown) ||
        current.rawPrice != shown.rawPrice || current.currencyCode != shown.currencyCode) {
      if (identical(_storePrices[id], shown)) _storePrices.remove(id);
      _failMessage = '스토어 가격을 다시 확인해 주세요.';
      return CheckoutResult.fail;
    }
    ensureListening();
    _waiting = Completer<CheckoutResult>();
    _waitingStoreId = id;
    _active = this;
    final param = PurchaseParam(productDetails: current);
    // StoreKit 소모성 결제는 autoConsume이 필수다. 거래 종료는 검증 후 completePurchase로 한다.
    final opened = p.isSubscription
        ? await iap.buyNonConsumable(purchaseParam: param)
        : await iap.buyConsumable(purchaseParam: param);
    if (!opened) {
      _outcome = 'store_not_opened';
      _failMessage = 'App Store 결제창을 열지 못했어요. 스토어 로그인을 확인해 주세요.';
      return CheckoutResult.fail;
    }
    return _waiting!.future.timeout(const Duration(minutes: 5));
  }

  static Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      final isPass = passProductIds.contains(p.productID);
      final isSub = isSubscriptionProductId(p.productID);
      if (!isPass && !isSub) continue;
      final owner = _active;
      final mine = owner != null && p.productID == owner._waitingStoreId;
      if (p.status == PurchaseStatus.pending) continue;
      if (p.status == PurchaseStatus.canceled) {
        if (mine) {
          owner._outcome = 'user_cancel';
          owner._resolve(CheckoutResult.cancel);
        }
        continue;
      }
      if (p.status == PurchaseStatus.error) {
        if (mine) {
          owner._outcome = 'store_failure';
          owner._resolve(CheckoutResult.fail, message: '결제 중 오류가 났어요.');
        }
        continue;
      }
      if (p.status != PurchaseStatus.purchased && p.status != PurchaseStatus.restored) continue;
      final key = p.purchaseID ?? '${p.productID}-${p.transactionDate ?? ''}';
      // 같은 거래가 검증 중에 다시 올 수 있다 — 첫 검증이 끝나기 전에 완료하면 결제만 되고 지급이 빠진다
      if (!_handled.add(key)) continue;
      try {
        final jws = p.verificationData.serverVerificationData;
        if (jws.isEmpty) throw const _VerifyFailure('결제 확인 정보가 없어요.', permanent: false);
        if (isPass) {
          await _verify('/api/pass/verify-ios', {
            'clientId': await _clientId(),
            'productId': p.productID,
            'transactionId': p.purchaseID ?? '',
            'jwsTransaction': jws,
            if (mine) 'paymentAttemptId': owner._attemptId,
          });
        } else {
          await _verify('/api/iap/verify', {
            'platform': 'app_store',
            'productId': p.productID,
            'purchaseId': p.purchaseID,
            'token': jws,
            'isReactivation': p.status == PurchaseStatus.restored,
            if (mine) 'paymentAttemptId': owner._attemptId,
          });
        }
        if (p.pendingCompletePurchase) await iap.completePurchase(p);
        if (mine) {
          owner._resolve(CheckoutResult.success);
        } else {
          _notifyRecovered(pass: isPass);
        }
      } catch (e) {
        _handled.remove(key);
        // 이용권의 영구 실패만 거래를 끝낸다. 구독·네트워크 오류는 StoreKit이 다시 전달해 지급받게 둔다
        if (isPass && e is _VerifyFailure && e.permanent && p.pendingCompletePurchase) {
          try {
            await iap.completePurchase(p);
          } catch (_) {}
        }
        if (mine) {
          owner._resolve(
            CheckoutResult.fail,
            message: '결제는 됐는데 지급을 확인하지 못했어요. 앱을 다시 열면 다시 확인해요.\n($e)',
          );
        }
      }
    }
  }

  // ─── Android(PortOne) ────────────────────────────────
  Future<CheckoutResult> _buyPortOne(BuildContext context, PlanProduct p) async {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return CheckoutResult.cancel;
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => PortonePaymentScreen(
              count: 1,
              companyName: prefs.getString('companyName') ?? '알바일주',
              companyPhone: prefs.getString('userPhone') ?? prefs.getString('companyPhone') ?? '',
              amount: p.amount,
              productName: p.isSubscription ? '알바일주 ${p.name} 구독' : '알바일주 바로 공개 이용권',
            ),
      ),
    );
    if (result is! Map) {
      _outcome = 'auth_interrupted';
      _failTitle = '결제창이 닫혔어요';
      _failMessage = '결제 결과를 확인하지 못했어요. 다시 결제하기 전에 승인 내역을 확인해 주세요.';
      return CheckoutResult.fail;
    }
    if (result['success'] != true || result['imp_uid'] == null) {
      _outcome = result['reason'] as String? ?? 'missing_receipt';
      if (_outcome == 'user_cancel') return CheckoutResult.cancel;
      _failMessage = result['error_msg'] as String?;
      return CheckoutResult.fail;
    }
    final impUid = result['imp_uid'].toString();
    final path = p.isSubscription ? '/api/subscription/activate' : '/api/pass/verify';
    final body = <String, dynamic>{
      'impUid': impUid,
      if (result['merchant_uid'] != null) 'merchantUid': result['merchant_uid'].toString(),
      'clientId': await _clientId(),
      'productId': p.portoneProductId,
      'paymentAttemptId': _attemptId,
      if (p.isSubscription) 'plan': p.plan else ...{'platform': 'android', 'count': 1, 'passType': 'instant'},
    };
    try {
      await _verify(path, body);
      return CheckoutResult.success;
    } on _VerifyFailure catch (e) {
      if (e.conflict) {
        // 다른 구독 중이라 서버가 지금 구독을 늘려 줬다 — 다시 확인할 일 아님, 서버 말 그대로
        _failTitle = '이미 구독 중이에요';
        _failMessage = e.message;
        return CheckoutResult.fail;
      }
      if (e.notPaidYet || !e.permanent) {
        // 아직 paid가 아니다 — 기억해 두고 시트·'내 이용권·구독'을 열 때 다시 확인. 공고는 유료로 올리지 않는다
        await _savePending(body, path, p.id);
        return CheckoutResult.pending;
      }
      _failMessage = e.message;
      _outcome = 'verification_rejected';
      return CheckoutResult.fail;
    } catch (_) {
      // 결제는 끝났는데 검증 요청이 닿지 않았다(네트워크) — 같은 방법으로 나중에 다시 확인
      await _savePending(body, path, p.id);
      return CheckoutResult.pending;
    }
  }

  static Future<int> _clientId() async =>
      (await SharedPreferences.getInstance()).getInt('userId') ?? 0;

  static Future<void> _verify(String path, Map<String, dynamic> body) async {
    final res = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl$path'),
      headers: {'Accept': 'application/json'},
      body: body,
    );
    Map data = const {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map) data = d;
    } catch (_) {}
    if (res.statusCode == 200 && isExplicitVerifySuccess(path, data)) return;
    final msg = data['message']?.toString() ?? '검증 실패(${res.statusCode})';
    if (res.statusCode == 200 && data['conflict'] != null) {
      throw _VerifyFailure(msg, permanent: true, conflict: true);
    }
    if (data['status'] == 'failed' || data['status'] == 'cancelled') {
      throw _VerifyFailure('승인이 완료되지 않았어요. 카드사 승인 내역을 확인해 주세요.', permanent: true);
    }
    if ((path == '/api/pass/verify' || path == '/api/subscription/activate') &&
        (res.statusCode == 409 || (res.statusCode == 402 && data['code'] != null))) {
      throw _VerifyFailure(msg, permanent: true);
    }
    // 이용권: 200 {message, status} = PortOne 아직 paid 아님. 구독: 402 = 결제 확인 실패(늦은 결제일 수 있다)
    final notPaid =
        (path == '/api/pass/verify' && res.statusCode == 200 && data['ok'] != true) ||
        (path == '/api/subscription/activate' && res.statusCode == 402);
    throw _VerifyFailure(msg, permanent: res.statusCode == 400, notPaidYet: notPaid);
  }
}

/// 서버가 분명히 성공이라고 한 응답만 성공이다.
/// 이용권(PortOne·iOS)·iOS 구독은 {ok:true}. PortOne 구독 활성화는 ok 없이 {alreadyProcessed: bool}로 답한다.
bool isExplicitVerifySuccess(String path, Map data) {
  if (data['ok'] == true) return true;
  return path == '/api/subscription/activate' &&
      data['ok'] == null &&
      data['conflict'] == null &&
      data['alreadyProcessed'] is bool;
}

/// 목록에 만들어졌지만 스크롤 아래에 가려진 상품은 조회로 세지 않는다.
class SubscriptionExposure extends StatefulWidget {
  const SubscriptionExposure({super.key, required this.onView, required this.child});
  final VoidCallback onView;
  final Widget child;

  @override
  State<SubscriptionExposure> createState() => _SubscriptionExposureState();
}

class _SubscriptionExposureState extends State<SubscriptionExposure> {
  final _id = UniqueKey();
  bool _seen = false;

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: _id,
    onVisibilityChanged: (info) {
      if (!mounted || _seen || info.visibleFraction < 0.5 || ModalRoute.of(context)?.isCurrent != true) return;
      _seen = true;
      widget.onView();
    },
    child: widget.child,
  );
}
