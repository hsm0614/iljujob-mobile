import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
import '../../../widget/app_motion.dart';
import '../../../data/services/client_tracking_service.dart';

/// 가입 완료 직후 보여주는 웰컴 화면
/// 핵심 목적: 첫 공고 등록 유도 (가장 중요한 전환 포인트)
class ClientWelcomeScreen extends StatefulWidget {
  const ClientWelcomeScreen({super.key});

  @override
  State<ClientWelcomeScreen> createState() => _ClientWelcomeScreenState();
}

class _ClientWelcomeScreenState extends State<ClientWelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideUp;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.slow);
    _fadeIn = CurvedAnimation(parent: _controller, curve: AppMotion.out);
    _slideUp = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: AppMotion.out));
    _controller.forward();
    ClientTrackingService.instance.track('client_welcome_view');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _leaving = false;

  void _continue({required bool write}) {
    if (_leaving) return;
    _leaving = true;
    ClientTrackingService.instance.track(
      write ? 'client_welcome_post' : 'client_welcome_skip',
    );
    final navigator = Navigator.of(context);
    navigator.pushNamedAndRemoveUntil('/client_main', (_) => false);
    if (write) navigator.pushNamed('/post_job');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bgCard,
    body: SafeArea(
      child: FadeTransition(
        opacity: _fadeIn,
        child: SlideTransition(
          position: _slideUp,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 40,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: 16),
                          const Text('가입했어요', style: AppTextStyles.body2),
                          const SizedBox(height: 8),
                          const Text(
                            '어떤 일을 맡기실 건가요?',
                            style: TextStyle(
                              fontSize: AppFontSize.display,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 24),
                          for (final line in const [
                            '업종을 고르고 일할 장소와 시간을 적어 주세요.',
                            '공개 전에 급여와 내용을 확인하고 무료 또는 바로 공개를 고를 수 있어요.',
                            '지원자가 오면 지원자 관리에서 채팅으로 연락하세요.',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Text(
                                line,
                                style: AppTextStyles.body1.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                AppPrimaryButton(
                  label: '첫 공고 올리기',
                  onPressed: () => _continue(write: true),
                ),
                AppTextLink(
                  '나중에 올리기',
                  gray: true,
                  onPressed: () => _continue(write: false),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
