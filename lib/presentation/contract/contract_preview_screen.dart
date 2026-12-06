import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/app_theme.dart';
import '../../data/services/contract_service.dart' show ContractProblems, ContractService;

/// 서버 `contract` 로 보내는 칸 (날짜·시간은 제안 칸에서 고친다. 주소·전화는 받지 않는다 — 12-06 당사자 칸 최소화)
const _contractKeys = [
  'form', 'place', 'duty', 'breakMinutes', 'daysText', 'weekdays', 'weeklyHoliday', 'extra',
  'wageUnit', 'wageAmount', 'bonus', 'extras', 'payDay', 'payMethod', 'insurance',
  'bizName', 'repName',
];

const _insDefault = {'employment': true, 'accident': true, 'pension': false, 'health': false};
const _days = ['월', '화', '수', '목', '금', '토', '일'];

// [+ 선택 추가] 칩. 시안의 '근무일 시간 따로 정하기'는 서버가 날짜별 시간을 받을 때 연결한다(지금은 숨김)
const _optList = [
  ['bonus', '상여금'],
  ['extras', '수당'],
  ['ins', '사회보험 바꾸기'],
  ['extra', '기타 문구'],
  ['formB', '고정 직원 양식으로'],
];

// 서버 problems 문장 → 칸. 못 찾으면 맨 위에 보인다
const _problemKey = {
  '휴게': 'breakMinutes', '업무': 'duty', '최저임금': 'wageAmount', '장소': 'place', '사업장': 'bizName',
  '요일': 'weekdays', '주휴일': 'weeklyHoliday', '기타 문구': 'extra',
};

// 계약서 줄(서버 html의 .h .l .date .pr .intro) — 문서 순서대로
final _lineRe = RegExp(r'<(div|p) class="(?:h|l|date|pr|intro)">(.*?)</\1>', dotAll: true);

/// 새 계약서에서 전 계약서와 달라진 줄 번호(0부터, 문서 순서)
List<int> changedLines(String before, String after) {
  final prev = _lineRe.allMatches(before).map((m) => m.group(2)).toSet();
  final now = _lineRe.allMatches(after).map((m) => m.group(2)).toList();
  return [for (var i = 0; i < now.length; i++) if (!prev.contains(now[i])) i];
}

/// 계약서 끝까지 시트 위로 굴려 볼 수 있게 아래 여백을 주고, 바뀐 줄을 1초 노랗게 한다
String decorateContract(String html, {String? before}) {
  final lines = before == null ? const <int>[] : changedLines(before, html);
  final js = '<style>body{padding-bottom:60vh!important}.flash{animation:fl 1s ease-out}'
      '@keyframes fl{0%,35%{background:#FFE58A}100%{background:transparent}}</style>'
      '<script>(function(){var c=${jsonEncode(lines)},e=document.querySelectorAll(".h,.l,.date,.pr,.intro");'
      'c.forEach(function(i){if(e[i])e[i].classList.add("flash")});'
      'if(c.length&&e[c[0]])e[c[0]].scrollIntoView({block:"center"})})();</script>';
  final i = html.lastIndexOf('</body>');
  return i < 0 ? '$html$js' : html.replaceRange(i, i, js);
}

/// 사장님: 보내기 전 계약서 미리보기. 계약서가 전체 화면, 고치는 칸은 끌어 올리는 시트(접힘·반·전체).
/// 칸을 바꾸면 잠깐 뒤 [fetch]로 다시 만들고 바뀐 줄이 노랗게 반짝인다. 닫을 때 고친 `contract` 값을 돌려준다(그냥 뒤로 가면 null)
class ContractPreviewScreen extends StatefulWidget {
  final Map<String, dynamic> initial; // 첫 미리보기 응답
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> contract) fetch;
  final Widget Function(String html)? htmlView; // 테스트용
  final Future<Map<String, dynamic>> Function(ImageSource source)? scan; // 테스트용(사업자등록증 읽기)
  final Duration debounce;
  const ContractPreviewScreen({
    super.key,
    required this.initial,
    required this.fetch,
    this.htmlView,
    this.scan,
    this.debounce = const Duration(milliseconds: 700),
  });

  @override
  State<ContractPreviewScreen> createState() => _ContractPreviewScreenState();
}

