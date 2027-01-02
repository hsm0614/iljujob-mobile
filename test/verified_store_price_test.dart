import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/billing_service.dart';
import 'package:iljujob/data/services/iap_platform.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';

const _discountId = 'com.iljujob.pass1_barogo50';
const _regularId = 'com.iljujob.pass1';

PlanProduct _pass({String? id = _discountId, int amount = 4400}) => PlanProduct(
  id: 'instant_1',
  kind: 'pass',
  name: '바로 공개',
  amount: amount,
  iosProductId: id,
);

ProductDetails _item({
  String id = _discountId,
  double amount = 4400,
  String currency = 'KRW',
  String label = '₩4,400',
}) => ProductDetails(
  id: id,
  title: '바로 공개',
  description: '',
  price: label,
  rawPrice: amount,
  currencyCode: currency,
);

ProductDetailsResponse _result(
  List<ProductDetails> items, {
  List<String> missing = const [],
}) => ProductDetailsResponse(productDetails: items, notFoundIDs: missing);

void main() {
  test('서버 미확정, 잘못된 금액, 다른 이용권과 중복 단건은 결제 대상에서 제외한다', () {
    const pass = {'id': 'instant_1', 'amount': 4400};
    for (final invalid in [
      null,
      '4400',
      0,
      -1,
      4400.5,
      double.nan,
      double.infinity,
    ]) {
      expect(
        PlanProduct.fromJson({...pass, 'amount': invalid}, 'pass'),
        isNull,
      );
    }
    for (final sale in [
      {
        'ok': false,
        'forSale': {
          'passes': [pass],
        },
      },
      {
        'forSale': {
          'passes': [pass, pass],
        },
      },
      {
        'forSale': {
          'passes': [
            {'id': 'instant_10', 'amount': 36900},
          ],
        },
      },
    ]) {
      expect(BillingSummary.fromJson(sale).pass, isNull);
    }
  });

  test('스토어 금액을 받기 전에는 가격을 숨기고, 재조회 실패 시 과거 할인 금액을 버린다', () async {
    final pass = _pass();
    final reply = Completer<ProductDetailsResponse>();
    var attempts = 0;
    final checkout = PlanCheckout(
      source: 'test',
      storeQuery: (ids) async {
        if (++attempts > 1) throw TimeoutException('응답 없음');
        return reply.future;
      },
    );
    expect(checkout.confirmedPrice(pass), isNull);
    final loading = checkout.loadStorePrices([pass]);
    expect(checkout.checkingPrices, isTrue);
    expect(checkout.priceLabel(pass), '확인 중');
    reply.complete(_result([_item()]));
    await loading;
    expect(checkout.confirmedPrice(pass), '4,400원');
    final failed = checkout.loadStorePrices([pass]);
    expect(checkout.confirmedPrice(pass), isNull);
    await failed;
    expect(checkout.priceLabel(pass), '확인 실패');
    expect(checkout.confirmedPrice(pass), isNull);
    expect(checkout.instantExtra(pass), isNot(contains('4,400')));
  });

  test('이전 요청이 늦게 도착해도 최근에 확인한 정가를 바꾸지 않는다', () async {
    final first = Completer<ProductDetailsResponse>();
    final pass = _pass();
    final regular = _pass(id: _regularId, amount: 8900);
    final checkout = PlanCheckout(
      source: 'test',
      storeQuery:
          (ids) async =>
              ids.contains(_discountId)
                  ? first.future
                  : _result([
                    _item(id: _regularId, amount: 8900, label: '₩8,900'),
                  ]),
    );
    final pending = checkout.loadStorePrices([pass]);
    await checkout.loadStorePrices([regular]);
    first.complete(_result([_item()]));
    await pending;
    expect(checkout.confirmedPrice(pass), isNull);
    expect(checkout.confirmedPrice(regular), '8,900원');
  });

  test('스토어의 상품 번호·원화 금액 불일치와 중복 응답을 막는다', () async {
    final pass = _pass();
    for (final response in [
      _result([]),
      _result([_item(id: _regularId)]),
      _result([_item(amount: 8900)]),
      _result([_item(amount: double.nan)]),
      _result([_item(), _item()]),
      _result([_item()], missing: [_discountId]),
      _result([_item(currency: '')]),
    ]) {
      final checkout = PlanCheckout(
        source: 'test',
        storeQuery: (_) async => response,
      );
      await checkout.loadStorePrices([pass]);
      expect(checkout.confirmedPrice(pass), isNull);
    }
    for (final id in [null, '', 'com.iljujob.pass10']) {
      final item = _pass(id: id);
      final checkout = PlanCheckout(
        source: 'test',
        storeQuery: (_) async => _result([_item(id: id ?? _regularId)]),
      );
      await checkout.loadStorePrices([item]);
      expect(checkout.confirmedPrice(item), isNull);
    }
  });

  test('원화가 아닌 경우 해당 스토어에서 확인한 현지 가격만 표시한다', () async {
    final pass = _pass();
    const price = r'$2.99';
    final checkout = PlanCheckout(
      source: 'test',
      storeQuery:
          (_) async =>
              _result([_item(currency: 'USD', amount: 2.99, label: price)]),
    );
    await checkout.loadStorePrices([pass]);
    expect(checkout.confirmedPrice(pass), price);
  });
}
