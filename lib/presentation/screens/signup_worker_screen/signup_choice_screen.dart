import 'package:iljujob/widget/referral_ask_sheet.dart';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Social SDKs
// import 'package:google_sign_in/google_sign_in.dart'; // ❌ 일단 구글 비활성화
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'package:iljujob/data/services/install_tracker.dart';
import 'package:iljujob/data/services/appsflyer_attribution_service.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/acquisition_service.dart';
import 'package:iljujob/main.dart';
import 'package:iljujob/presentation/screens/signup_worker_screen/signup_worker_screen.dart';
import 'package:iljujob/presentation/screens/signup_worker_screen/worker_quick_setup_screen.dart';
import '../../../config/app_theme.dart';
import 'package:iljujob/widget/worker_consent_sheet.dart';
import 'package:iljujob/widget/review_login_sheet.dart';
import 'package:iljujob/widget/app_kit.dart';
import '../worker_screen/home_main_screen.dart';

const kBrand = AppColors.primary;

class SignupChoiceScreen extends StatefulWidget {
  const SignupChoiceScreen({super.key});
  @override
  State<SignupChoiceScreen> createState() => _SignupChoiceScreenState();
}

class _SignupChoiceScreenState extends State<SignupChoiceScreen> {
  bool _loading = false;
  // final _google = GoogleSignIn(scopes: ['email', 'profile']); // ❌ 구글 비활성화

