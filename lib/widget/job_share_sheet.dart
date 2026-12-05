// 공고 퍼뜨리기(#462) — 사장님이 자기 공고를 카톡·문자·인스타 스토리·가게 앞 포스터·당근으로.
// 링크마다 ?src=owner_share_<채널>: 웹 공고 상세 → 앱 열기(albailju://job/:id?src=) → 지원 기록 apply_channel까지 이어진다.
// 외부 API 없음. 게시는 사장님이 직접(AGENTS: 카페·커뮤니티 글은 대신 올리지 않는다).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import '../data/models/job.dart';
import '../data/services/client_tracking_service.dart';
import '../utils/pay_display.dart';
import 'app_ui.dart';

String jobShareLink(Job job, String channel) =>
    'https://albailju.co.kr/jobs/${job.id}?src=owner_share_$channel';

String _when(Job job) => [
  if (formatWorkDays(job.startDate, job.endDate, job.weekdays) case final d?) d,
  if (job.workingHours.replaceAll('~', '').trim().isNotEmpty) job.workingHours,
].join(' ');

String _pay(Job job) => formatJobPay(job.pay, job.payType, includeType: true);

String _message(Job job, String channel) => [
  '[알바 구해요] ${job.title}',
  [_pay(job), _when(job)].where((s) => s.isNotEmpty).join(' · '),
  if (job.regionLabel.isNotEmpty) job.regionLabel,
  '지원하기: ${jobShareLink(job, channel)}',
].join('\n');

// 당근 알바·동네생활용 3줄 — 템플릿(AI 아님). ponytail: 채널별 AI 재작성은 판정 뒤 당근 방문이 나오면
String _daangn(Job job) => [
  '${job.regionLabel.isNotEmpty ? '${job.regionLabel}에서 ' : ''}${_when(job).isNotEmpty ? '${_when(job)} ' : ''}함께 일할 분 구해요.',
  '${job.title} · ${_pay(job)}',
  '알바일주 앱에서 바로 지원할 수 있어요 ${jobShareLink(job, 'daangn')}',
].join('\n');

void _track(Job job, String event, [Map<String, dynamic>? more]) =>
    ClientTrackingService.instance.track(event, properties: {'job_id': job.id, ...?more});

// 카톡 브랜드색·단톡방 바탕 — 앱 토큰에 없는 바깥 색이라 이 파일에만 둔다(12-02 대표 A안)
const _kakao = Color(0xFFFEE500);
const _kakaoInk = Color(0xFF191600);
const _chatBg = Color(0xFFB2C7DA);
const _chatLabel = Color(0xFF4A5A6A);

