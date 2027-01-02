import 'dart:convert';
import 'dart:io';
import 'package:iljujob/data/models/job.dart' show PostingDays;
import 'post_job_parts.dart' show busiestWeek;
import 'package:iljujob/utils/condition_guard.dart' show minWageOn;
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/post_check_sheet.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kpostal/kpostal.dart';
import 'package:intl/intl.dart';

import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/config/job_categories.dart';
import 'package:iljujob/widget/picker_sheets.dart';
import '../../../widget/app_motion.dart';

/// ------------------------------------------------------------
/// Time helpers (UTC/KST-safe, self-contained for this screen)
/// ------------------------------------------------------------
class _Tx {
  static final _ymd = DateFormat('yyyy-MM-dd');

  /// UTC -> KST
  static DateTime? toKst(DateTime? utc) =>
      utc?.toUtc().add(const Duration(hours: 9));

  /// UTC -> yyyy-MM-dd(KST 기준)
  static String utcToKstYmd(DateTime? utc) {
    final k = toKst(utc);
    return (k == null) ? '' : _ymd.format(k);
  }

  /// UI 표기
  static String formatKstDate(DateTime? utc) {
    final k = toKst(utc);
    if (k == null) return '';
    const wd = ['월', '화', '수', '목', '금', '토', '일'];
    return '${k.month}월 ${k.day}일(${wd[k.weekday - 1]})';
  }

  /// TimeOfDay <-> "HH:mm"
  static String fmtHmOf(TimeOfDay? t) =>
      t == null
          ? ''
          : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static TimeOfDay? parseHm(String? s) {
    if (s == null || s.isEmpty) return null;
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!);
    final n = int.tryParse(m.group(2)!);
    if (h == null || n == null) return null;
    return TimeOfDay(hour: h, minute: n);
  }
}

/// ------------------------------------------------------------
/// Screen
/// ------------------------------------------------------------
class EditJobScreen extends StatefulWidget {
  const EditJobScreen({super.key});

  @override
  State<EditJobScreen> createState() => _EditJobScreenState();
}

class _EditJobScreenState extends State<EditJobScreen> {
  // ===== Brand =====
  int get minWagePerHour => minWageOn(_postingDays?.days.last ?? _Tx.toKst(startDateUtc)); // 근무일 기준(1월 근무면 2027 값)

  final _formKey = GlobalKey<FormState>();
  final _scroll = ScrollController();

  // Controllers
  final _title = TextEditingController();
  final _pay = TextEditingController();
  final _desc = TextEditingController();
  final _location = TextEditingController();

  // Field Keys (스크롤 에러 이동용)
  final _titleKey = GlobalKey();
  final _locationKey = GlobalKey();
  final _payKey = GlobalKey();
  final _scheduleKey = GlobalKey();
  final _timeKey = GlobalKey();

  // State
  String jobId = '';
  bool isLoading = true;

  String category = '제조';
  String payType = '일급';
  String location = '';
  // 주소를 바꿔도 좌표를 안 보내면 서버가 옛 좌표를 그대로 둔다(jobController.updateJob
  // 은 lat/lng 가 올 때만 갱신한다) → 공고가 예전 위치 기준으로 검색된다.
  double? _pickedLat, _pickedLng;

  // Short-term (date-only) vs weekdays
  bool isShortTerm = true;
  final List<String> weekdays = const ['월', '화', '수', '목', '금', '토', '일'];
  List<String> selectedWeekdays = [];

  // Date-only semantics (KST midnight stored in UTC)
  PostingDays? _postingDays;
  DateTime? startDateUtc;
  DateTime? endDateUtc;

  // Time of day (HH:mm)
  TimeOfDay? startTime;
  bool _timeNegotiable = false;
  TimeOfDay? endTime;

  // Images
  List<File> newImages = [];
  List<String> existingImageUrls = [];
  final Set<String> _toDeleteUrls = {};

  // Pay warning
  String? _payWarning;

  // Formatters
  final _moneyFmt = NumberFormat('#,###');

