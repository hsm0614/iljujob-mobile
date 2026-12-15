import 'package:flutter/material.dart';
import '../../widget/dev_account_switch.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../widget/app_ui.dart';
import 'signup_client_screen/signup_client_choice_screen.dart';

// 12-15 대표: 첫 화면은 선택지 두 개만. 공고 미리보기는 뺐고,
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
                SizedBox(height: size.height * 0.12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: AlbailjuLockup(height: 40),
                ),
                const SizedBox(height: 10),
                Text(
                  '필요한 날만 일하고,\n필요한 날만 뽑아요',
                  style: AppTextStyles.h2.copyWith(
                    fontSize: AppFontSize.h1,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '하루부터 장기까지, 내게 맞는 일자리',
                  style: AppTextStyles.body1.copyWith(
                    color: AppColors.textBody,
                  ),
                ),
                SizedBox(height: size.height * 0.08),
                _RoleRow(
                  title: '일자리를 찾아요',
                  subtitle: '내 근처 일급·주급 공고 보고 지원',
                  onTap: () => Navigator.pushNamed(context, '/signup-choice'),
                ),
                const SizedBox(height: 10),
                _RoleRow(
                  title: '사람을 구해요',
                  subtitle: '공고 올리고 지원자와 바로 채팅',
                  onTap:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SignupClientChoiceScreen(),
                        ),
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

class _RoleRow extends StatelessWidget {
  const _RoleRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 84),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.h3),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            style: AppTextStyles.body1.copyWith(
                              color: AppColors.textBody,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