  ButtonStyle _primaryBtnStyle({Color? bg, Color? fg}) {
    return ElevatedButton.styleFrom(
      backgroundColor: bg ?? kBrand,
      foregroundColor: fg ?? Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      minimumSize: const Size.fromHeight(52),
      textStyle: const TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700),
    );
  }

  void _toast(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _saveAndGoHome(Map<String, dynamic> data) async {
    if (data['success'] != true) {
      _toast(data['message']?.toString() ?? '로그인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('authToken', data['token'] ?? '');
    await prefs.setString('refreshToken', data['refreshToken'] ?? '');
    await prefs.setString('userType', 'worker');
    await prefs.setInt('userId', data['workerId'] ?? 0);

    // ⭐ 여기 추가 1: 온보딩은 본 걸로 처리
    await prefs.setBool('hasSeenOnboarding', true);

    // ⭐ 여기 추가 2: 서버에서 내려준 phone도 있으면 같이 저장
    final profile = data['profile'];
    if (profile is Map && profile['phone'] is String) {
      await prefs.setString('userPhone', profile['phone']);
    }

    await sendFcmTokenUnified();

    final isNewUser = data['isNewUser'] == true;
    final provider = data['socialProvider'] ?? '';
    if (isNewUser) {
      await prefs.setBool('worker_first_home_nearby', true);
      await prefs.setBool('worker_first_home_skip_primer', true);
      // 간편가입(가입의 ~75%)은 가입 완료가 안 찍혀 이벤트가 실제의 13%뿐이었다(11-23)
      ScreenAnalyticsService.instance.logEvent('worker_signup_complete', params: {'method': provider});
      AppsFlyerAttributionService.logEvent('sign_up_worker');
      InstallTracker.report(); // 설치 기록을 새 계정에 연결
      await markReferralAskPending(); // 홈에서 '어디서 알게 되셨어요?' 한 번
    }

    if (!mounted) return;
    // 소셜 가입엔 약관 화면이 없었다 — 휴대폰 가입과 같은 동의를 여기서 받는다.
    if (isNewUser) await showSignupConsentSheet(context);
    if (!mounted) return;

    if (isNewUser) {
      // Apple도 카카오와 같은 빠른 설정(전부 선택·'나중에'). 예전 Apple 전용 화면은 이름·전화번호·출생년도를
      // 필수로 다시 물어 12-04 심사 거절(Guideline 4: Apple이 준 이름·이메일을 다시 묻지 말 것)
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WorkerQuickSetupScreen()),
      );
    } else {
      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
    }
  }

  // ───────────────────────────────────────────
  // Google (비활성화)
  // ───────────────────────────────────────────
  // Future<void> _signInWithGoogle() async {
  //   if (_loading) return;
  //   setState(() => _loading = true);
  //   try {
  //     final account = await _google.signIn();
  //     if (account == null) {
  //       _toast('로그인을 취소했어요.');
  //       return;
  //     }
  //     final auth = await account.authentication;
  //     final idToken = auth.idToken;
  //     if (idToken == null) {
  //       _toast('Google idToken을 가져오지 못했어요.');
  //       return;
  //     }
  //     final res = await http.post(
  //       Uri.parse('$baseUrl/api/auth/social/login'),
  //       headers: {'Content-Type': 'application/json'},
  //       body: jsonEncode({'provider': 'google', 'idToken': idToken}),
  //     );
  //     final data = jsonDecode(res.body);
  //     await _saveAndGoHome(data);
  //   } catch (e) {
  //     _toast('Google 로그인 오류: $e');
  //   } finally {
  //     if (mounted) setState(() => _loading = false);
  //   }
  // }

  // ───────────────────────────────────────────
  // Kakao
  // ───────────────────────────────────────────
  Future<void> _signInWithKakao() async {
    if (_loading) return;
    setState(() => _loading = true);

    try {
      kakao.OAuthToken token;
      final isInstalled = await kakao.isKakaoTalkInstalled();

      if (isInstalled) {
        token = await kakao.UserApi.instance.loginWithKakaoTalk();
      } else {
        token = await kakao.UserApi.instance.loginWithKakaoAccount();
      }

      debugPrint('✅ 카카오 토큰 획득 성공');
      debugPrint('🔑 accessToken: ${token.accessToken.substring(0, 20)}...');

      final res = await http.post(
        Uri.parse('$baseUrl/api/worker/social/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'provider': 'kakao',
          'accessToken': token.accessToken,
          if (await AcquisitionService.forSignup() case final acq?) 'acquisition': acq,
        }),
      );

      debugPrint('📡 서버 응답: ${res.statusCode}');
      debugPrint('📄 응답 내용: ${res.body}');

      if (res.statusCode != 200) {
        final errorData = jsonDecode(res.body);
        _toast(errorData['message']?.toString() ?? '로그인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
        return;
      }

      final data = jsonDecode(res.body);
      await _saveAndGoHome(data);
    } catch (e, stackTrace) {
      debugPrint('❌ 카카오 로그인 오류: $e');
      debugPrint('Stack trace: $stackTrace');
      // 사용자가 로그인 창을 닫은 것은 오류가 아니다
      if (!(e is kakao.KakaoClientException && e.reason == kakao.ClientErrorCause.cancelled)) _toast('로그인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ───────────────────────────────────────────
  // Apple (iOS만)
  // ───────────────────────────────────────────
  String _randomNonce([int length = 32]) {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final rnd = Random.secure();
    return List.generate(
      length,
      (_) => chars[rnd.nextInt(chars.length)],
    ).join();
  }

  String _sha256of(String input) =>
      sha256.convert(utf8.encode(input)).toString();

  Future<void> _signInWithApple() async {
    if (!Platform.isIOS) {
      _toast('Apple 로그인은 아이폰에서만 쓸 수 있어요.');
      return;
    }
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final rawNonce = _randomNonce();
      final nonce = _sha256of(rawNonce);

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: nonce,
      );

      final identityToken = credential.identityToken;
      if (identityToken == null) {
        _toast('Apple 로그인을 마치지 못했어요. 다시 시도해 주세요.');
        return;
      }

      final fullName =
          credential.givenName == null && credential.familyName == null
              ? null
              : '${credential.familyName ?? ''}${credential.givenName ?? ''}'
                  .trim();

      final res = await http.post(
        Uri.parse('$baseUrl/api/worker/social/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'provider': 'apple',
          'idToken': identityToken,
          'rawNonce': rawNonce,
          'name': fullName,
          if (await AcquisitionService.forSignup() case final acq?) 'acquisition': acq,
        }),
      );
      final data = jsonDecode(res.body);
      await _saveAndGoHome(data);
    } catch (e) {
      if (!(e is SignInWithAppleAuthorizationException && e.code == AuthorizationErrorCode.canceled)) _toast('Apple 로그인을 하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ───────────────────────────────────────────
  // Phone(PASS)
  // ───────────────────────────────────────────
  void _goPhoneSignup() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SignupWorkerScreen()),
    );
  }

  Widget _point(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.check_rounded, size: 20, color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: AppTextStyles.body1.copyWith(height: 1.5))),
          ],
        ),
      );

  // 시안 BQvB3zzVYLBcMNbGP6Kznk 2번: 제목·좋은 점 두 줄 위, 가입 버튼은 엄지 닿는 아래
  @override
  Widget build(BuildContext context) {
    final isIOS = Platform.isIOS;
    return Scaffold(
      backgroundColor: AppColors.bgCard,
      appBar: AppBar(elevation: 0),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('카카오로 바로 가입해요', style: AppTextStyles.h2),
              const SizedBox(height: 8),
              Text('가입하면 내 근처 공고에 바로 지원할 수 있어요',
                  style: AppTextStyles.body1.copyWith(color: AppColors.textBody)),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                decoration: BoxDecoration(
                  color: AppColors.bgSoft,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Column(
                  children: [
                    _point('사장님과 채팅해도 내 번호는 안 보여요'),
                    _point('근처 사장님이 급하게 사람을 찾으면 알림이 와요'),
                  ],
                ),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _loading ? null : _signInWithKakao,
                icon: const Icon(Icons.chat_bubble, size: 20),
                label: Text(_loading ? '처리 중...' : '카카오로 시작하기'),
                style: _primaryBtnStyle(bg: const Color(0xFFFEE500), fg: const Color(0xFF191919)),
              ),
              if (isIOS) ...[
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _loading ? null : _signInWithApple,
                  icon: const Icon(Icons.apple),
                  label: Text(_loading ? '처리 중...' : 'Apple로 시작하기'),
                  style: _primaryBtnStyle(bg: Colors.black, fg: Colors.white),
                ),
              ],
              // 12-21 대표 승인(마케팅): 12-16 버튼으로 키운 뒤 둘러본 61명 중 가입 0명·첫 실행 대비 가입 85~93%→69~79%.
              // 안드로이드는 입구를 뺀다(구글엔 비회원 둘러보기 규칙 없음). iOS는 심사 5.1.1 때문에 작은 링크로 남긴다
              const SizedBox(height: 4),
              Center(child: AppTextLink('휴대폰 번호로 시작하기', onPressed: _loading ? null : _goPhoneSignup)),
              if (isIOS)
                Center(
                  child: AppTextLink('가입 없이 공고 먼저 볼게요', gray: true, onPressed: _loading ? null : () async {
                    ScreenAnalyticsService.instance.logEvent('guest_browse_tap', params: {'where': 'signup_choice'});
                    // 둘러보는 홈의 가입 띠 [카카오로 3초 가입]은 'kakao'를 들고 여기로 돌아온다
                    final r = await Navigator.push(context, MaterialPageRoute(builder: (_) => const HomeMainScreen()));
                    if (r == 'kakao' && mounted) _signInWithKakao();
                  }),
                ),
              // 앱스토어 심사용(12-04 Guideline 2.1(a)) — 아이디·비밀번호는 서버에만
              Center(
                child: AppTextLink('아이디로 로그인', gray: true, onPressed: _loading ? null : () async {
                  final data = await showReviewLoginSheet(context, path: 'api/worker/social/login');
                  if (data != null) await _saveAndGoHome(data);
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