class _ContractPreviewScreenState extends State<ContractPreviewScreen> {
  late Map<String, dynamic> _f; // 보내는 칸
  late Map<String, dynamic> _info; // 서버가 준 보기용 값(날짜·시간·시급 등)
  late String _html;
  late String _shown; // 웹뷰에 보이는 html(반짝임 포함)
  String? _bizNumber;
  int _minBreak = 0;
  bool _loading = false;
  bool _edited = false;
  bool _bizEdit = false;
  bool _scanning = false;
  late Set<String> _opts;
  List<String> _problems = const [];
  Timer? _timer;
  int _seq = 0;
  final _ctl = <String, TextEditingController>{};
  final _sheet = DraggableScrollableController();
  double _bodyH = 700;
  int _snapAt = 0;

  static const _halfSize = 0.55, _fullSize = 0.92;
  static const _headH = 56.0, _bottomH = 76.0;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _info = {...((r['fields'] as Map?)?.cast<String, dynamic>() ?? const {})};
    _f = {for (final k in _contractKeys) if (_info[k] != null) k: _info[k]};
    _f['insurance'] = {...?((_f['insurance']) as Map?)?.cast<String, dynamic>()};
    _f['extras'] = [for (final e in (_f['extras'] as List? ?? const [])) {...(e as Map).cast<String, dynamic>()}];
    _bizNumber = _info['bizNumber']?.toString();
    final ins = _f['insurance'] as Map;
    _opts = {
      if (((_f['bonus'] as num?) ?? 0) > 0) 'bonus',
      if ((_f['extras'] as List).isNotEmpty) 'extras',
      if (_insDefault.entries.any((e) => (ins[e.key] == true) != e.value)) 'ins',
      if ('${_f['extra'] ?? ''}'.isNotEmpty) 'extra',
      if (_f['form'] == 'B') 'formB',
    };
    _html = r['html'].toString();
    _shown = decorateContract(_html);
    _minBreak = (r['minBreakMinutes'] as num?)?.toInt() ?? 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sheet.dispose();
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _contract() {
    final c = {for (final k in _contractKeys) if (_f[k] != null) k: _f[k]};
    if (c['wageUnit'] == '시간') c.remove('wageAmount'); // 시급은 제안 칸 값이 맞다
    return c;
  }

  void _changed() {
    _edited = true;
    _timer?.cancel();
    _timer = Timer(widget.debounce, _reload);
    setState(() {});
  }