  @override
  void dispose() {
    _scroll.dispose();
    _title.dispose();
    _pay.dispose();
    _desc.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      // '일정 고치기'로 오면 {'id', 'focus': 'schedule'} — 근무 기간으로 바로 내린다(12-14, 맨 위에서 열려 스크롤해야 했다)
      final a = args is Map ? args : {'id': args};
      jobId = '${a['id']}';
      await _load();
      // 지원 0명 '시간·급여 고치기'는 {'focus': 'time'} — 근무 시간 칸(바로 아래 급여)으로
      final key = switch (a['focus']) { 'schedule' => _scheduleKey, 'time' => _timeKey, _ => null };
      if (key != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToKey(key));
      }
    });
  }

  // ===================== Load =====================
  Future<void> _load() async {
    try {
      final job = await JobService.fetchJobById(jobId);
      if (!mounted) return;

      setState(() {
        _title.text = job.title.toString();
        _desc.text = (job.description ?? '').toString();

        category = job.category.toString();
        payType = job.payType.toString();
        _pay.text = isNegotiablePayType(payType) ? '' : job.pay.toString();

        location = job.location.toString();
        _location.text = location;

        // Short-term vs weekdays (weekdays field can be String or null)
        final wdRaw = (job.weekdays ?? '').toString();
        // 공고 종류는 job_type으로 — 요일 유무로 정하면 단기인데 요일도 있는 공고(실데이터 6건)가
        // 요일 모드로 열려, 저장하면 날짜가 지워지고 장기 공고로 바뀌었다
        isShortTerm = job.jobType != 'long';
        selectedWeekdays =
            wdRaw
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();

        // Date-only (server sent UTC representing KST 00:00)
        _postingDays = job.postingDays;
        startDateUtc = job.startDate;
        endDateUtc = job.endDate;

        // Times (HH:mm strings)
        startTime = _Tx.parseHm(job.startTime);
        endTime = _Tx.parseHm(job.endTime);
        _timeNegotiable = job.isTimeNegotiable;

        existingImageUrls = job.imageUrls;
        isLoading = false;
      });

      _formatPayInput();
      _validatePay();
    } catch (e) {
      debugPrint('job load failed: $e');
      if (mounted) Navigator.pop(context);
    }
  }

  // ===================== Images =====================
  Future<void> _pickImages() async {
    final List<XFile> pickedList;
    try {
      pickedList = await ImagePicker().pickMultiImage(
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
    } catch (e) {
      debugPrint('image pick failed: $e');
      if (mounted) _showError('사진을 불러오지 못했어요.\n설정에서 사진 접근을 허용했는지 확인해 주세요.');
      return;
    }
    if (!mounted || pickedList.isEmpty) return;
    // 올라가 있는 사진까지 합쳐서 10장까지
    final room = 10 - existingImageUrls.length;
    setState(() {
      newImages.addAll(pickedList.map((x) => File(x.path)));
      if (newImages.length > room) newImages = newImages.sublist(0, room < 0 ? 0 : room);
    });
    if (existingImageUrls.length + pickedList.length > 10 && mounted) {
      _showError('사진은 10장까지 올릴 수 있어요.');
    }
  }

  // ===================== Date Helpers (PostJob 스타일) =====================
  DateTime get _today0 {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime _d0(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _clampDate(DateTime d, DateTime min, DateTime max) {
    if (d.isBefore(min)) return min;
    if (d.isAfter(max)) return max;
    return d;
  }

  // 공용 시트 사용. 이전엔 이 화면만의 복붙본이었고, 게다가 색 의미가
  // 등록 화면과 반대였다 (파란 원 = 오늘 / 검정 원 = 선택).
  Future<void> _showDatePickerBottomSheet({
    required DateTime? initialDateKst,
    DateTime? minDateKst,
    DateTime? maxDateKst,
    required void Function(DateTime pickedKst0) onSelected,
  }) async {
    final first = _d0(minDateKst ?? _today0);
    final last = _d0(maxDateKst ?? _today0.add(const Duration(days: 365)));
    final picked = await pickDateSheet(
      context,
      title: '날짜 선택',
      initial: _clampDate(_d0(initialDateKst ?? _today0), first, last),
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) onSelected(_d0(picked));
  }

  void _openStartDatePicker() {
    final min = _today0;
    final max = _today0.add(const Duration(days: 365));
    final currentKst = _Tx.toKst(startDateUtc) ?? _today0;

    _showDatePickerBottomSheet(
      initialDateKst: currentKst,
      minDateKst: min,
      maxDateKst: max,
      onSelected: (pickedKst0) {
        // KST 00:00 의미 -> UTC로 저장(9시간 빼기)
        final utc = DateTime.utc(
          pickedKst0.year,
          pickedKst0.month,
          pickedKst0.day,
        ).subtract(const Duration(hours: 9));
        setState(() {
          startDateUtc = utc;
          if (endDateUtc != null && startDateUtc!.isAfter(endDateUtc!)) {
            endDateUtc = startDateUtc;
          }
        });
        _validatePay();
      },
    );
  }

  void _openEndDatePicker() {
    final minBase = _today0;
    DateTime min = minBase;
    if (startDateUtc != null) {
      final sKst = _Tx.toKst(startDateUtc)!;
      if (_d0(sKst).isAfter(min)) min = _d0(sKst);
    }
    final max = _today0.add(const Duration(days: 365));
    final currentKst = _Tx.toKst(endDateUtc) ?? min;

    _showDatePickerBottomSheet(
      initialDateKst: currentKst,
      minDateKst: min,
      maxDateKst: max,
      onSelected: (pickedKst0) {
        final utc = DateTime.utc(
          pickedKst0.year,
          pickedKst0.month,
          pickedKst0.day,
        ).subtract(const Duration(hours: 9));
        setState(() => endDateUtc = utc);
        _validatePay();
      },
    );
  }

  // ===================== Time Range (iOS/Android 통일: 휠 바텀시트) =====================
  void _openTimePicker() {
    _showTimeRangePickerBottomSheet();
  }

  Future<void> _showTimeRangePickerBottomSheet() async {
    final start = startTime ?? const TimeOfDay(hour: 9, minute: 0);
    final r = await pickTimeRangeSheet(
      context,
      start: start,
      end: endTime ?? start.replacing(hour: (start.hour + 1) % 24),
    );
    if (r == null || !mounted) return;
    setState(() {
      startTime = r.$1;
      endTime = r.$2;
    });
    _validatePay();
  }

  // ===================== Pay utils =====================
  void _formatPayInput() {
    final raw = _pay.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (raw.isEmpty) return;
    final v = int.tryParse(raw) ?? 0;
    final formatted = _moneyFmt.format(v);
    if (_pay.text != formatted) {
      _pay.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
  }

  int _toMin(TimeOfDay t) => t.hour * 60 + t.minute;

  int _durationMinutesAcrossMidnight(TimeOfDay s, TimeOfDay e) {
    final sm = _toMin(s), em = _toMin(e);
    var d = em - sm;
    if (d <= 0) d += 24 * 60;
    return d;
  }

  int _shortTermDayCountKst(DateTime utcStart0, DateTime utcEnd0) {
    final s = _d0(_Tx.toKst(utcStart0)!);
    final e = _d0(_Tx.toKst(utcEnd0)!);
    return e.difference(s).inDays + 1;
  }

  void _validatePay() {
    if (isNegotiablePayType(payType)) {
      setState(() => _payWarning = null);
      return;
    }
    final raw = _pay.text.replaceAll(RegExp(r'[^0-9]'), '');
    final payVal = raw.isEmpty ? 0 : (int.tryParse(raw) ?? 0);

    if (payVal <= 0) {
      setState(() => _payWarning = null);
      return;
    }

    // 시급·월급은 근무시간과 무관하게 바로 검증된다 (등록 화면과 동일 산식).
    if (payType == '시급') {
      setState(
        () =>
            _payWarning =
                payVal >= minWagePerHour
                    ? null
                    : '최저시급 미달 · 최소 ${_moneyFmt.format(minWagePerHour)}원 이상',
      );
      return;
    }
    if (payType == '월급') {
      final minMonthly = minWagePerHour * 209;
      setState(
        () =>
            _payWarning =
                payVal >= minMonthly
                    ? null
                    : '최저임금 미달 · 최소 ${_moneyFmt.format(minMonthly)}원 이상',
      );
      return;
    }

    if (startTime == null || endTime == null) {
      setState(() => _payWarning = null);
      return;
    }

    final mins = _durationMinutesAcrossMidnight(startTime!, endTime!);
    final hours = mins / 60.0;
    if (hours <= 0) {
      setState(() => _payWarning = null);
      return;
    }

    // "일급": 하루 기준
    // "주급": 주(근무일수) 기준(장기=선택 요일 수, 단기=기간 내 일수로 근사)
    int divisorDays = 1;
    if (payType == '주급') {
      if (!isShortTerm) {
        divisorDays = selectedWeekdays.isEmpty ? 0 : selectedWeekdays.length;
      } else {
        if (startDateUtc != null && endDateUtc != null) {
          final posted = _postingDays;
          divisorDays = posted == null
              ? _shortTermDayCountKst(startDateUtc!, endDateUtc!)
              : busiestWeek(posted.days);
        } else {
          divisorDays = 0;
        }
      }
    }

    if (payType == '주급' && divisorDays <= 0) {
      setState(() => _payWarning = '주급은 근무일(요일/기간)을 먼저 설정해주세요.');
      return;
    }

    final impliedHourly =
        payType == '일급' ? (payVal / hours) : (payVal / (hours * divisorDays));

    if (impliedHourly + 1e-9 < minWagePerHour) {
      setState(
        () =>
            _payWarning =
                '최저시급 미달 가능성: 시급 약 ${_moneyFmt.format(impliedHourly.floor())}원 (기준 ${_moneyFmt.format(minWagePerHour)}원)',
      );
    } else {
      setState(() => _payWarning = null);
    }
  }

  // ===================== Submit =====================
  /// 프로젝트 규칙: 사용자 확인 모달은 AlertDialog 대신 바텀시트.
  void _showError(String msg) {
    showAppSheet(context, title: '확인해 주세요', message: msg);
  }

  void _scrollToKey(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: AppMotion.base,
      curve: AppMotion.out,
      alignment: 0.15,
    );
  }

  bool _saving = false;

  Future<void> _send(Map<String, dynamic> payload) => JobService.updateJobWithImages(
    id: jobId,
    data: payload,
    newImages: newImages,
    deleteImageUrls: _toDeleteUrls.toList(),
  );

  // JobService 는 실패를 '공고 수정 실패 (400) | {json}' 문자열 예외로 던진다
  Map<String, dynamic>? _errorBody(Object e) {
    final t = '$e';
    final i = t.indexOf(' | ');
    if (!t.contains('(400)') && !t.contains('(409)') || i < 0) return null;
    try {
      final b = jsonDecode(t.substring(i + 3));
      return b is Map<String, dynamic> ? b : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();

    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) {
      // 간단 우선순위 스크롤
      if (_title.text.trim().isEmpty) {
        _scrollToKey(_titleKey);
      } else if (_location.text.trim().isEmpty) {
        _scrollToKey(_locationKey);
      } else if (!isNegotiablePayType(payType) && _pay.text.trim().isEmpty) {
        _scrollToKey(_payKey);
      }
      return;
    }

    final payRaw = _pay.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (payRaw.isEmpty && !isNegotiablePayType(payType)) {
      _showError('급여를 입력해주세요.');
      _scrollToKey(_payKey);
      return;
    }

    if (isShortTerm && (startDateUtc == null || endDateUtc == null)) {
      _showError('시작/종료일을 선택해주세요.');
      return;
    }

    if (!isShortTerm && selectedWeekdays.isEmpty) {
      _showError('일하는 요일을 하나 이상 골라 주세요.');
      _scrollToKey(_scheduleKey);
      return;
    }

    // 시간 협의 공고는 시각 없이 저장한다. 시각을 고르면 서버가 협의를 해제한다.
    if (!_timeNegotiable && (startTime == null || endTime == null)) {
      _showError('근무 시간을 선택해주세요.');
      return;
    }

    final payload = <String, dynamic>{
      'title': _title.text.trim(),
      'category': category,
      'location': location,
      'payType': payType,
      'pay': isNegotiablePayType(payType) ? '0' : payRaw, // 숫자만
      'description': _desc.text.trim(),
      // 시간: 서버가 어떤 키를 받는지 혼용 대비
      'start_time': _Tx.fmtHmOf(startTime),
      'end_time': _Tx.fmtHmOf(endTime),
      'startTime': _Tx.fmtHmOf(startTime),
      'endTime': _Tx.fmtHmOf(endTime),
      // 날짜-only는 yyyy-MM-dd(KST 자정 의미)
      'startDate': isShortTerm ? _Tx.utcToKstYmd(startDateUtc) : null,
      'endDate': isShortTerm ? _Tx.utcToKstYmd(endDateUtc) : null,
      'weekdays': !isShortTerm ? selectedWeekdays.join(',') : null,
      'job_type': isShortTerm ? 'short' : 'long', // 단기↔1개월 이상 바꿔도 저장 안 되던 것(12-15 검토)
      // 주소를 새로 고른 경우에만 실어 보낸다. 서버는 lat/lng 가 오면 검증 후
      // 갱신하고, 안 오면 기존 좌표를 유지한다(0 을 보내면 400 으로 거절된다).
      'lat': _pickedLat,
      'lng': _pickedLng,
    }..removeWhere((k, v) => v == null);

    setState(() => _saving = true);
    try {
      // 서버 되묻기(급여 단위·성별 나이 문구·급여 0원/협의·업체명)를 답할 때마다 칸을 덧붙여 다시 보낸다
      var sending = <String, dynamic>{...payload, ...postCheckFields};
      for (var tries = 0; ; tries++) {
        try {
          await _send(sending);
          break;
        } catch (e) {
          final body = _errorBody(e);
          final code = body?['code'];
          if (tries >= 4 || !mounted) rethrow;
          if (code == 'PAY_UNIT_SUSPECT' && body?['block'] != true) {
            final ok = await showAppSheet(
              context,
              title: '금액이 맞나요?',
              message: '${body?['message'] ?? '급여 금액을 한 번 더 확인해 주세요.'}',
              confirmLabel: '맞아요',
              cancelLabel: '다시 볼게요',
            );
            if (!ok || !mounted) return;
            sending = {...sending, 'pay_unit_confirmed': '1'};
          } else if (isPostCheckCode(code)) {
            final add = await askPostCheck(context, '$code', body?['message'] as String?);
            if (add == null || !mounted) return;
            sending = {...sending, ...add};
          } else {
            rethrow;
          }
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('공고를 수정했어요')));
      Navigator.pop(context);
    } catch (e) {
      // 원시 예외 문자열은 사장님에게 의미가 없다. 로그로만 남긴다.
      debugPrint('❌ 공고 수정 실패: $e');
      if (!mounted) return;
      // 서버가 이유를 말해 준 경우(일정·급여 규칙)는 그대로 보여 준다
      final said = e is JobPostException ? e.message : _errorBody(e)?['message'];
      _showError(said is String && said.isNotEmpty ? said : '공고를 수정하지 못했어요.\n잠시 후 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ===================== UI Helpers =====================
  Widget _sectionCard({
    Key? key,
    required String title,
    required String subtitle,
    IconData? icon,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      color: AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: AppTextStyles.h3)),
              if (trailing != null) trailing,
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(subtitle, style: AppTextStyles.body2),
          ],
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  InputDecoration _inputDeco(String label, {String? hint, Widget? suffix}) {
    UnderlineInputBorder line(Color c, [double w = 1.5]) => UnderlineInputBorder(
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: hint,
      filled: false,
      contentPadding: const EdgeInsets.symmetric(vertical: 14),
      suffixIcon: suffix,
      enabledBorder: line(AppColors.border),
      focusedBorder: line(AppColors.primary, 1.5),
      errorBorder: line(AppColors.error),
      focusedErrorBorder: line(AppColors.error, 1.5),
    );
  }

  Widget _fieldLabel(String t) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Align(alignment: Alignment.centerLeft, child: Text(t, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600))),
      );

  // 날짜·시간 고르는 줄 — 밑줄 칸과 같은 모양(회색 상자 섞임 정리)
  Widget _pickRow({required IconData icon, required String text, required bool filled, required VoidCallback onTap}) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border, width: 1.5))),
          child: Row(children: [
            Icon(icon, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                    fontSize: AppFontSize.button,
                    fontWeight: FontWeight.w600,
                    color: filled ? AppColors.textPrimary : AppColors.textTertiary,
                  )),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textTertiary),
          ]),
        ),
      );

  Widget _pillToggle({
    required String left,
    required String right,
    required bool value,
    required void Function(bool v) onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: _toggleChip(
            label: left,
            selected: value == true,
            onTap: () => onChanged(true),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _toggleChip(
            label: right,
            selected: value == false,
            onTap: () => onChanged(false),
          ),
        ),
      ],
    );
  }

  /// Expanded를 여기서 반환하면 Wrap 안에서 쓸 때
  /// "Incorrect use of ParentDataWidget"으로 터진다. 감싸는 쪽에서 처리한다.
  Widget _toggleChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryLight : Colors.white,
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyles.body2.copyWith(
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.primary : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _deleteBadge() => Container(
    padding: const EdgeInsets.all(4),
    decoration: const BoxDecoration(
      color: AppColors.textSecondary,
      shape: BoxShape.circle,
    ),
    child: const Icon(Icons.close, color: Colors.white, size: 16),
  );

  Widget _imageThumbs() {
    final total = existingImageUrls.length + newImages.length;
    // 제목 아래 안내와 같은 말을 회색 상자로 한 번 더 하던 것 — 비어 있으면 아무것도 안 그린다
    if (total == 0) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Chip(
              label: Text('총 $total장'),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 8),
            if (_toDeleteUrls.isNotEmpty)
              Chip(
                label: Text('삭제예정 ${_toDeleteUrls.length}'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 120,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: total,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final isExisting = i < existingImageUrls.length;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child:
                        isExisting
                            ? Image.network(
                              existingImageUrls[i],
                              height: 120,
                              width: 120,
                              cacheWidth: 360,
                              fit: BoxFit.cover,
                            )
                            : Image.file(
                              newImages[i - existingImageUrls.length],
                              height: 120,
                              width: 120,
                              fit: BoxFit.cover,
                            ),
                  ),
                  // Stack이 clipBehavior:none이라 바깥(-6)에 두면 그려지긴 해도
                  // 히트테스트가 안 먹는다. 44×44 탭 영역을 안쪽에 배치한다.
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Semantics(
                      button: true,
                      label: '사진 삭제',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() {
                            if (isExisting) {
                              final url = existingImageUrls[i];
                              _toDeleteUrls.add(url);
                              existingImageUrls.removeAt(i);
                            } else {
                              newImages.removeAt(i - existingImageUrls.length);
                            }
                          });
                        },
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Align(
                            alignment: Alignment.topRight,
                            child: _deleteBadge(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _dateRow() {
    // 개발용 'YYYY-MM-DD' 대신 '11월 7일(토)' — 기기 시간대와 무관하게 KST로
    final startYmd = _Tx.formatKstDate(startDateUtc);
    final endYmd = _Tx.formatKstDate(endDateUtc);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _dateBox(
                label: '시작일',
                value: startYmd.isEmpty ? null : startYmd,
                onTap: _openStartDatePicker,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _dateBox(
                label: '종료일',
                value: endYmd.isEmpty ? null : endYmd,
                onTap: _openEndDatePicker,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _dateBox({
    required String label,
    String? value,
    required VoidCallback onTap,
  }) =>
      _pickRow(icon: Icons.calendar_today_outlined, text: value ?? '$label 선택', filled: value != null, onTap: onTap);

  Widget _weekdayChips() {
    return Row(
      children: [
        for (final day in weekdays)
          Expanded(child: Padding(padding: EdgeInsets.only(right: day == weekdays.last ? 0 : 6), child: _toggleChip(
            label: day,
            selected: selectedWeekdays.contains(day),
            onTap: () {
              setState(() {
                if (!selectedWeekdays.remove(day)) selectedWeekdays.add(day);
              });
              _validatePay();
            },
          ))),
      ],
    );
  }

  Widget _timeRangeRow() {
    final has = startTime != null && endTime != null;
    return _pickRow(
      icon: Icons.schedule_outlined,
      text: has ? '${_Tx.fmtHmOf(startTime)} ~ ${_Tx.fmtHmOf(endTime)}' : '근무 시간 선택',
      filled: has,
      onTap: _openTimePicker,
    );
  }

  Widget _payTypeRow() {
    // 등록 화면과 동일한 집합이어야 한다. 예전엔 일급/주급/협의 3개뿐이라
    // 시급·월급으로 등록한 공고를 열면 어느 칩도 선택되지 않았다.
    const types = ['시급', '일급', '주급', '월급', '협의'];
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children:
          types
              .map(
                (t) => _toggleChip(
                  label: t,
                  selected: payType == t,
                  onTap: () {
                    // 단위만 바꿔도 금액은 둔다 — 잘못 고른 단위를 고칠 때마다 다시 치게 했다
                    setState(() => payType = t);
                    _validatePay();
                  },
                ),
              )
              .toList(),
    );
  }

  Widget _categoryDropdown() {
    // 등록 화면과 반드시 같은 목록을 써야 한다. 예전엔 여기가
    // ['제조','물류','서비스','건설','사무','청소','기타'] 7개였는데
    // 등록 화면의 세부직종 53개와 교집합이 0이라, 지금 방식으로 올린 공고를
    // 수정하려 하면 DropdownButtonFormField가 value를 못 찾아 죽었다.
    final options = [...allSubCategories];
    // 구버전 값('제조' 등)으로 저장된 공고도 열려야 하므로 목록에 없으면 앞에 붙인다.
    if (category.trim().isNotEmpty && !options.contains(category)) {
      options.insert(0, category);
    }

    return DropdownButtonFormField<String>(
      initialValue: category.trim().isEmpty ? null : category,
      isExpanded: true,
      icon: const Icon(Icons.keyboard_arrow_down_rounded),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      dropdownColor: Colors.white,
      menuMaxHeight: 340,
      elevation: 6,
      style: const TextStyle(
        fontSize: AppFontSize.button,
        color: AppColors.textPrimary,
      ),
      decoration: _inputDeco('하는 일', hint: '업종을 선택하세요'),
      validator: (_) => category.trim().isEmpty ? '업종을 선택하세요' : null,
      items:
          options.map((c) {
            final major = majorOfCategory(c);
            return DropdownMenuItem<String>(
              value: c,
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      major.isEmpty || major.contains(c) ? c : '$c  ·  $major',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
      onChanged: (val) {
        if (val == null) return;
        setState(() => category = val);
      },
    );
  }

  // ===================== Build =====================
  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(body: AppSkeletonList(rows: 4));
    }

    return UnfocusOnTap(
      child: Scaffold(
        backgroundColor: AppColors.bgCard,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(title: const Text('공고 수정'), elevation: 0),
        body: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                _sectionCard(
                  title: '기본 정보',
                  subtitle: '지원자가 가장 먼저 보는 내용이에요',
                  icon: Icons.edit_note_rounded,
                  child: Column(
                    children: [
                      _fieldLabel('제목'),
                      Container(
                        key: _titleKey,
                        child: TextFormField(
                          controller: _title,
                          decoration: _inputDeco(
                            '제목',
                            hint: '예: 물류 피킹 담당자 모집',
                            suffix:
                                _title.text.isEmpty
                                    ? null
                                    : IconButton(
                                      tooltip: '지우기',
                                      icon: const Icon(Icons.clear),
                                      onPressed:
                                          () => setState(() => _title.clear()),
                                    ),
                          ),
                          validator:
                              (v) =>
                                  (v == null || v.trim().isEmpty)
                                      ? '제목을 입력해주세요'
                                      : null,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _fieldLabel('하는 일'),
                      _categoryDropdown(),
                      const SizedBox(height: 20),
                      _fieldLabel('근무지'),
                      Container(
                        key: _locationKey,
                        child: TextFormField(
                          controller: _location,
                          readOnly: true,
                          decoration: _inputDeco('근무지', hint: '주소를 선택하세요',
                              suffix: const Icon(Icons.search_rounded, color: AppColors.textTertiary)),
                          validator:
                              (v) =>
                                  (v == null || v.trim().isEmpty)
                                      ? '근무지를 선택해주세요'
                                      : null,
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder:
                                    (_) => KpostalView(
                                      useLocalServer: false,
                                      callback: (result) {
                                        // kpostal 이 pop 직전에 좌표를 채워준다.
                                        // 콜백 안에서 따로 geocoding 하면 안 된다 —
                                        // callback 은 await 되지 않아 결과가 버려진다.
                                        setState(() {
                                          location = result.address;
                                          _location.text = result.address;
                                          _pickedLat =
                                              result.kakaoLatitude ??
                                              result.latitude;
                                          _pickedLng =
                                              result.kakaoLongitude ??
                                              result.longitude;
                                        });
                                      },
                                    ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                _sectionCard(
                  title: '사진',
                  subtitle: '선택사항 · 현장 사진이 있으면 지원이 더 잘 와요',
                  icon: Icons.photo_library_outlined,
                  // 선택 항목이라 큰 파란 버튼 대신 글자 버튼
                  trailing: AppTextLink('사진 추가', onPressed: _pickImages),
                  child: _imageThumbs(),
                ),

                _sectionCard(
                  key: _scheduleKey,
                  title: '근무 기간',
                  subtitle: '',
                  icon: Icons.event_available_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_postingDays case final days?) ...[
                        Text(days.fullLabel, style: AppTextStyles.body1),
                        const SizedBox(height: 8),
                        Text('지원자가 본 날짜와 지원 조건은 유지돼요. 다른 날을 모집하려면 새 공고를 올려 주세요.', style: AppTextStyles.caption),
                      ] else ...[
                        _pillToggle(
                          left: '단기',
                          right: '1개월 이상',
                          value: isShortTerm,
                          onChanged: (v) {
                            setState(() {
                              isShortTerm = v;
                              if (isShortTerm) {
                                selectedWeekdays.clear();
                              } else {
                                startDateUtc = null;
                                endDateUtc = null;
                              }
                            });
                            _validatePay();
                          },
                        ),
                        const SizedBox(height: 12),
                        if (isShortTerm) _dateRow() else _weekdayChips(),
                      ],
                    ],
                  ),
                ),

                _sectionCard(
                  key: _timeKey,
                  title: '근무 시간',
                  subtitle: '',
                  icon: Icons.access_time_rounded,
                  child: _timeRangeRow(),
                ),

                _sectionCard(
                  title: '급여',
                  subtitle: '최저시급보다 낮으면 알려드려요',
                  icon: Icons.payments_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _payTypeRow(),
                      const SizedBox(height: 12),
                      Container(
                        key: _payKey,
                        child:
                            isNegotiablePayType(payType)
                                ? Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.bgMuted,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.md,
                                    ),
                                  ),
                                  child: const Text(
                                    '금액은 공고에 급여 협의로 표시됩니다.',
                                    style: TextStyle(
                                      fontSize: AppFontSize.body2,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                )
                                : TextFormField(
                                  controller: _pay,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9,]'),
                                    ),
                                  ],
                                  decoration: _inputDeco(
                                    '급여',
                                    hint: '예: 120,000',
                                    suffix:
                                        _pay.text.isEmpty
                                            ? null
                                            : IconButton(
                                              tooltip: '지우기',
                                              icon: const Icon(Icons.clear),
                                              onPressed: () {
                                                setState(() => _pay.clear());
                                                _validatePay();
                                              },
                                            ),
                                  ).copyWith(
                                    errorText: _payWarning,
                                    helperText: payType == '시급'
                                        ? '최저시급 ${_moneyFmt.format(minWagePerHour)}원 이상'
                                        : null,
                                    helperStyle: const TextStyle(
                                      fontSize: AppFontSize.caption,
                                    ),
                                  ),
                                  validator: (v) {
                                    final raw = (v ?? '').replaceAll(
                                      RegExp(r'[^0-9]'),
                                      '',
                                    );
                                    if (raw.isEmpty) return '급여를 입력해주세요';
                                    if (_payWarning != null) return _payWarning;
                                    return null;
                                  },
                                  onChanged: (_) {
                                    _formatPayInput();
                                    _validatePay();
                                  },
                                ),
                      ),
                    ],
                  ),
                ),

                _sectionCard(
                  title: '상세 설명',
                  subtitle: '업무/복장/준비물/주의사항을 간단히 적어주세요',
                  icon: Icons.description_outlined,
                  child: SizedBox(
                    height: 220,
                    child: TextFormField(
                      controller: _desc,
                      maxLines: null,
                      expands: true,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: InputDecoration(
                        hintText: '예: 업무는 2가지(피킹/포장) · 교육 10분 · 초보 가능',
                        filled: false,
                        contentPadding: const EdgeInsets.all(14),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          borderSide: const BorderSide(color: AppColors.border, width: 1.5),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                        ),
                      ),
                      validator: (_) => null, // 선택 입력
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: AppBottomBar(
          child: AppPrimaryButton(
            label: '저장하기',
            loading: _saving,
            onPressed: _submit,
          ),
        ),
      ),
    );
  }
}

/// ------------------------------------------------------------
/// Unfocus helper
/// ------------------------------------------------------------
class UnfocusOnTap extends StatelessWidget {
  final Widget child;
  const UnfocusOnTap({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        final currentFocus = FocusScope.of(context);
        if (!currentFocus.hasPrimaryFocus &&
            currentFocus.focusedChild != null) {
          currentFocus.unfocus();
        }
      },
      child: child,
    );
  }
}
