import 'package:flutter/material.dart';
import '../../widget/dev_account_switch.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../widget/app_ui.dart';
import 'signup_client_screen/signup_client_choice_screen.dart';

// 12-15 대표: 첫 화면은 선택지 두 개만(큰 칸 둘, 시안 design/2026-12-15-onboarding/c.html). 문구는 마케팅 1635. 공고 미리보기는 뺐고,
// '가입 없이 공고 보기'는 알바생 가입 화면 맨 아래로 옮겼다(심사 5.1.1 비회원 둘러보기).
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final textScaler = MediaQuery.of(
      context,
    ).textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 1.2);

    return Scaffold(
      backgroundColor: AppColors.bgCard,
      body: SafeArea(
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: size.height * 0.09),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: AlbailjuLockup(height: 40),
                ),
                const SizedBox(height: 10),
                Text(
                  '알바 구하는 날부터\n정산하는 날까지',
                  style: AppTextStyles.h2.copyWith(
                    fontSize: AppFontSize.h1,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '채팅·근로계약·출퇴근 기록까지, 알바일주 하나로',
                  style: AppTextStyles.body1.copyWith(
                    color: AppColors.textBody,
                  ),
                ),
                SizedBox(height: size.height * 0.06),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _RoleTile(
                          icon: const CustomPaint(
                            size: Size.square(30),
                            painter: _SproutCoinPainter(),
                          ),
                          iconBg: AppColors.primaryLight,
                          title: '일 찾기',
                          subtitle: '가까운 일급·주급 일\n지원하고 바로 채팅',
                          onTap:
                              () => Navigator.pushNamed(
                                context,
                                '/signup-choice',
                              ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _RoleTile(
                          icon: const Icon(
                            Icons.storefront_outlined,
                            size: 30,
                            color: AppColors.textPrimary,
                          ),
                          iconBg: AppColors.bgMuted,
                          title: '사람 구하기',
                          subtitle: '공고 올리고 채팅·계약\n출근 기록·정산까지',
                          onTap:
                              () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder:
                                      (_) => const SignupClientChoiceScreen(),
                                ),
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const DevAccountSwitchButton(),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final Widget icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      child: AppPressScale(
        child: Material(
          color: AppColors.bgCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            side: const BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 14, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: icon,
                  ),
                  const SizedBox(height: 28),
                  Text(title, style: AppTextStyles.h3),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: AppTextStyles.body2.copyWith(
                      color: AppColors.textBody,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 새싹 난 동전 — 일주이 모양을 줄인 알바생 칸 아이콘(이모지 대신, 12-15 대표)
class _SproutCoinPainter extends CustomPainter {
  const _SproutCoinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32);
    final leaf = Paint()..color = const Color(0xFF10B981);
    canvas.drawPath(
      Path()
        ..moveTo(16, 9.5)
        ..cubicTo(16, 6.5, 13.6, 4.8, 11, 5.3)
        ..cubicTo(11.6, 8, 13.6, 9.5, 16, 9.5),
      leaf,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 9.5)
        ..cubicTo(16, 5.9, 18.7, 4.2, 21.4, 4.9)
        ..cubicTo(21, 7.9, 18.7, 9.5, 16, 9.5),
      leaf,
    );
    canvas.drawCircle(
      const Offset(16, 19),
      9.5,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12.5, 17.5)
        ..lineTo(13.9, 22)
        ..lineTo(16, 18)
        ..lineTo(18.1, 22)
        ..lineTo(19.5, 17.5),
      Paint()
        ..color = AppColors.primaryDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
