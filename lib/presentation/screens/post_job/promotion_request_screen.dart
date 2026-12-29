import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../data/services/ad_request_service.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../utils/ad_banner_image.dart';
import '../../../widget/app_kit.dart';
import '../../../widget/app_ui.dart';
import '../../widgets/albailju_common.dart';
import '../potrone_screen.dart';

// 시작일·공고 기간 계산은 웹 src/lib/adForm.mjs와 같다. 날짜는 모두 한국 날짜 'YYYY-MM-DD'
const _days = 30;
String _ymd(DateTime kst) => '${kst.year}-${'${kst.month}'.padLeft(2, '0')}-${'${kst.day}'.padLeft(2, '0')}';
String _monthDay(String ymd) => '${int.parse(ymd.substring(5, 7))}월 ${int.parse(ymd.substring(8, 10))}일';
DateTime _kst([DateTime? t]) => (t ?? DateTime.now()).toUtc().add(const Duration(hours: 9));

/// 바로 · 내일 · 다음 주 월요일(내일이 월요일이면 뺀다). 전에 고른 다른 날짜는 뒤에 붙인다
List<(String, String)> adStartOptions(String saved, [DateTime? now]) {
  final today = _kst(now);
  String plus(int d) => _ymd(today.add(Duration(days: d)));
  final tomorrow = plus(1), monday = plus(8 - today.weekday);
  return [
    ('', '바로'),
    (tomorrow, '내일'),
    if (monday != tomorrow) (monday, '다음 주 월요일'),
    if (saved.compareTo(tomorrow) > 0 && saved != monday) (saved, _monthDay(saved)),
  ];
}

/// 광고가 걸리는 마지막 날 — 이보다 먼저 근무가 끝나는 공고는 연결할 수 없다(서버 lib/adSelfServe.js와 같은 기준)
String adLastDay(String start, [DateTime? now]) {
  final today = _kst(now);
  final from = start.compareTo(_ymd(today)) > 0 ? DateTime.parse('${start}T00:00:00Z') : today;
  return _ymd(from.add(const Duration(days: _days - 1)));
}

bool adJobFits(AdEligibleJob job, String start, [DateTime? now]) => (job.endDate ?? '').isEmpty || job.endDate!.compareTo(adLastDay(start, now)) >= 0;

/// 주소칸에 'instagram.com/…'처럼 적어도 되게. 못 쓰는 주소면 null
String? adUrl(String value) {
  final t = value.trim();
  if (t.isEmpty) return null;
  final url = RegExp('^https?://', caseSensitive: false).hasMatch(t) ? t.replaceFirst(RegExp('^http:', caseSensitive: false), 'https:') : 'https://$t';
  final uri = Uri.tryParse(url);
  return uri != null && uri.host.contains('.') && !uri.host.contains(' ') ? url : null;
}

/// 광고 하기 — 내 광고 목록 + 세 단계 등록(이미지 → 연결 → 확인·결제). 12-11 대표 승인, 안드로이드만(아이폰은 [openAds]가 웹으로).
/// 저장을 먼저 하고 결제창을 연다: 창을 닫아도 적은 것이 남고, 목록에서 이어서 결제할 수 있다.
class PromotionRequestScreen extends StatefulWidget {
  const PromotionRequestScreen({super.key, this.api, this.pay, this.initialJobId});
  final int? initialJobId;
  final AdRequestApi? api;

  /// 결제창(시험에서 바꿔 끼운다). 결제됐으면 imp_uid, 닫았거나 실패면 null
  final Future<String?> Function(AdOrder order, String buyer)? pay;

  @override
  State<PromotionRequestScreen> createState() => _PromotionRequestScreenState();
}

