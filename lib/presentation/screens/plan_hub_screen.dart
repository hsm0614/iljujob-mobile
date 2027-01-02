// 내 이용권·구독 (가격 V4 시안 3, 12-05) — 이용권 구매·구독 플랜·구독 관리 세 화면을 하나로.
// /purchase-pass · /subscribe · /subscription/manage 세 주소가 모두 여기로 온다(source 유지).
// 구독 상태·다음 결제일 → 가진 이용권(옛 긴급·7일권은 판매 종료, 쓰기만) → 상품 넷 → 기능 바로가기 → 관리.
// iOS는 앱 안 결제만 — 웹 결제 안내를 넣지 않는다.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../data/models/subscription_product_config.dart';
import '../../data/services/ai_api.dart';
import '../../data/services/billing_service.dart';
import '../../data/services/client_tracking_service.dart';
import '../../data/services/iap_platform.dart';
import '../../widget/app_color_icons.dart';
import '../../widget/app_motion.dart';
import '../../widget/app_toss.dart';
import '../../widget/app_ui.dart';
import '../widgets/albailju_common.dart';
import 'client_screen/instant_pass_flow.dart' show kPassRefundLine, kPinScopeLine;
import 'plan_checkout.dart';

class PlanHubScreen extends StatefulWidget {
  const PlanHubScreen({
    super.key,
    this.source,
    this.initialPick,
    this.popOnSuccess = false,
    this.passOnly = false,
  });

  /// 어디서 들어왔나 — plan_hub_view·payment_attempt_* 의 source
  final String? source;

  /// 처음 골라 둘 상품: 'pass' | 'many' | 'fast'
  final String? initialPick;

  /// 산 뒤 이 화면을 true로 닫는다(산 걸로 바로 이어 할 일이 있는 입구)
  final bool popOnSuccess;

  /// 바로 공개 1회만 판다(구독 줄·구독 안내 숨김). 지금 공개·맨 위로 올리기는 구독이 아니라 이용권만 쓴다
  final bool passOnly;

  @override
  State<PlanHubScreen> createState() => _PlanHubScreenState();
}