/// [from]: card(홈 공고 카드) · menu(공고 관리) · post_done(등록 완료)
/// 12-02 대표 A안: 받는 사람에게 보일 메시지부터 보여 주고 → 카톡 큰 버튼 → 바로 끝나는 3칸 → 이미지 2칸.
Future<void> showJobShareSheet(BuildContext context, Job job, {required String from}) {
  _track(job, 'share_sheet_open', {'from': from});
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      Rect origin() {
        final box = ctx.findRenderObject() as RenderBox?;
        return box == null ? const Rect.fromLTWH(0, 0, 1, 1) : box.localToGlobal(Offset.zero) & box.size;
      }

      void snack(String text) =>
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

      Future<void> tap(String channel, Future<void> Function() run) async {
        _track(job, 'share_tap', {'channel': channel, 'from': from});
        await run();
      }

      Future<void> kakao() => SharePlus.instance.share(
        ShareParams(text: _message(job, 'kakao'), sharePositionOrigin: origin()),
      );
      Future<void> sms() async {
        final body = Uri.encodeComponent(_message(job, 'sms'));
        // iOS는 sms:&body=, Android는 sms:?body=
        final ok = await launchUrl(Uri.parse('sms:${Platform.isIOS ? '&' : '?'}body=$body'));
        if (!ok) snack('문자 앱을 열 수 없어요');
      }
      Future<void> copy() async {
        await Clipboard.setData(ClipboardData(text: jobShareLink(job, 'copy')));
        snack('링크를 복사했어요');
      }
      Future<void> daangn() async {
        await Clipboard.setData(ClipboardData(text: _daangn(job)));
        snack('글을 복사했어요. 당근 앱에 붙여 넣어 주세요');
      }
      Future<void> image(bool poster) =>
          Navigator.push(ctx, MaterialPageRoute(builder: (_) => _ShareCardScreen(job: job, poster: poster)));

      Widget small(IconData icon, String label, String channel, Future<void> Function() run) => Expanded(
        child: Material(
          color: AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => tap(channel, run),
            child: SizedBox(
              height: 72,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 22, color: AppColors.textBody),
                  const SizedBox(height: 6),
                  Text(label, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      );

      Widget paper(bool poster, String label, String sub) => Expanded(
        child: Material(
          color: AppColors.bgCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: const BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => tap(poster ? 'poster' : 'story', () => image(poster)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _Thumb(width: poster ? 38 : 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(sub, style: AppTextStyles.body2),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSheetHeader('공고 퍼뜨리기'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text('아는 사람이 보내 준 공고는 더 많이 지원해요.', style: AppTextStyles.body2),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _Preview(job: job),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _kakao,
                      foregroundColor: _kakaoInk,
                      textStyle: const TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => tap('kakao', kakao),
                    icon: const Icon(Icons.chat_bubble_rounded, size: 22),
                    label: const Text('카카오톡으로 보내기'),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    small(Icons.sms_outlined, '문자', 'sms', sms),
                    const SizedBox(width: 8),
                    small(Icons.link_rounded, '링크 복사', 'copy', copy),
                    const SizedBox(width: 8),
                    small(Icons.storefront_outlined, '당근 글 복사', 'daangn', daangn),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    paper(false, '스토리 카드', '인스타에 올릴 이미지'),
                    const SizedBox(width: 8),
                    paper(true, 'QR 포스터', '뽑아서 가게 앞에'),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 단톡방에 보일 모습: 카톡 채팅방 바탕 위 말풍선에 보내는 글(_message) 그대로. 첫 줄·급여만 굵게.
class _Preview extends StatelessWidget {
  final Job job;
  const _Preview({required this.job});

  @override
  Widget build(BuildContext context) {
    final lines = _message(job, 'kakao').split('\n');
    final pay = _pay(job);
    const ink = Color(0xFF191919);
    const base = TextStyle(fontSize: AppFontSize.button, height: 1.5, color: ink);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(color: _chatBg, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('단톡방에 이렇게 보여요', style: TextStyle(fontSize: AppFontSize.meta, fontWeight: FontWeight.w600, color: _chatLabel)),
          const SizedBox(height: 8),
          FractionallySizedBox(
            widthFactor: 0.88,
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(AppRadius.md),
                  bottomLeft: Radius.circular(AppRadius.md),
                  bottomRight: Radius.circular(AppRadius.md),
                ),
              ),
              child: Text.rich(
                TextSpan(
                  style: base,
                  children: [
                    for (var i = 0; i < lines.length; i++) ...[
                      if (i > 0) const TextSpan(text: '\n'),
                      if (i == 0)
                        TextSpan(text: lines[i], style: const TextStyle(fontWeight: FontWeight.w700))
                      else if (pay.isNotEmpty && lines[i].startsWith(pay)) ...[
                        TextSpan(
                          text: pay,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: AppFontSize.buttonLg,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        TextSpan(text: lines[i].substring(pay.length)),
                      ] else
                        TextSpan(text: lines[i]),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 스토리·포스터 작은 그림: 흰 종이에 제목·급여 줄 + 귀퉁이 QR
class _Thumb extends StatelessWidget {
  final double width;
  const _Thumb({required this.width});

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h, Color c) => Container(
      width: (width - 10) * w,
      height: h,
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(1)),
    );
    return Container(
      width: width,
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(0.7, 4, AppColors.textPrimary),
          bar(1, 3, AppColors.textDisabled),
          bar(0.8, 6, AppColors.textPrimary),
          bar(0.6, 3, AppColors.textDisabled),
          const Spacer(),
          const Icon(Icons.qr_code_2_rounded, size: 14, color: AppColors.textPrimary),
        ],
      ),
    );
  }
}

/// 스토리(9:16) · 포스터(A4 세로) 미리보기 → PNG로 공유 시트(저장·인스타·프린트는 OS가).
class _ShareCardScreen extends StatefulWidget {
  final Job job;
  final bool poster;
  const _ShareCardScreen({required this.job, required this.poster});

  @override
  State<_ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends State<_ShareCardScreen> {
  final _key = GlobalKey();
  bool _busy = false;

  // 작은 논리 크기로 그리고 크게 굽는다: 스토리 270x480 x4 = 1080x1920, 포스터 297x420 x6 ≈ 1782x2520(A4 비율)
  Size get _size => widget.poster ? const Size(297, 420) : const Size(270, 480);
  double get _ratio => widget.poster ? 6 : 4;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: _ratio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null || !mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final name = widget.poster ? 'albailju_poster_${widget.job.id}.png' : 'albailju_story_${widget.job.id}.png';
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(png.buffer.asUint8List(), mimeType: 'image/png', name: name)],
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
      _track(widget.job, 'share_image_done', {'channel': widget.poster ? 'poster' : 'story'});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('이미지를 만들지 못했어요. 다시 눌러 주세요')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final poster = widget.poster;
    final link = jobShareLink(job, poster ? 'poster' : 'story');
    final when = _when(job);
    return Scaffold(
      backgroundColor: AppColors.bgMuted,
      appBar: AppBar(title: Text(poster ? '가게 앞 QR 포스터' : '인스타 스토리 카드')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: FittedBox(
                  child: RepaintBoundary(
                    key: _key,
                    child: Container(
                      width: _size.width,
                      height: _size.height,
                      color: Colors.white,
                      padding: EdgeInsets.fromLTRB(22, poster ? 28 : 44, 22, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('알바 구해요', style: AppTextStyles.h1.copyWith(fontSize: AppFontSize.display)),
                          const SizedBox(height: 10),
                          Text(job.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(color: AppColors.textBody)),
                          const SizedBox(height: 14),
                          // 큰 숫자 하나 — 지나가다 보고 멈추는 건 돈
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(_pay(job), style: AppTextStyles.h1.copyWith(fontSize: AppFontSize.hero, height: 1.1)),
                          ),
                          const SizedBox(height: 10),
                          if (when.isNotEmpty) Text(when, maxLines: 2, style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary)),
                          if (job.regionLabel.isNotEmpty) Text(job.regionLabel, style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary)),
                          const Spacer(),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              QrImageView(data: link, size: poster ? 120 : 96, padding: EdgeInsets.zero, backgroundColor: Colors.white),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '카메라로 찍으면\n바로 지원할 수 있어요',
                                  style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text('알바일주 · albailju.co.kr', style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: AppPrimaryButton(
                label: poster ? '이미지 저장·인쇄하기' : '이미지 저장·스토리에 올리기',
                loading: _busy,
                onPressed: _share,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