  Future<void> _reload() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final r = await widget.fetch(_contract());
      if (!mounted || seq != _seq) return;
      setState(() {
        final before = _html;
        _html = r['html'].toString();
        _shown = decorateContract(_html, before: before);
        _info = {..._info, ...((r['fields'] as Map?)?.cast<String, dynamic>() ?? const {})};
        _minBreak = (r['minBreakMinutes'] as num?)?.toInt() ?? _minBreak;
        _problems = const [];
        _loading = false;
      });
    } on ContractProblems catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _problems = e.problems.isEmpty ? [e.message] : e.problems;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _problems = [e.toString().replaceFirst('Exception: ', '')];
        _loading = false;
      });
    }
  }

  String? _errAt(String key) {
    for (final p in _problems) {
      for (final e in _problemKey.entries) {
        if (e.value == key && p.contains(e.key)) return p;
      }
    }
    return null;
  }

  List<String> get _loose => [
        for (final p in _problems)
          if (!_problemKey.keys.any(p.contains)) p,
      ];

  /// 꼭 들어가는 8칸 중 채워진 수: 기간·근무일, 시간·휴게, 장소, 업무, 임금, 지급일, 지급방법, 주휴일
  int get _filled {
    String s(String k) => '${_f[k] ?? ''}'.trim();
    final isHourly = (_f['wageUnit'] ?? '시간') == '시간';
    return [
      ((_info['workDates'] as List?)?.isNotEmpty ?? false) || (_f['form'] == 'B' && ((_f['weekdays'] as List?)?.isNotEmpty ?? false)),
      _f['breakMinutes'] != null && '${_info['startTime'] ?? ''}'.isNotEmpty,
      s('place').isNotEmpty,
      s('duty').length >= 2,
      isHourly ? ((_info['hourlyWage'] as num?) ?? 0) > 0 : ((_f['wageAmount'] as num?) ?? 0) > 0,
      s('payDay').isNotEmpty,
      s('payMethod').isNotEmpty,
      s('weeklyHoliday').isNotEmpty,
    ].where((x) => x).length;
  }

  // ── 칸 만들기 ──
  Widget _err(String key) {
    final e = _errAt(key);
    return e == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(e, style: AppTextStyles.caption.copyWith(color: AppColors.error)),
          );
  }

  /// 칸 이름 + 오른쪽 회색 출처('공고에서' 등)
  Widget _label(String t, {String? src}) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Row(children: [
          Expanded(child: Text(t, style: const TextStyle(fontSize: AppFontSize.body2, fontWeight: FontWeight.w600, color: AppColors.textSecondary))),
          if (src != null) Text(src, style: AppTextStyles.caption),
        ]),
      );

  Widget _group(String t) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Text(t, style: AppTextStyles.h3),
      );

  InputDecoration _deco(String hint, {String? suffix, bool error = false}) => InputDecoration(
        hintText: hint,
        suffixText: suffix,
        filled: true,
        fillColor: AppColors.bgMuted,
        isDense: true,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: error ? const BorderSide(color: AppColors.error) : BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: error ? const BorderSide(color: AppColors.error) : BorderSide.none,
        ),
      );

  /// 글자·숫자 칸. [number]면 정수로 저장(비우면 지움)
  Widget _text(String key, String label, {String hint = '', bool number = false, int? max, int lines = 1, String? suffix, String? src}) {
    final c = _ctl.putIfAbsent(key, () => TextEditingController(text: '${_f[key] ?? ''}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (label.isNotEmpty) _label(label, src: src) else const SizedBox(height: 4),
      TextField(
        key: ValueKey('f-$key'),
        controller: c,
        maxLength: max,
        minLines: lines,
        maxLines: lines,
        keyboardType: number ? TextInputType.number : null,
        decoration: _deco(hint, suffix: suffix, error: _errAt(key) != null),
        onChanged: (v) {
          if (number) {
            final n = int.tryParse(v.replaceAll(',', ''));
            n == null ? _f.remove(key) : _f[key] = n;
          } else {
            _f[key] = v;
          }
          _changed();
        },
      ),
      _err(key),
    ]);
  }

  Widget _readonly(String t) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Text(t, style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary)),
      );

  Widget _choices(List<String> opts, String? value, ValueChanged<String> on, {List<String>? labels}) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < opts.length; i++)
            ChoiceChip(
              label: Text(labels?[i] ?? opts[i]),
              selected: opts[i] == value,
              showCheckmark: false,
              onSelected: (_) => on(opts[i]),
            ),
        ],
      );

  Widget _insurance(String key, String label) => CheckboxListTile(
        key: ValueKey('ins-$key'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
        value: (_f['insurance'] as Map)[key] == true,
        onChanged: (v) {
          (_f['insurance'] as Map)[key] = v == true;
          _changed();
        },
      );

  Widget _extraRows() {
    final rows = _f['extras'] as List;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(
              flex: 5,
              child: TextFormField(
                key: ValueKey('x$i-name-${rows.length}'),
                initialValue: '${(rows[i] as Map)['name'] ?? ''}',
                maxLength: 20,
                decoration: _deco('항목(식대 등)'),
                onChanged: (v) {
                  (rows[i] as Map)['name'] = v;
                  _changed();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: TextFormField(
                key: ValueKey('x$i-amt-${rows.length}'),
                initialValue: '${(rows[i] as Map)['amount'] ?? ''}',
                keyboardType: TextInputType.number,
                decoration: _deco('금액', suffix: '원'),
                onChanged: (v) {
                  (rows[i] as Map)['amount'] = int.tryParse(v.replaceAll(',', '')) ?? 0;
                  _changed();
                },
              ),
            ),
            IconButton(
              tooltip: '줄 빼기',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () {
                rows.removeAt(i);
                _changed();
              },
            ),
          ]),
        ),
      if (rows.length < 5)
        TextButton.icon(
          onPressed: () {
            rows.add({'name': '', 'amount': 0});
            _changed();
          },
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('줄 추가'),
        )
      else
        const Text('수당은 5줄까지 적을 수 있어요.', style: AppTextStyles.caption),
    ]);
  }

  // ── 선택 추가 ──
  /// 칩을 누르면 칸이 열리고, 다시 누르거나 [빼기]를 누르면 기본값으로 돌아간다
  void _toggleOpt(String k) {
    final on = !_opts.contains(k);
    on ? _opts.add(k) : _opts.remove(k);
    if (!on) {
      switch (k) {
        case 'bonus':
          _f['bonus'] = 0;
          _ctl.remove('bonus')?.dispose();
        case 'extras':
          _f['extras'] = [];
        case 'ins':
          _f['insurance'] = {..._insDefault};
        case 'extra':
          _f['extra'] = '';
          _ctl.remove('extra')?.dispose();
        case 'formB':
          _f['form'] = 'A';
      }
    } else {
      switch (k) {
        case 'extras':
          if ((_f['extras'] as List).isEmpty) (_f['extras'] as List).add({'name': '', 'amount': 0});
        case 'formB':
          _f['form'] = 'B';
      }
    }
    _changed();
  }

  Widget _optBox(String k, String title, List<Widget> body) => Container(
        key: ValueKey('opt-$k'),
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.only(top: 4),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderSub))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Text(title, style: AppTextStyles.h3)),
              TextButton(key: ValueKey('rm-$k'), onPressed: () => _toggleOpt(k), child: const Text('빼기')),
            ]),
          ),
          ...body,
        ]),
      );

  // ── 사업자등록증 ──
  Future<void> _rescan() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(c).padding.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('사업자등록증 사진', style: AppTextStyles.h2),
          const SizedBox(height: 4),
          const Text('사진을 올리면 AI가 읽어서 사업주 칸을 채워요.', style: AppTextStyles.body2),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(c, ImageSource.camera), child: const Text('사진 찍기'))),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: OutlinedButton(onPressed: () => Navigator.pop(c, ImageSource.gallery), child: const Text('앨범에서 고르기'))),
        ]),
      ),
    );
    if (src == null || !mounted) return;
    setState(() => _scanning = true);
    final m = ScaffoldMessenger.of(context);
    try {
      final d = await (widget.scan ?? _scanPhoto)(src);
      if (!mounted) return;
      setState(() {
        if (d['bizName'] != null) _f['bizName'] = d['bizName'].toString();
        if (d['repName'] != null) _f['repName'] = d['repName'].toString();
        if (d['bizNumber'] != null) _bizNumber = d['bizNumber'].toString();
        _ctl.remove('bizName')?.dispose();
        _ctl.remove('repName')?.dispose();
      });
      _changed();
      m.showSnackBar(const SnackBar(content: Text('사업자등록증에서 다시 채웠어요')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // 기존 `POST /api/contracts/profile/scan` (제안 시트의 사업자등록증 읽기와 같은 API)
  static Future<Map<String, dynamic>> _scanPhoto(ImageSource source) async {
    final x = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2000);
    if (x == null) throw Exception('사진을 고르지 않았어요');
    return ContractService.scanCertificate(imageBase64: base64Encode(await x.readAsBytes()), mime: 'image/jpeg');
  }

  Widget _bizCard() {
    String s(String k) => '${_f[k] ?? ''}';
    Widget row(String k, String v, {bool small = false}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 72, child: Text(k, style: (small ? AppTextStyles.caption : AppTextStyles.body2).copyWith(color: small ? AppColors.textTertiary : AppColors.textSecondary))),
            Expanded(child: Text(v, style: (small ? AppTextStyles.caption : AppTextStyles.body2).copyWith(color: small ? AppColors.textTertiary : AppColors.textPrimary))),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('사업주', style: TextStyle(fontSize: AppFontSize.button, fontWeight: FontWeight.w700, color: AppColors.textPrimary))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(AppRadius.xs)),
            child: const Text('사업자등록증에서 채웠어요', style: TextStyle(fontSize: AppFontSize.meta, fontWeight: FontWeight.w600, color: AppColors.badgeSameDay)),
          ),
        ]),
        const SizedBox(height: 4),
        row('상호', s('bizName')),
        row('대표자', s('repName')),
        if (_bizNumber != null && _bizNumber!.isNotEmpty) row('사업자번호', _bizNumber!, small: true),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton(onPressed: _scanning ? null : _rescan, child: _scanning ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('다시 찍기')),
          ),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: () => setState(() => _bizEdit = !_bizEdit), child: Text(_bizEdit ? '접기' : '직접 고치기'))),
        ]),
        if (_bizEdit) ...[
          _text('bizName', '상호'),
          _text('repName', '대표자'),
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('여기서 고친 값은 이 계약서에만 써요.', style: AppTextStyles.caption)),
        ],
      ]),
    );
  }

  // ── 시트 내용: 사업자등록증 → 근로자 안내 → 꼭 들어가는 칸 → 선택 추가 ──
  String _md(String d) {
    final t = DateTime.tryParse(d);
    return t == null ? d : '${t.month}/${t.day}(${'월화수목금토일'[t.weekday - 1]})';
  }

  String _hm(Object? t) => '$t'.length >= 5 ? '$t'.substring(0, 5) : '$t';

  List<Widget> _formItems() {
    final b = _f['form'] == 'B';
    final unit = '${_f['wageUnit'] ?? '시간'}';
    final wd = ((_f['weekdays'] as List?) ?? const []).cast<String>();
    final dates = ((_info['workDates'] as List?) ?? const []).map((e) => '$e').toList();
    final short = _info['shortWeek'] == true;
    final ins = _f['insurance'] as Map;
    final insNames = [
      for (final e in const {'employment': '고용', 'accident': '산재', 'pension': '국민연금', 'health': '건강'}.entries)
        if (ins[e.key] == true) e.value,
    ];
    return [
      for (final p in _loose)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(p, style: AppTextStyles.body2.copyWith(color: AppColors.error))),
      _bizCard(),
      Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: const Text('알바생이 서명할 때 휴대폰 본인인증으로 이름이 자동으로 들어가요', style: AppTextStyles.body2),
      ),
      _group('꼭 들어가는 내용'),
      if (b) ...[
        _label('근무 요일', src: '고정 직원 양식'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in _days)
            FilterChip(
              key: ValueKey('wd-$d'),
              label: Text(d),
              selected: wd.contains(d),
              showCheckmark: false,
              onSelected: (on) {
                _f['weekdays'] = [for (final x in _days) if (x == d ? on : wd.contains(x)) x];
                _changed();
              },
            ),
        ]),
        _err('weekdays'),
        if (dates.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${_md(dates.first)}부터 일해요', style: AppTextStyles.caption)),
      ] else ...[
        _label('근무 기간·근무일', src: '근무 제안에서'),
        _readonly(dates.map(_md).join(', ')),
      ],
      _label('근무 시간', src: '근무 제안에서'),
      _readonly('${_hm(_info['startTime'])} ~ ${_hm(_info['endTime'])}'),
      _text('breakMinutes', '휴게시간', number: true, suffix: '분', src: '법정 최소 $_minBreak분으로 채움'),
      _text('place', '근무 장소', max: 100, src: '공고에서'),
      _text('duty', '업무 내용', max: 100, src: '공고에서'),
      _label('임금', src: '근무 제안에서'),
      _choices(['시간', '일', '월'], unit, (v) {
        _f['wageUnit'] = v;
        _changed();
      }, labels: const ['시간급', '일급', '월급']),
      const SizedBox(height: 8),
      if (unit == '시간')
        _readonly('시급 ${_won(_info['hourlyWage'])}원 (시급은 맨 처음 화면에서 고쳐요)')
      else
        _text('wageAmount', '', number: true, suffix: '원'),
      _err('wageAmount'),
      _text('payDay', '임금 지급일', hint: '직접 적거나 아래에서 골라요', max: 50, src: '공고에서'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final s in ['근무 다음 날', '매주 금요일', '매월 10일'])
          ActionChip(
            label: Text(s),
            onPressed: () {
              _f['payDay'] = s;
              _ctl['payDay']?.text = s;
              _changed();
            },
          ),
      ]),
      _label('지급 방법', src: '지난 계약에서'),
      _choices(['direct', 'bank'], '${_f['payMethod'] ?? 'bank'}', (v) {
        _f['payMethod'] = v;
        _changed();
      }, labels: const ['직접 지급', '통장 입금']),
      _label('주휴일', src: short ? '주 15시간 미만이라 해당 없음' : '골라 주세요'),
      _choices([..._days, '해당 없음'], '${_f['weeklyHoliday'] ?? ''}', (v) {
        _f['weeklyHoliday'] = v;
        _changed();
      }),
      _err('weeklyHoliday'),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('사회보험: ${insNames.isEmpty ? '없음' : insNames.join('·')}${_opts.contains('ins') ? '' : ' (기본)'}', style: AppTextStyles.caption),
      ),
      _group('선택 추가'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in _optList)
          ChoiceChip(
            key: ValueKey('chip-${o[0]}'),
            label: Text('${_opts.contains(o[0]) ? '✓ ' : '+ '}${o[1]}'),
            selected: _opts.contains(o[0]),
            showCheckmark: false,
            onSelected: (_) => _toggleOpt(o[0]),
          ),
      ]),
      if (_opts.contains('bonus')) _optBox('bonus', '상여금 있음', [_text('bonus', '상여금 금액', number: true, suffix: '원')]),
      if (_opts.contains('extras')) _optBox('extras', '수당(기타급여)', [const SizedBox(height: 8), _extraRows()]),
      if (_opts.contains('ins'))
        _optBox('ins', '사회보험', [
          _insurance('employment', '고용보험'),
          _insurance('accident', '산재보험'),
          _insurance('pension', '국민연금'),
          _insurance('health', '건강보험'),
        ]),
      if (_opts.contains('extra')) _optBox('extra', '기타 문구', [_text('extra', '', max: 200, lines: 3, hint: '더 적을 말 (200자까지)')]),
      if (_opts.contains('formB'))
        _optBox('formB', '고정 직원 양식', [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text("'기간의 정함이 없는' 표준근로계약서로 바꿨어요. 위에서 근무 요일을 골라 주세요.", style: AppTextStyles.caption),
          ),
        ]),
      const SizedBox(height: 18),
      OutlinedButton(onPressed: () => _snapTo(0), child: const Text('다 고쳤어요 · 시트 내리기')),
    ];
  }

  String _won(Object? n) {
    final s = '${(n as num?)?.toInt() ?? 0}';
    return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  }

  // ── 끌어 올리는 시트: 접힘 · 반(55%) · 전체(92%) ──
  double get _collapsed => ((_headH + _bottomH + MediaQuery.of(context).padding.bottom) / _bodyH).clamp(0.05, 0.4);
  List<double> get _snaps => [_collapsed, _halfSize, _fullSize];

  int _nearest() {
    final s = _snaps, now = _sheet.size;
    var best = 0;
    for (var i = 1; i < s.length; i++) {
      if ((s[i] - now).abs() < (s[best] - now).abs()) best = i;
    }
    return best;
  }

  void _snapTo(int i) {
    if (!_sheet.isAttached) return;
    _snapAt = i;
    _sheet.animateTo(_snaps[i], duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  // 손잡이를 끌면 따라오고, 놓으면 가까운 단계, 빠르게 튕기면 한 단계, 누르기만 하면 접힘↔반
  void _dragUpdate(DragUpdateDetails d) {
    if (!_sheet.isAttached) return;
    _sheet.jumpTo((_sheet.size - d.delta.dy / _bodyH).clamp(_collapsed, _fullSize));
  }

  void _dragEnd(DragEndDetails d) {
    if (!_sheet.isAttached) return;
    final v = d.primaryVelocity ?? 0; // px/s, 아래로 +
    final i = v.abs() > 500 ? (_snapAt + (v < 0 ? 1 : -1)).clamp(0, 2) : _nearest();
    _snapTo(i);
  }

  Widget _head() {
    final bad = _problems.isNotEmpty;
    return GestureDetector(
      key: const ValueKey('sheet-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _snapTo(_nearest() == 0 ? 1 : 0),
      onVerticalDragStart: (_) => _snapAt = _nearest(),
      onVerticalDragUpdate: _dragUpdate,
      onVerticalDragEnd: _dragEnd,
      child: SizedBox(
        height: _headH,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0xFFD1D5DB), borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: '계약서 칸 고치기 · '),
                TextSpan(
                  text: bad ? _problems.first : '필수 $_filled칸 채워짐',
                  style: TextStyle(fontWeight: FontWeight.w500, color: bad ? AppColors.error : AppColors.badgeSameDay),
                ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppFontSize.body1, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _sheetBody(ScrollController sc) => Material(
        color: Colors.white,
        elevation: 6,
        shadowColor: Colors.black38,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          _head(),
          Expanded(
            child: DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderSub))),
              child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: _formItems()),
            ),
          ),
          Container(
            height: _bottomH + MediaQuery.of(context).padding.bottom,
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _problems.isNotEmpty ? null : () => Navigator.pop(context, _edited ? _contract() : <String, dynamic>{}),
                child: const Text('이대로 할게요'),
              ),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: const Text('계약서 미리보기')),
      body: LayoutBuilder(builder: (context, box) {
        _bodyH = box.maxHeight;
        final min = _collapsed;
        return Stack(children: [
          Positioned.fill(
            child: widget.htmlView?.call(_shown) ??
                InAppWebView(key: ValueKey(_shown.hashCode), initialData: InAppWebViewInitialData(data: _shown, mimeType: 'text/html', encoding: 'utf-8')),
          ),
          if (_loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
          Positioned.fill(
            child: DraggableScrollableSheet(
              controller: _sheet,
              initialChildSize: min,
              minChildSize: min,
              maxChildSize: _fullSize,
              snap: true,
              snapSizes: [_halfSize],
              builder: (_, sc) => _sheetBody(sc),
            ),
          ),
        ]);
      }),
    );
  }
}