class _PlanHubScreenState extends State<PlanHubScreen> {
  late final PlanCheckout _checkout = PlanCheckout(
    source: widget.source ?? 'plan_hub',
    onRecovered: () {
      _refresh();
      _toast('결제를 다시 확인해 지급했어요.');
    },
    onPassRecovered: () {
      if (!widget.passOnly || !mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar(); // 바로 위 일반 안내를 이 말로 바꾼다
      _toast('이용권 1장은 그대로 남아 있어요');
    },
  );
  BillingSummary? _summary;
  SubscriptionStatus? _status; // V3 구독의 남은 혜택 숫자
  ({String name, String value})? _lastPaid; // 최근 결제 한 줄, 없으면 줄 숨김
  bool _loading = true;
  int _refreshId = 0;
  bool _paying = false;
  // 결제는 됐는데 확인이 늦어지는 중 — 풀릴 때까지 같은 상품을 다시 결제하지 않는다(화면을 나갔다 와도 유지)
  bool get _pendingConfirm => PlanCheckout.isPending(_pick == 'pass' ? 'instant_1' : _picked?.id ?? '');
  void _onPendingChanged() {
    if (mounted) setState(() {});
  }
  bool _bought = false;
  bool _viewTracked = false;
  late String _pick = widget.passOnly ? 'pass' : widget.initialPick ?? 'pass';

  String get _source => widget.source ?? 'unknown';
  bool get _phoneEntry => _source == 'applicant_phone_limit' || _source == 'chat_phone_limit';
  bool get _postEntry => _source == 'post_free_limit';
  bool _showComparison = false;

  @override
  void initState() {
    super.initState();
    PlanCheckout.pending.addListener(_onPendingChanged);
    _checkout.start();
    _refresh();
  }

  @override
  void dispose() {
    ClientTrackingService.instance.track(
      'plan_hub_close',
      properties: {'source': _source, 'reason': _bought ? 'purchased' : 'back'},
    );
    PlanCheckout.pending.removeListener(_onPendingChanged);
    _checkout.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final request = ++_refreshId;
    setState(() => _loading = true);
    BillingService.fetchLastPayment().then((p) {
      if (mounted && request == _refreshId) setState(() => _lastPaid = p);
    });
    final results = await Future.wait<Object?>([
      BillingService.fetchSummary(),
      AiApi(baseUrl).fetchMySubscription().then<SubscriptionStatus?>((s) => s, onError: (_) => null),
    ]);
    final s = results[0] as BillingSummary;
    if (!mounted || request != _refreshId) return;
    setState(() {
      _summary = s;
      _status = results[1] as SubscriptionStatus?;
      _loading = false;
      // 구독 중이면 다른 구독은 못 산다(안드로이드 같은 구독 30일 연장만) — 고른 것을 바로 공개로
      if ((_phoneEntry || _postEntry) && (_pick == 'pass' || s.subscriptionFor(_pick) == null)) _pick = 'many';
      if (_pick != 'pass' && !s.canBuySubscription(_pick, isIos: Platform.isIOS)) _pick = 'pass';
      if (_pick != 'pass' && s.subscriptionFor(_pick) == null) _pick = 'pass';
    });
    _checkout.loadStorePrices(s.forSale).then((_) {
      if (mounted) setState(() {});
    });
    if (!_viewTracked) {
      _viewTracked = true;
      final props = {
        'source': _source,
        'passBalance': s.instantPasses,
        'subStatus': s.subscription == null ? 'none' : '${s.subscription!.version ?? ''}:${s.subscription!.plan ?? ''}',
      };
      ClientTrackingService.instance.track('plan_hub_view', properties: props);
      if (!widget.passOnly && (s.subscriptionFor('many') != null || s.subscriptionFor('fast') != null)) {
        ClientTrackingService.instance.track('subscription_page_view', properties: {'source': _source, 'scope': 'plans'});
      }
    }
  }

  PlanProduct? get _picked =>
      _summary == null ? null : _pick == 'pass' ? _summary!.pass : _summary!.subscriptionFor(_pick);

  Future<void> _buy() async {
    final p = _picked;
    if (_loading || _paying || _pendingConfirm || p == null || _checkout.confirmedPrice(p) == null) return;
    setState(() => _paying = true);
    final r = await _checkout.buy(context, p);
    if (!mounted) return;
    if (r != CheckoutResult.success) {
      setState(() {
        _paying = false;
      });
      // 서버가 다른 구독을 늘려 준 경우(conflict) 등 — 지금 상태를 다시 읽는다
      if (r == CheckoutResult.fail) _refresh();
      return;
    }
    _bought = true;
    // 이용권을 쓰러 돌아가는 입구는 닫힐 때까지 _paying을 풀지 않는다 — 새로고침 사이에 다시 결제되지 않게
    if (widget.popOnSuccess) {
      Navigator.pop(context, true);
      return;
    }
    if (!_postEntry && !_phoneEntry) setState(() => _paying = false);
    await _refresh();
    if (!mounted) return;
    final s = _summary;
    final backToPost = _postEntry || _source == 'post_job_publish';
    final backToAri = _source == 'phone_trial';
    final go = await showAppSuccess(
      context,
      title: p.isSubscription ? '${p.name} 구독을 시작했어요' : '바로 공개 이용권을 받았어요',
      message: p.isSubscription
          ? subscriptionBenefitLabels(p.plan, 'v4').firstOrNull
          : '공고를 올릴 때 바로 공개할 수 있어요',
      facts: [if (!p.isSubscription && s != null && s.balanceKnown && s.instantPasses >= 0) ('가진 바로 공개 이용권', '${s.instantPasses}장')],
      primaryLabel: backToPost ? '작성 중인 공고로 돌아가기' : _source == 'chat_phone_limit' ? '채팅으로 돌아가기' : _phoneEntry ? '지원자 목록으로 돌아가기' : backToAri ? '아리 설정으로 돌아가기' : '공고 올리기',
      secondaryLabel: '닫기',
    );
    if (!mounted) return;
    if (_postEntry || _phoneEntry) {
      Navigator.pop(context, true);
      return;
    }
    if (go != 'primary') return;
    if (backToPost || backToAri) {
      Navigator.pop(context);
    } else {
      Navigator.pushNamed(context, '/post_job');
    }
  }

  Future<void> _restore() async {
    if (!Platform.isIOS) {
      await _refresh();
      _toast('결제 상태를 서버에서 다시 확인했어요.');
      return;
    }
    try {
      await iap.restorePurchases(); // 돌아오는 구독 거래는 _checkout이 검증한다
      _toast('복원을 요청했어요. 스토어 결과를 확인할게요.');
    } catch (_) {
      _toast('복원을 요청하지 못했어요.');
    }
  }

  Future<void> _openStoreSubscriptions() async {
    final url = Uri.parse('itms-apps://apps.apple.com/account/subscriptions');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      _toast('App Store를 열 수 없어요. 설정 > Apple ID > 구독에서 해지할 수 있어요.');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static String _ymd(DateTime d) {
    final l = d.toLocal();
    return '${l.year}.${l.month.toString().padLeft(2, '0')}.${l.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final many = s?.subscriptionFor('many');
    final focused = (_postEntry || _phoneEntry) && !widget.passOnly && s?.subscription == null;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AlbailjuAppBar(
        title: focused ? '구독 안내' : widget.passOnly ? '바로 공개 이용권' : '내 이용권·구독',
        actions: [IconButton(tooltip: '새로고침', onPressed: _loading || _paying ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
      ),
      body:
          _loading || s == null
              ? const AppSkeletonList(rows: 4)
              : RefreshIndicator(
                onRefresh: () async {
                  if (!_paying && !_loading) await _refresh();
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
                  children: focused ? [
                    if (many != null && _pick != 'pass')
                      _offer(s, many)
                    else
                      TossCard(title: '구독 정보를 확인할 수 없어요', children: [
                        TextButton(onPressed: _refresh, child: const Text('다시 확인하기')),
                      ]),
                    _manageCard(s),
                  ] : [
                    if (!widget.passOnly && s.subscription == null) _productsCard(s),
                    if (!widget.passOnly) _subscriptionCard(s),
                    _passesCard(s),
                    if (widget.passOnly || s.subscription != null) _productsCard(s),
                    TossCard(title: '함께 쓰는 기능', children: [
                      TossRow(
                        icon: AppColorIcon.aiManager,
                        label: '아리 글쓰기',
                        trailing: tossValue('공고 올릴 때'),
                        onTap: () => Navigator.pushNamed(context, '/post_job'),
                      ),
                      TossRow(icon: AppColorIcon.wage, label: '임금 리포트', trailing: tossValue('공고 쓰기 급여 단계')),
                      TossRow(
                        icon: AppColorIcon.recommend,
                        label: '인재 보기',
                        onTap: () => Navigator.pushNamed(context, '/worker_map'),
                      ),
                    ]),
                    _manageCard(s),
                  ],
                ),
              ),
      bottomNavigationBar: _loading || s == null || (focused && (many == null || _pick == 'pass')) ? null : _bottom(s),
    );
  }

  Widget _offer(BillingSummary s, PlanProduct many) {
    final fast = s.subscriptionFor('fast');
    final product = _picked!;
    final instant = _checkout.confirmedPrice(s.pass);
    final period = Platform.isIOS ? '매월' : '30일';
    final isMany = product.plan == 'many';
    final timing = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (isMany) ...[
          const Text('12시간 뒤 공개 · 횟수 제한 없음', style: AppTextStyles.body1),
          const Divider(height: 24, color: AppColors.primaryMid),
          Text(instant == null ? '지금 바로 공개 · 별도 구매' : '지금 바로 공개 · 건당 $instant 별도', style: AppTextStyles.body1),
        ] else const Text('지금 바로 공개 · 횟수 제한 없음', style: AppTextStyles.body1),
      ]),
    );
    final phone = product.phoneTerms == null ? null : Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.phoneTerms!, style: AppTextStyles.h3),
        const SizedBox(height: 6),
        const Text('전체 공고에서 함께 써요. 아리가 지원자의 답변을 정리해 드려요.', style: AppTextStyles.body2),
      ],
    );
    return SubscriptionExposure(
      key: ValueKey(product.id),
      onView: () => _trackOffer(s, product.plan!),
      child: Material(color: AppColors.bgCard, child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Image.asset('assets/brand/iljui.png', width: 48, height: 48),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(product.name, style: AppTextStyles.body2.copyWith(color: AppColors.primaryDark)),
              Text(_checkout.priceLabel(product, prefix: '$period '), style: AppTextStyles.h1),
            ])),
          ]),
          const SizedBox(height: 24),
          Text(!isMany ? '공고를 횟수 제한 없이 바로 공개해요' :
              _phoneEntry && phone != null ? '남은 지원자도 아리가 전화로 확인해 드려요' :
              '공고를 올리면 12시간 뒤 공개돼요', style: AppTextStyles.h2),
          if (_phoneEntry && phone != null) ...[const SizedBox(height: 18), phone],
          const SizedBox(height: 18),
          timing,
          if (!_phoneEntry && phone != null) ...[const SizedBox(height: 18), phone],
          if (fast != null) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: _paying ? null : () => setState(() => _showComparison = !_showComparison),
              child: Text(_showComparison ? '비교 접기' : '바로 공개도 무제한인 요금제 비교'),
            ),
            if (_showComparison)
              for (final option in [many, fast])
                SubscriptionExposure(
                  key: ValueKey('compare_${option.id}'),
                  onView: () => _trackOffer(s, option.plan!),
                  child: _ProductRow(
                    title: option.name,
                    price: _checkout.priceLabel(option, prefix: '$period '),
                    sub: [option.plan == 'many' ? '12시간 뒤 무제한 · ${_checkout.instantExtra(s.pass)}' : '바로 공개 무제한',
                      if (option.phoneTerms != null) option.phoneTerms!].join('\n'),
                    selected: option.plan == _pick,
                    onTap: _paying ? null : () => setState(() => _pick = option.plan!),
                  ),
                ),
          ],
          if (product.phoneDetail != null || product.aiTerms != null)
            ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('아리 이용 한도와 통화 계산 방법', style: AppTextStyles.body1),
              children: [Text([product.phoneDetail, product.aiTerms].whereType<String>().join('\n'), style: AppTextStyles.body2)]),
        ]),
      )),
    );
  }

  Widget _subscriptionCard(BillingSummary s) {
    final sub = s.subscription;
    // iOS 자동 갱신만 '다음 결제일'. Android(PortOne 30일)·해지 예약·관리자 지급은 '끝나는 날'
    final renews = sub != null && !sub.canceled && (sub.provider == 'app_store' || (sub.provider == null && Platform.isIOS));
    final st = _status;
    final v3 = sub?.version == 'v3' && st != null && st.active;
    final cfg = subscriptionProductConfigs.where((p) => p.key == sub?.plan).firstOrNull;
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
    final benefits = sub == null || v3 ? const <String>[] : subscriptionBenefitLabels(sub.plan, sub.version);
    return TossCard(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
        child: Row(children: [
          AppColorIcon.crown,
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              sub != null ? '${sub.name} 구독 중' : s.subscriptionKnown ? '구독하지 않았어요' : '구독 확인 실패',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textPrimary, letterSpacing: -0.4),
            ),
          ),
          if (sub?.canceled == true) ...[const SizedBox(width: 6), const TossBadge('해지 예약')],
        ]),
      ),
      if (sub != null && sub.periodEnd != null)
        TossRow(icon: AppColorIcon.calendar, label: renews ? '다음 결제일' : '끝나는 날', trailing: tossValue(_ymd(sub.periodEnd!))),
      if (v3) ...[
        const SizedBox(height: 4),
        TossStats([
          st.instantRemaining == -1 || (cfg?.unlimitedInstant ?? false)
              ? TossStat.text('바로 공개', '무제한')
              : remain('바로 공개', st.instantRemaining, cfg?.instantCredits, '회'),
          remain('먼저 연락', st.directMonthlyRemaining, cfg?.directMonthly, '명'),
          remain('지도 알림', st.pushMonthlyRemaining, cfg?.pushMonthly, '회'),
        ]),
        const SizedBox(height: 12),
      ],
      for (final b in benefits)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Text(b, style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
        ),
      if (sub == null && s.subscriptionKnown && s.subscriptionFor('many') != null)
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Text('한 달에 여러 번 올린다면 구독이 편해요', style: TextStyle(fontSize: 15, color: AppColors.textBody, height: 1.4)),
        )
      else
        const SizedBox(height: 8),
    ]);
  }

  Widget _passesCard(BillingSummary s) {
    String count(int n) => n < 0 ? '무제한' : '$n장';
    Widget saleEnded(int n) => Row(mainAxisSize: MainAxisSize.min, children: [
      const TossBadge('판매 종료'),
      const SizedBox(width: 8),
      tossValue(count(n)),
    ]);
    return TossCard(title: '가지고 있는 이용권', action: const TossHeaderLink('만료 없음'), children: [
      TossRow(icon: AppColorIcon.instant, label: '바로 공개 이용권', trailing: tossValue(s.balanceKnown ? count(s.instantPasses) : '확인 실패')),
      if (s.instant7Passes > 0)
        TossRow(icon: AppColorIcon.instant7, label: '바로 공개 7일권', trailing: saleEnded(s.instant7Passes)),
      if (s.urgentPasses != 0)
        TossRow(icon: AppColorIcon.urgent, label: '긴급 호출', trailing: saleEnded(s.urgentPasses)),
    ]);
  }

  final _offersSeen = <String>{};

  void _trackOffer(BillingSummary s, String plan) {
    if (!_offersSeen.add(plan)) return;
    ClientTrackingService.instance.track('subscription_offer_view', properties: {
      'plan': plan, 'source': _source, 'surface': 'plan_hub',
      'phone_offer': s.subscriptionFor(plan)?.phoneTerms != null,
    });
    if (plan == 'fast' && s.subscription == null && s.phoneOffer != null) {
      ClientTrackingService.instance.track('phone_offer_view', properties: {
        'state': s.phoneOffer, 'plan': plan, 'source': _source,
      });
    }
  }

  Widget _productsCard(BillingSummary s) {
    final subscribed = s.subscription != null;
    bool can(String plan) => s.canBuySubscription(plan, isIos: Platform.isIOS);
    final ext = _extendLine(s);
    final many = s.subscriptionFor('many');
    final fast = s.subscriptionFor('fast');
    final chosen = _picked;
    final confirmed = _checkout.confirmedPrice(s.pass);
    final offer = confirmed == null ? null : s.pass?.offerLabel;
    final pass = _ProductRow(
        title: '바로 공개 이용권 1장',
        sub: [
          if (offer != null) keepWords(offer),
          keepWords('지금 바로 공개 · 최대 3일 맨 위 · 근무일까지(최대 7일) 노출'),
          if (confirmed != null) kPassRefundLine,
        ].join('\n'),
        price: PlanCheckout.isPending('instant_1') ? '확인 중' : _checkout.priceLabel(s.pass),
        selected: _pick == 'pass',
        onTap: () => setState(() => _pick = 'pass'),
      );
    return TossCard(title: '상품', children: [
      if (widget.initialPick != 'many' || widget.passOnly || many == null) pass,
      if (many != null && !widget.passOnly)
        SubscriptionExposure(
          key: const ValueKey('many'),
          onView: () => _trackOffer(s, 'many'),
          child: _ProductRow(
            title: many.name,
            // 근무 칸: 무료 3명, 4명부터 구독(12-08 근무 칸 가격)
            // '근무 관리 직원 4명부터'는 근무 칸 유료(WORK_TAB_PAYWALL)가 꺼진 동안 빼 둔다 — 지금은 누구나 무료(12-15 점검)
            sub: ['12시간 뒤 무제한 공개 · ${_checkout.instantExtra(s.pass)}', if (many.phoneTerms != null) many.phoneTerms!, if (subscribed && can('many') && ext != null) ext].join('\n'),
            price: _checkout.priceLabel(many, prefix: '월 '),
            selected: _pick == 'many',
            onTap: can('many') ? () => setState(() => _pick = 'many') : null,
          ),
        ),
      if (widget.initialPick == 'many' && !widget.passOnly && many != null) pass,
      if (fast != null && !widget.passOnly)
        SubscriptionExposure(
          key: const ValueKey('fast'),
          onView: () => _trackOffer(s, 'fast'),
          child: _ProductRow(
            title: fast.name,
            sub: [
              if (!subscribed && s.phoneOffer == 'v1_b' && fast.phoneTerms != null) '아리가 지원자에게 대신 전화해요 · ${fast.phoneTerms}',
              ['바로 공개 횟수 제한 없음', if (confirmed != null && s.fastCompareLine != null) s.fastCompareLine!].join(' · '),
              if (subscribed && can('fast') && ext != null) ext,
            ].join('\n'),
            price: _checkout.priceLabel(fast, prefix: '월 '),
            selected: _pick == 'fast',
            onTap: can('fast') ? () => setState(() => _pick = 'fast') : null,
          ),
        ),
      if (chosen != null && chosen.aiTerms != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Text(
            [
              if (chosen.phoneTerms != null && chosen.plan != 'many')
                chosen.phoneTerms!,
              if (chosen.phoneDetail != null) chosen.phoneDetail!,
              chosen.aiTerms!,
            ].join('\n'),
            style: AppTextStyles.body2,
          ),
        ),
      if (!widget.passOnly && subscribed && (many != null || fast != null))
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 2, 20, 10),
          child: Text('다른 구독은 지금 구독이 끝난 뒤 바꿀 수 있어요', style: AppTextStyles.body2),
        ),
    ]);
  }

  Widget _manageCard(BillingSummary s) {
    final sub = s.subscription;
    final storeSub = Platform.isIOS && (sub?.provider == 'app_store' || sub?.provider == null);
    return TossCard(children: [
      if (sub != null && !widget.passOnly)
        storeSub
            ? TossRow(icon: AppColorIcon.appStore, label: '구독 해지', trailing: tossValue('App Store에서 해지'), onTap: _openStoreSubscriptions)
            : TossRow(
              icon: AppColorIcon.info,
              label: '구독 해지',
              trailing: tossValue(sub.provider == 'portone' || !Platform.isIOS ? '자동 결제 없음 · 끝나면 멈춰요' : '고객센터로 문의'),
            ),
      if (_lastPaid != null)
        TossRow(icon: AppColorIcon.info, label: '최근 결제 · ${_lastPaid!.name}', trailing: tossValue(_lastPaid!.value)),
      TossRow(icon: AppColorIcon.restore, label: Platform.isIOS ? '구매 복원' : '결제 상태 다시 확인', onTap: _restore),
      TossRow(
        icon: AppColorIcon.mail,
        label: '결제 문의 메일 보내기',
        onTap: () => launchUrl(Uri(
          scheme: 'mailto',
          path: 'hsm@albailju.co.kr', // 웹·서버·FAQ는 모두 hsm@ — support@는 받는 곳이 없었다(12-15 점검)
          queryParameters: {'subject': '[알바일주] 결제 내역 문의', 'body': '문의 내용을 입력해주세요.'},
        )),
      ),
    ]);
  }

  /// 안드로이드 같은 구독 다시 사기 — '지금 구독 끝(12.28)에서 30일 늘어나요'
  String? _extendLine(BillingSummary s) {
    final end = s.subscription?.periodEnd;
    return end == null ? '지금 구독 끝에서 30일 늘어나요' : '지금 구독 끝(${_ymd(end)})에서 30일 늘어나요';
  }

  Widget? _bottom(BillingSummary s) {
    final p = _picked;
    final price = _checkout.confirmedPrice(p);
    if (p == null || price == null || (_pick == 'pass' && _pendingConfirm)) {
      final waiting = _pendingConfirm || _paying;
      final checking = _checkout.checkingPrices;
      return AppBottomBar(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_pendingConfirm)
            Text(
              keepWords(_pick == 'pass'
                  ? '잠시 뒤 오른쪽 위 새로고침을 눌러 이용권이 들어왔는지 확인해 주세요.'
                  : '잠시 뒤 오른쪽 위 새로고침을 눌러 구독 상태를 확인해 주세요.'),
              style: AppTextStyles.body2,
              textAlign: TextAlign.center,
            )
          else if (!waiting)
            Semantics(liveRegion: true, child: Text(
              checking ? '가격을 확인하고 있어요.' : '가격을 확인하지 못했어요.',
              style: AppTextStyles.body2,
            )),
          const SizedBox(height: 8),
          AppPrimaryButton(
            label: waiting ? pendingPurchaseLabel : '가격 다시 확인하기',
            loading: !waiting && checking,
            onPressed: waiting || checking ? null : () {
              if (!_loading && !_paying) _refresh();
            },
          ),
        ]),
      );
    }
    final extend = p.isSubscription && s.isExtension(p.plan ?? '', isIos: Platform.isIOS);
    final note =
        extend
            ? '$price · ${_extendLine(s)}'
            : !p.isSubscription
            ? kPassRefundLine
            : Platform.isIOS
            ? '매월 $price 자동 결제 · 언제든 App Store에서 해지할 수 있어요'
            : '$price · 30일 이용 · 자동으로 다시 결제되지 않아요';
    return AppBottomBar(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!p.isSubscription)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(keepWords(kPinScopeLine), style: AppTextStyles.caption, textAlign: TextAlign.center),
          ),
        Text(note, style: AppTextStyles.body2, textAlign: TextAlign.center),
        // 애플 3.1.2(c): 자동 갱신 구독은 앱 안에 이용약관(EULA)·개인정보처리방침 링크가 있어야 한다(12-16 반려)
        if (p.isSubscription)
          const SubscriptionLegalLinks()
        else
          const SizedBox(height: 8),
        AppPrimaryButton(
          label: _pendingConfirm
              ? pendingPurchaseLabel
              : extend ? '$price 결제하고 30일 연장' : p.isSubscription && Platform.isIOS ? '월 $price 구독하기' : '$price 결제하기',
          loading: _paying,
          onPressed: _pendingConfirm ? null : _buy,
        ),
      ]),
    );
  }
}

/// 상품 줄 — 고른 줄만 연파랑 + 파란 테두리(파랑은 누르는 것·고른 것만). 값은 돈 초록.
class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.title,
    required this.sub,
    required this.price,
    this.selected = false,
    this.onTap,
  });
  final String title;
  final String sub;
  final String price;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.md);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      // 살 수 없는 상품(구독 중의 다른 구독)은 옅게
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: AnimatedContainer(
        duration: AppMotion.fast,
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryLight : AppColors.bgSoft,
          borderRadius: radius,
          border: Border.all(color: selected ? AppColors.primary : Colors.transparent, width: 1.5),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                    Text(price, style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    )),
                  ],
                ),
                const SizedBox(height: 2),
                Text(sub, style: AppTextStyles.body2),
              ]),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
