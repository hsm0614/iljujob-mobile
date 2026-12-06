import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../config/app_theme.dart';
import '../../data/services/contract_service.dart' show ContractProblems;

/// 서버 `contract` 로 보내는 칸 (날짜·시간·시급은 제안 칸에서 고치므로 없다)
const _contractKeys = [
  'form', 'place', 'duty', 'breakMinutes', 'daysText', 'weekdays', 'weeklyHoliday', 'extra',
  'wageUnit', 'wageAmount', 'bonus', 'extras', 'payDay', 'payMethod', 'insurance',
  'bizName', 'repName', 'bizAddress', 'phone',
];

// 서버 problems 문장 → 칸. 못 찾으면 맨 위에 보인다
const _problemKey = {
  '휴게': 'breakMinutes', '업무': 'duty', '최저임금': 'wageAmount', '장소': 'place', '사업장': 'bizName',
  '요일': 'weekdays', '주휴일': 'weeklyHoliday', '기타 문구': 'extra',
};

/// 사장님: 보내기 전 계약서 미리보기. 계약서 화면이 먼저 보이고 [칸 고치기]를 누르면 칸이 펼쳐진다.
/// 칸을 바꾸면 잠깐 뒤 [fetch]로 다시 만든다. 닫을 때 고친 `contract` 값을 돌려준다(그냥 뒤로 가면 null)
class ContractPreviewScreen extends StatefulWidget {
  final Map<String, dynamic> initial; // 첫 미리보기 응답
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> contract) fetch;
  final Widget Function(String html)? htmlView; // 테스트용
  final Duration debounce;
  const ContractPreviewScreen({
    super.key,
    required this.initial,
    required this.fetch,
    this.htmlView,
    this.debounce = const Duration(milliseconds: 700),
  });

  @override
  State<ContractPreviewScreen> createState() => _ContractPreviewScreenState();
}