class _PromotionRequestScreenState extends State<PromotionRequestScreen> {
  static const _won = '50,000원'; // 화면 표시용. 실제 청구액은 서버가 정한다
  static const _statuses = {
    'payment_pending': '결제 전',
    'paid_in_review': '내용 확인 중',
    'changes_requested': '고칠 점이 있어요',
    'scheduled': '시작을 기다려요',
    'live': '광고 중',
    'ended': '끝난 광고',
    'refund_pending': '환불 준비 중',
    'refunded': '환불 완료',
    'rejected': '걸 수 없는 내용',
    'submitted': '내용 확인 중',
    'content_approved': '확인 완료',
    'paid_pending_schedule': '시작을 기다려요',
  };
  static const _dests = [
    ('internal_job', '내 공고에서 지원받기', '지원과 채팅을 알바일주에서 받아요'),
    ('external_url', '내 홈페이지로 보내기', '홈페이지 · 인스타 · 네이버 플레이스'),
    ('intro_page', '소개 페이지 만들기', '홈페이지가 없을 때 · 설명과 전화 버튼'),
  ];

  late final AdRequestApi _api = widget.api ?? AdRequestService();
  final _title = TextEditingController(), _sub = TextEditingController();
  final _url = TextEditingController(), _desc = TextEditingController(), _tel = TextEditingController();
  final _scroll = ScrollController();

  bool _loading = true;
  String? _loadError;
  List<AdRequestSummary> _mine = const [];
  List<AdEligibleJob> _jobs = const [];
  String _company = '', _phone = '';

