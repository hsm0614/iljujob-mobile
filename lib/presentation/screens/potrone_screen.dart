import 'package:flutter/material.dart';
import 'package:portone_flutter/iamport_payment.dart';
import 'package:portone_flutter/model/payment_data.dart';
import 'package:flutter/services.dart';
import '../../data/models/pass_product_config.dart';

class PortonePaymentScreen extends StatefulWidget {
  final int count;
  final String companyName;
  final String companyPhone;

  final int? amount;
  final String? couponCode;
  final String? productName; // 상품명 오버라이드
  final String? merchantUid; // 서버가 만든 주문번호(광고). 없으면 여기서 만든다
  final String? userCode;

  const PortonePaymentScreen({
    super.key,
    required this.count,
    required this.companyName,
    required this.companyPhone,
    this.amount,
    this.couponCode,
    this.productName,
    this.merchantUid,
    this.userCode,
  });

  @override
  State<PortonePaymentScreen> createState() => _PortonePaymentScreenState();
}

class _PortonePaymentScreenState extends State<PortonePaymentScreen> {
  static const platform = MethodChannel('deeplink/albailju');

  late final String merchantUid;
  late final int price;

  bool _hasHandled = false;

  @override
  void initState() {
    super.initState();

    merchantUid =
        widget.merchantUid ?? 'order_${DateTime.now().millisecondsSinceEpoch}';

    // ✅ 핵심: amount가 있으면 그걸로 결제 (쿠폰 할인 반영)
    price = widget.amount ?? getPriceForCount(widget.count);

    platform.setMethodCallHandler((call) async {
      if (call.method != 'onDeepLink' || call.arguments is! String) return;
      final uri = Uri.tryParse(call.arguments as String);
      if (uri?.scheme != 'albailju') return;
      _complete(uri!.queryParameters, fromLink: true);
    });
  }

  void _complete(Map<String, String> data, {bool fromLink = false}) {
    if (!mounted || _hasHandled || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final result = paymentReturn(data, merchantUid, fromLink: fromLink);
    if (result == null) return;
    _hasHandled = true;
    Navigator.pop(context, {
      ...result,
      'amount': price,
      'couponCode': widget.couponCode,
    });
  }

  @override
  void dispose() {
    platform.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IamportPayment(
          userCode: widget.userCode ?? 'imp35203770',
          data: PaymentData(
            pg: 'nice',
            payMethod: 'card',
            name: widget.productName ?? '알바일주 이용권 ${widget.count}회',
            merchantUid: merchantUid,

            // ✅ 핵심: 결제 금액(할인 적용 가능)
            amount: price,

            buyerName: widget.companyName,
            buyerTel: widget.companyPhone,
            appScheme: 'albailju',
          ),
          callback: (data) => _complete(data),
        ),
      ),
    );
  }

  int getPriceForCount(int count) {
    for (final product in instantPassOptions) {
      if (product['count'] == count) return product['price'] as int;
    }
    return 0;
  }
}

/// null은 결제창을 유지한다. success는 검증 요청 가능 여부이며 지급은 서버가 결정한다.
Map<String, dynamic>? paymentReturn(
  Map<String, String> data,
  String order, {
  bool fromLink = false,
}) {
  final merchant = data['merchant_uid']?.trim();
  if (fromLink && merchant != order) return null;
  if (merchant != null && merchant.isNotEmpty && merchant != order) return null;
  final uid = data['imp_uid']?.trim();
  final error = data['error_msg']?.trim() ?? '';
  final flags = [
    data['imp_success'],
    data['success'],
  ].whereType<String>().map((v) => v.toLowerCase());
  if (flags.contains('false') ||
      error.isNotEmpty ||
      (data['error_code'] ?? '').isNotEmpty) {
    final cancelled = RegExp(
      r'사용자.{0,12}취소|고객.{0,12}취소|user.{0,12}cancel|cancelled by user',
      caseSensitive: false,
    ).hasMatch(error);
    return {
      'success': false,
      'reason': cancelled ? 'user_cancel' : 'gateway_failure',
      'error_msg':
          cancelled ? '결제를 취소했어요.' : '결제를 마치지 못했어요. 카드사 승인 내역을 확인해 주세요.',
    };
  }
  if (merchant != order ||
      uid == null ||
      !uid.startsWith('imp_') ||
      uid.length <= 4) {
    if (fromLink) return null;
    return {
      'success': false,
      'reason': 'missing_receipt',
      'error_msg': '결제 결과를 받지 못했어요. 다시 결제하기 전에 카드 승인 내역을 확인해 주세요.',
    };
  }
  return {'success': true, 'imp_uid': uid, 'merchant_uid': order};
}