class _ContractPreviewScreenState extends State<ContractPreviewScreen> {
  late Map<String, dynamic> _f;
  late String _html;
  int _minBreak = 0;
  bool _open = false;
  bool _loading = false;
  bool _edited = false;
  late bool _bonusOn;
  List<String> _problems = const [];
  Timer? _timer;
  int _seq = 0;
  final _ctl = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _f = {for (final k in _contractKeys) if ((r['fields'] as Map?)?[k] != null) k: (r['fields'] as Map)[k]};
    _f['insurance'] = {...?((_f['insurance']) as Map?)?.cast<String, dynamic>()};
    _f['extras'] = [for (final e in (_f['extras'] as List? ?? const [])) {...(e as Map).cast<String, dynamic>()}];
    _bonusOn = ((_f['bonus'] as num?) ?? 0) > 0;
    _html = r['html'].toString();
    _minBreak = (r['minBreakMinutes'] as num?)?.toInt() ?? 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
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
        _html = r['html'].toString();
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

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(t, style: const TextStyle(fontSize: AppFontSize.body2, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
      );

  Widget _group(String t) => Padding(
        padding: const EdgeInsets.only(top: 20),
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
  Widget _text(String key, String label, {String hint = '', bool number = false, int? max, int lines = 1, String? suffix}) {
    final c = _ctl.putIfAbsent(key, () => TextEditingController(text: '${_f[key] ?? ''}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label(label),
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
          label: const Text('기타급여 줄 추가'),
        ),
    ]);
  }

  Widget _form() {
    final b = _f['form'] == 'B';
    final unit = '${_f['wageUnit'] ?? '시간'}';
    const days = ['월', '화', '수', '목', '금', '토', '일'];
    final wd = ((_f['weekdays'] as List?) ?? const []).cast<String>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      children: [
        for (final p in _loose)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(p, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ),
        _group('양식'),
        const SizedBox(height: 8),
        _choices(['A', 'B'], '${_f['form'] ?? 'A'}', (v) {
          _f['form'] = v;
          _changed();
        }, labels: const ['기간 정함 있음(하루·며칠)', '기간 정함 없음(고정 직원)']),
        _group('근무'),
        _text('place', '근무 장소', max: 100),
        _text('duty', '업무 내용', max: 100),
        _text('breakMinutes', '휴게시간 (법정 최소 $_minBreak분)', number: true, suffix: '분'),
        if (b) ...[
          _label('근무 요일'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in days)
              FilterChip(
                key: ValueKey('wd-$d'),
                label: Text(d),
                selected: wd.contains(d),
                showCheckmark: false,
                onSelected: (on) {
                  _f['weekdays'] = [for (final x in days) if (x == d ? on : wd.contains(x)) x];
                  _changed();
                },
              ),
          ]),
          _err('weekdays'),
        ] else
          _text('daysText', '근무일 (비우면 날짜 목록)', hint: '예: 매주 토·일', max: 50),
        _label('주휴일'),
        _choices([...days, '해당 없음'], '${_f['weeklyHoliday'] ?? ''}', (v) {
          _f['weeklyHoliday'] = v;
          _changed();
        }),
        _err('weeklyHoliday'),
        _group('임금'),
        _label('종류'),
        _choices(['시간', '일', '월'], unit, (v) {
          _f['wageUnit'] = v;
          _changed();
        }, labels: const ['시간급', '일급', '월급']),
        if (unit == '시간')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('시급은 맨 처음 화면의 시급 칸에서 고쳐요.', style: AppTextStyles.caption),
          )
        else
          _text('wageAmount', unit == '일' ? '일급' : '월급', number: true, suffix: '원'),
        _err('wageAmount'),
        _label('상여금'),
        _choices(['없음', '있음'], _bonusOn ? '있음' : '없음', (v) {
          _bonusOn = v == '있음';
          if (!_bonusOn) {
            _f['bonus'] = 0;
            _ctl.remove('bonus')?.dispose();
          }
          _changed();
        }),
        if (_bonusOn) _text('bonus', '상여금 금액', number: true, suffix: '원'),
        _label('기타급여'),
        _extraRows(),
        _text('payDay', '임금 지급일', hint: '직접 적거나 아래에서 골라요', max: 50),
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
        _label('지급 방법'),
        _choices(['direct', 'bank'], '${_f['payMethod'] ?? 'bank'}', (v) {
          _f['payMethod'] = v;
          _changed();
        }, labels: const ['직접 지급', '통장 입금']),
        _group('사회보험'),
        _insurance('employment', '고용보험'),
        _insurance('accident', '산재보험'),
        _insurance('pension', '국민연금'),
        _insurance('health', '건강보험'),
        _group('사업주'),
        _text('bizName', '상호'),
        _text('repName', '대표자'),
        _text('bizAddress', '주소'),
        _text('phone', '전화', hint: '010-0000-0000'),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('여기서 고친 값은 이 계약서에만 써요.', style: AppTextStyles.caption),
        ),
        _group('기타 문구'),
        _text('extra', '더 적을 말 (선택)', max: 200, lines: 3),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: () => setState(() => _open = false), child: const Text('다 고쳤어요')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white, // 칸 바탕(회색)이 보이게
      appBar: AppBar(title: const Text('계약서 미리보기')),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          flex: 2,
          child: widget.htmlView?.call(_html) ??
              InAppWebView(key: ValueKey(_html.hashCode), initialData: InAppWebViewInitialData(data: _html, mimeType: 'text/html', encoding: 'utf-8')),
        ),
        if (_open) Expanded(flex: 3, child: _form()),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!_open && _problems.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_problems.first, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
              ),
            Row(children: [
              if (!_open)
                Expanded(child: OutlinedButton(onPressed: () => setState(() => _open = true), child: const Text('칸 고치기'))),
              if (!_open) const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: _problems.isNotEmpty ? null : () => Navigator.pop(context, _edited ? _contract() : <String, dynamic>{}),
                  child: const Text('이대로 할게요'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