  int _step = 0; // 0 내 광고 · 1 이미지 · 2 연결 · 3 확인·결제 · 4 끝
  int? _savedId;
  bool _paid = false; // 결제 뒤 고치는 중이면 다시 결제하지 않는다
  String _mode = 'img';
  Color _color = adColors.first.$2;
  Uint8List? _image; // 새로 만든 1600×400
  String? _oldImage;
  String? _oldTitle, _oldSub; // 고칠 때 이미지를 그대로 두면 제목도 그대로
  String _dest = 'internal_job';
  int? _jobId;
  String _start = '';
  bool _busy = false;
  (String, String)? _unsure; // 결제는 했는데 확인을 못 한 것(imp_uid, 주문번호) — 다시 눌러도 또 결제하지 않고 확인만
  String? _error;
  Timer? _draw;
  int _drawing = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _draw?.cancel();
    for (final c in [_title, _sub, _url, _desc, _tel]) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final (mine, jobs, _) = await (_api.fetchMine(), _api.fetchEligibleJobs(), _loadCompany()).wait;
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _jobs = jobs;
        _loading = false;
      });
      final existing = mine.any((r) => r.jobId == widget.initialJobId && bannerInProgress(r));
      if (mine.isEmpty || (widget.initialJobId != null && !existing)) _new();
    } catch (_) {
      if (mounted) setState(() => (_loading = false, _loadError = '화면을 불러오지 못했어요'));
    }
  }

  // 가게 이름·전화는 프로필에 이미 있다 — 다시 치게 하지 않는다
  Future<void> _loadCompany() async {
    if (widget.api != null) return;
    try {
      final res = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/client/profile'));
      if (res.statusCode != 200) return;
      final raw = jsonDecode(res.body);
      final d = raw['data'] ?? raw;
      _company = '${d['company_name'] ?? ''}'.trim();
      if (_company.isEmpty) _company = '${d['manager_name'] ?? d['name'] ?? ''}'.trim();
      _phone = '${d['manager_phone'] ?? d['phone'] ?? ''}'.trim();
    } catch (_) {}
  }

  void _new() {
    final job =
        _jobs
            .where((j) => (widget.initialJobId == null || j.id == widget.initialJobId) && adJobFits(j, ''))
            .firstOrNull;
    // 안내를 누른 뒤 마감돼도 다른 공고로 몰래 바꾸지 않는다.
    if (widget.initialJobId != null && job == null) {
      setState(() => _loadError = '이 공고는 지금 배너에 연결할 수 없어요. 공개 상태와 근무 종료일을 확인해 주세요.');
      return;
    }
    for (final c in [_title, _sub, _url, _desc]) {
      c.clear();
    }
    _tel.text = _phone;
    setState(() {
      _savedId = null;
      _unsure = null;
      _paid = false;
      _mode = 'img';
      _image = null;
      _oldImage = _oldTitle = _oldSub = null;
      _jobId = job?.id;
      _dest = job == null ? 'external_url' : 'internal_job';
      _start = '';
      _step = 1;
      _error = null;
    });
  }

  /// 결제 전 광고를 이어서 결제하거나([step] 3), 고칠 점이 온 광고를 고친다
  void _continue(AdRequestSummary r, int step) {
    _title.clear();
    _sub.clear();
    _url.text = r.destinationUrl ?? '';
    _desc.text = r.description ?? '';
    _tel.text = r.contactPhone ?? _phone;
    setState(() {
      _savedId = r.id;
      _unsure = null;
      _paid = r.paid;
      _mode = 'img';
      _image = null;
      _oldImage = r.imageUrl;
      _oldTitle = r.title;
      _oldSub = r.subtitle;
      _dest = r.destinationType ?? 'external_url';
      _jobId = r.jobId;
      _start = r.startDate ?? '';
      _step = step;
      _error = null;
    });
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _back() {
    if (_busy) return;
    if (_step >= 2 && _step <= 3) return _go(_step - 1);
    if (_step == 1 && _mine.isNotEmpty) return _go(0);
    Navigator.pop(context);
  }

  bool get _hasImage => _image != null || (_mode == 'img' && _oldImage != null);

  String? _problem(int step) {
    if (step == 1) {
      if (_mode == 'txt') return _title.text.trim().isEmpty ? '광고 제목을 적어 주세요.' : null;
      return _hasImage ? null : '광고 이미지를 골라 주세요.';
    }
    switch (_dest) {
      case 'external_url':
        return adUrl(_url.text) == null ? '홈페이지 주소를 확인해 주세요.' : null;
      case 'intro_page':
        if (_desc.text.trim().isEmpty) return '소개 글을 적어 주세요.';
        final n = _tel.text.replaceAll(RegExp('[^0-9]'), '').length;
        return n < 8 || n > 12 ? '전화번호를 확인해 주세요.' : null;
      default:
        return _jobs.any((j) => j.id == _jobId && adJobFits(j, _start)) ? null : '지원받을 공고를 골라 주세요.';
    }
  }

  void _next() {
    final p = _problem(_step) ?? (_mode == 'txt' && _image == null ? '이미지를 만드는 중이에요. 잠시 뒤 다시 눌러 주세요.' : null);
    p == null ? _go(_step + 1) : setState(() => _error = p);
  }

  Future<void> _pickImage() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2400);
      if (x == null) return;
      final png = await adPhotoBanner(await x.readAsBytes());
      if (mounted) setState(() => (_image = png, _error = null));
    } catch (_) {
      if (mounted) setState(() => _error = '이 이미지는 열 수 없어요. PNG나 JPG 이미지를 골라 주세요.');
    }
  }

  // 글자로 만들기는 적는 대로 이미지를 다시 그린다
  void _redraw() {
    _draw?.cancel();
    setState(() => _error = null);
    final turn = ++_drawing;
    if (_title.text.trim().isEmpty) return setState(() => _image = null);
    _draw = Timer(const Duration(milliseconds: 200), () async {
      final png = await adTextBanner(_title.text, _sub.text, _color);
      if (mounted && turn == _drawing && _mode == 'txt') setState(() => _image = png);
    });
  }

  Future<int> _save() async {
    File? file;
    if (_image != null) {
      file = File('${Directory.systemTemp.path}/ad_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(_image!);
    }
    final company = _company.isEmpty ? '사장님 가게' : _company;
    final text = _mode == 'txt' && _title.text.trim().isNotEmpty;
    final keep = _image == null; // 이미지를 안 바꿨다
    return _api.submit(
      AdRequestDraft(
        requestId: _savedId,
        companyName: company,
        title: text ? _title.text.trim() : (keep ? _oldTitle : null) ?? company,
        subtitle: text ? _sub.text.trim() : (keep ? _oldSub : null) ?? '',
        destinationType: _dest,
        destinationUrl: _dest == 'external_url' ? adUrl(_url.text) : null,
        jobId: _dest == 'internal_job' ? _jobId : null,
        description: _dest == 'intro_page' ? _desc.text.trim() : '',
        contactPhone: _dest == 'intro_page' ? _tel.text : null,
        startDate: _start,
        imageFile: file,
      ),
    );
  }

  Future<String?> _payWindow(AdOrder o, String buyer) async {
    final r = await Navigator.push(
      context,
      MaterialPageRoute<Object?>(
        builder:
            (_) => PortonePaymentScreen(
              count: 1,
              companyName: buyer,
              companyPhone: o.tel,
              amount: o.amount,
              productName: o.name,
              merchantUid: o.merchantUid,
              userCode: o.userCode,
            ),
      ),
    );
    return r is Map && r['success'] == true ? '${r['imp_uid']}' : null;
  }

  /// 결제됐는지 서버에 다시 묻는다 — 창을 닫았어도 웹훅으로 이미 처리됐을 수 있다
  Future<bool> _paidOnServer() async {
    try {
      _mine = await _api.fetchMine();
      return _mine.any((r) => r.id == _savedId && r.paid);
    } catch (_) {
      return false;
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final p = _problem(1) ?? _problem(2);
    if (p != null) return setState(() => _error = p);
    setState(() => (_busy = true, _error = null));
    String? fail;
    try {
      _savedId = await _save();
      if (!_paid) fail = await _pay(_savedId!);
      if (fail == null) {
        await _paidOnServer(); // 목록을 새로
        if (mounted) _go(4);
      }
    } catch (e) {
      fail = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => (_busy = false, _error = fail));
  }

  /// 끝까지 됐으면 null, 아니면 화면에 보일 말
  Future<String?> _pay(int id) async {
    if (_unsure == null) {
      final buyer = _company.isEmpty ? '사장님' : _company;
      final AdOrder order;
      try {
        order = await _api.order(id, name: buyer);
      } on AdAlreadyPaid {
        return null;
      }
      if (!mounted) return null;
      final impUid = await (widget.pay ?? _payWindow)(order, buyer);
      if (impUid == null) return await _paidOnServer() ? null : '결제를 취소했어요. 적은 내용은 저장돼 있어요.';
      _unsure = (impUid, order.merchantUid);
    }
    final (impUid, merchantUid) = _unsure!;
    for (var i = 0; i < 3; i++) {
      try {
        final said = await _api.complete(id, impUid: impUid, merchantUid: merchantUid);
        _unsure = null;
        return said;
      } catch (_) {
        if (i < 2) await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    if (!await _paidOnServer()) return '결제를 확인하지 못했어요. 다시 눌러 확인해 주세요. 돈이 또 나가지는 않아요. 계속 안 되면 고객센터로 알려 주세요.';
    _unsure = null;
    return null;
  }

  // ── 그림 ──

  Widget _banner({double radius = AppRadius.md}) {
    final old = _oldImage;
    Widget img;
    if (_image != null) {
      img = Image.memory(_image!, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (_mode == 'img' && old != null) {
      img = Image.network(old.startsWith('http') ? old : '$baseUrl$old', fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.bgMuted));
    } else {
      img = ColoredBox(color: AppColors.primaryLight, child: Center(child: Text('여기에 내 이미지가 보여요', style: AppTextStyles.body2)));
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: AspectRatio(aspectRatio: 4, child: img));
  }

  Widget _head(String title, String sub) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppTextStyles.h1.copyWith(fontWeight: FontWeight.w700, height: 1.4)),
        const SizedBox(height: 6),
        Text(sub, style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
      ],
    ),
  );

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10),
    child: Text(t, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
  );

  Widget _field(String label, TextEditingController ctrl, {Key? key, String? hint, int? max, int lines = 1, TextInputType? type, ValueChanged<String>? onChanged}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _label(label),
      TextField(
        key: key,
        controller: ctrl,
        maxLength: max,
        maxLines: lines,
        keyboardType: type,
        onChanged: onChanged ?? (_) => _error == null ? null : setState(() => _error = null),
        decoration: InputDecoration(hintText: hint, counterText: ''),
      ),
    ],
  );

  Widget _option({required bool on, required VoidCallback? onTap, required String title, String? sub}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: AppSelectCard(
        selected: on,
        onTap: onTap ?? () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 22, color: on ? AppColors.primary : AppColors.textDisabled),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                    if (sub != null && sub.isNotEmpty) ...[const SizedBox(height: 2), Text(sub, style: AppTextStyles.body2)],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _listPage() => [
    _head('내 광고', '알바생 홈에 30일 동안 걸려요'),
    for (final r in _mine)
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      _statuses[r.status] ?? '확인 중',
                      if (r.startAt != null && r.endAt != null) '${_monthDay(_ymd(_kst(r.startAt)))} ~ ${_monthDay(_ymd(_kst(r.endAt)))}',
                    ].join(' · '),
                    style: AppTextStyles.body2,
                  ),
                  if (r.reviewNote?.isNotEmpty == true) ...[
                    const SizedBox(height: 4),
                    Text(r.reviewNote!, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
                  ],
                ],
              ),
            ),
            if (r.canPay) AppHeadPill('결제하기', onPressed: () => _continue(r, 3)),
            if (r.canFix) AppHeadPill('고치기', onPressed: () => _continue(r, 1)),
          ],
        ),
      ),
  ];

  List<Widget> _imagePage() => [
    _head('광고 이미지를 올려 주세요', '알바생 홈에 30일 동안 걸려요'),
    AppSegment<String>(
      items: const [('img', '이미지 올리기'), ('txt', '글자로 만들기')],
      value: _mode,
      onChanged: (m) {
        if (m == _mode) return;
        setState(() => (_mode = m, _image = null, _error = null));
        if (m == 'txt') _redraw();
      },
    ),
    const SizedBox(height: 14),
    if (_mode == 'img')
      AppGrayButton(label: _hasImage ? '다른 이미지 고르기' : '이미지 고르기', height: 52, onPressed: _pickImage)
    else ...[
      _field('광고 제목', _title, key: const Key('ad_title'), hint: '예) 주말 홀서빙 모집', max: 16, onChanged: (_) => _redraw()),
      _field('한 줄 설명', _sub, hint: '예) 일급 12만 원 · 당일 지급', max: 24, onChanged: (_) => _redraw()),
      const SizedBox(height: 14),
      Row(
        children: [
          for (final (name, color) in adColors)
            Semantics(
              button: true,
              selected: _color == color,
              label: '$name 바탕',
              child: GestureDetector(
                onTap: () {
                  _color = color;
                  _redraw();
                },
                child: Container(
                  width: 44,
                  height: 44,
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _color == color ? AppColors.primary : Colors.transparent, width: 2)),
                  child: DecoratedBox(decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                ),
              ),
            ),
        ],
      ),
    ],
    _label('알바생 홈에 이렇게 보여요'),
    Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: _banner(),
    ),
    if (_mode == 'img') ...[
      const SizedBox(height: 8),
      Text('가로로 긴 이미지가 좋아요. 글자는 크고 짧게 넣어 주세요.', style: AppTextStyles.body2),
    ],
  ];

  List<Widget> _linkPage() => [
    _head('누르면 어디로 갈까요?', '광고를 누른 알바생이 보게 될 화면이에요'),
    for (final (key, label, hint) in _dests)
      _option(on: _dest == key, title: label, sub: hint, onTap: () => setState(() => (_dest = key, _error = null))),
    if (_dest == 'internal_job') ...[
      _label('어느 공고로 받을까요?'),
      if (_jobs.isEmpty)
        Text('지금 모집 중인 공고가 없어요. 공고를 먼저 올리거나 다른 곳을 골라 주세요.', style: AppTextStyles.body2)
      else ...[
        for (final j in _jobs)
          _option(
            on: _jobId == j.id && adJobFits(j, _start),
            title: j.title,
            sub: adJobFits(j, _start) ? j.location : '근무가 ${_monthDay(j.endDate!)}에 끝나서 고를 수 없어요 · 광고는 ${_monthDay(adLastDay(_start))}까지',
            onTap: adJobFits(j, _start) ? () => setState(() => (_jobId = j.id, _error = null)) : null,
          ),
        Text('광고가 걸린 30일 동안 공고도 함께 열려 있어요.', style: AppTextStyles.body2),
      ],
    ],
    if (_dest == 'external_url') _field('주소', _url, key: const Key('ad_url'), hint: 'https://', max: 500, type: TextInputType.url),
    if (_dest == 'intro_page') ...[
      _field('소개 글', _desc, key: const Key('ad_desc'), hint: '어떤 가게이고 어떤 사람을 찾는지 적어 주세요', max: 2000, lines: 5),
      _field('전화번호', _tel, hint: '광고를 누른 알바생에게 보여요', max: 14, type: TextInputType.phone),
    ],
  ];

  List<Widget> _confirmPage() {
    final dest = switch (_dest) {
      'internal_job' => _jobs.where((j) => j.id == _jobId).firstOrNull?.title ?? '내 공고',
      'external_url' => adUrl(_url.text) ?? '',
      _ => '소개 페이지',
    };
    return [
      _head('이대로 걸까요?', '내용을 확인한 뒤 자동으로 걸려요'),
      _banner(),
      _label('언제 시작할까요?'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (value, label) in adStartOptions(_start))
            AppFilterPill(label, selected: _start == value, onTap: () => setState(() => (_start = value, _error = null))),
        ],
      ),
      const SizedBox(height: 16),
      for (final (k, v) in [('보이는 곳', '알바생 홈'), ('기간', '30일'), ('누르면', dest), ('금액', _paid ? '결제 완료' : _won)])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 92, child: Text(k, style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary))),
              Expanded(child: Text(v, textAlign: TextAlign.right, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700))),
            ],
          ),
        ),
      const SizedBox(height: 8),
      Text('걸 수 없는 내용이면 고칠 점을 먼저 알려 드리고, 그래도 어려우면 전액 돌려드려요. 지원자 수는 약속하지 않아요.', style: AppTextStyles.body2),
    ];
  }

  List<Widget> _donePage() => [
    const SizedBox(height: 24),
    _head('광고를 등록했어요', '내용을 확인하고 ${_start.isEmpty ? '바로' : '${_monthDay(_start)}부터'} 30일 동안 걸어 드려요. 시작하면 알림을 보내 드릴게요.'),
    _banner(),
  ];

  @override
  Widget build(BuildContext context) {
    const bar = AlbailjuAppBar(title: '광고 하기');
    if (_loading) return const Scaffold(backgroundColor: AppColors.bgCard, appBar: bar, body: AppSkeletonList());
    if (_loadError != null) {
      return Scaffold(
        backgroundColor: AppColors.bgCard,
        appBar: bar,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!, style: AppTextStyles.body1),
              AppTextLink('다시 시도', onPressed: () {
                setState(() => _loading = true);
                _load();
              }),
            ],
          ),
        ),
      );
    }
    final page = switch (_step) { 0 => _listPage(), 1 => _imagePage(), 2 => _linkPage(), 3 => _confirmPage(), _ => _donePage() };
    return PopScope(
      canPop: !_busy && (_step == 0 || _step == 4 || (_step == 1 && _mine.isEmpty)),
      onPopInvokedWithResult: (done, _) => done ? null : _back(),
      child: Scaffold(
        backgroundColor: AppColors.bgCard,
        appBar: AlbailjuAppBar(title: _step >= 1 && _step <= 3 ? '광고 하기 $_step/3' : '광고 하기'),
        body: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: AbsorbPointer(
            absorbing: _busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...page,
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Semantics(liveRegion: true, child: Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error))),
                  ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: AppBottomBar(
          child: AppPrimaryButton(
            label: switch (_step) { 0 => '광고 등록하기', 1 || 2 => '다음', 3 => _paid ? '고쳐서 다시 내기' : _unsure != null ? '결제 다시 확인하기' : '$_won 결제하고 등록하기', _ => '내 광고 보기' },
            loading: _busy,
            onPressed: switch (_step) { 0 => _new, 1 || 2 => _next, 3 => _submit, _ => () => _go(0) },
          ),
        ),
      ),
    );
  }
}
