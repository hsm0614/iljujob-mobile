import 'package:iljujob/widget/referral_ask_sheet.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/worker_consent_sheet.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'package:iljujob/data/services/install_tracker.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/acquisition_service.dart';
import 'package:iljujob/data/services/appsflyer_attribution_service.dart';
import 'package:iljujob/main.dart'; // sendFcmTokenUnified
import 'package:iljujob/presentation/screens/signup_client_screen/signup_client_screen.dart';
import 'package:iljujob/presentation/screens/signup_client_screen/client_extra_info_screen.dart';
import '../../../config/app_theme.dart';
import 'package:iljujob/widget/review_login_sheet.dart';
import 'package:iljujob/widget/app_kit.dart';


class SignupClientChoiceScreen extends StatefulWidget {
  const SignupClientChoiceScreen({super.key});

  @override
  State<SignupClientChoiceScreen> createState() => _SignupClientChoiceScreenState();
}

class _SignupClientChoiceScreenState extends State<SignupClientChoiceScreen> {
  bool _loading = false;

  // ── 버튼 스타일 ──────────────────────────────────────────────
  ButtonStyle _btnStyle({Color? bg, Color? fg, Color? borderColor}) {
    return ElevatedButton.styleFrom(
      backgroundColor: bg ?? AppColors.primary,
      foregroundColor: fg ?? Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: borderColor != null
            ? BorderSide(color: borderColor)
            : BorderSide.none,
      ),
      minimumSize: const Size.fromHeight(52),
      textStyle: const TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700),
    );
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ── 소셜 로그인 공통 처리 ────────────────────────────────────
  /// [appleGaveName]: Apple 로그인에서 Apple이 이름을 넘겨줬는지(null = Apple 아님).
  /// Apple 심사 Guideline 4(12-04 거절): Apple이 준 이름을 다시 묻지 않는다 — 줬으면 이름 화면 없이, 안 줬으면 선택으로.
  Future<void> _handleSocialResponse(Map<String, dynamic> data, {bool? appleGaveName}) async {
    if (data['success'] != true) {
      _toast(data['message']?.toString() ?? '로그인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('authToken', data['token'] ?? '');
    await prefs.setString('refreshToken', data['refreshToken'] ?? '');
    await prefs.setString('userType', 'client');
    await prefs.setInt('userId', data['clientId'] ?? 0);
    await prefs.setInt('clientId', data['clientId'] ?? 0);
    await prefs.setBool('hasSeenOnboarding', true);
    // 채팅 목록 등 일부 화면이 userPhone으로 신원을 잡는다.
    // 소셜 경로만 이걸 안 채워서 카카오 로그인 사장님의 채팅이 비어 보였다.
    final phone = data['phone']?.toString() ?? '';
    if (phone.isNotEmpty) await prefs.setString('userPhone', phone);

    if (data['manager'] != null && (data['manager'] as String).isNotEmpty) {
      await prefs.setString('userName', data['manager']);
    }
    if (data['companyName'] != null) {
      await prefs.setString('companyName', data['companyName']);
    }

    await sendFcmTokenUnified();

    if (!mounted) return;

    final isAdmin   = data['isAdmin'] ?? false;
    final isNewUser = data['isNewUser'] ?? false;

    if (isNewUser && !isAdmin) {
      AppsFlyerAttributionService.logEvent('sign_up_client');
      // 간편가입도 전화번호 가입과 같은 가입 완료 신호(서버 퍼널·구글애즈 Firebase 전환)
      FirebaseAnalytics.instance.logEvent(name: 'sign_up_client');
      ClientTrackingService.instance.track('employer_signup_complete', properties: {'method': 'social'});
      InstallTracker.report(); // 설치 기록을 새 계정에 연결
      await markReferralAskPending(); // 홈에서 '어디서 알게 되셨어요?' 한 번
    }
    if (!mounted) return;

    if (isAdmin) {
      Navigator.pushNamedAndRemoveUntil(context, '/admin', (_) => false);
      return;
    }

    // 간편가입엔 약관 화면이 없었다 — 알바생처럼 여기서 동의를 받는다(12-15 검토)
    if (isNewUser) await showSignupConsentSheet(context, client: true);
    if (!mounted) return;

    if (isNewUser && appleGaveName == true) {
      // 이름은 서버가 Apple 이름으로 저장했고 위에서 userName에도 넣었다
      Navigator.pushNamedAndRemoveUntil(context, '/client_welcome', (_) => false);
    } else if (isNewUser) {
      // ✅ 신규: 담당자 이름 입력 화면으로(Apple이 이름을 안 줬으면 선택)
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ClientExtraInfoScreen(
            clientId: data['clientId'] as int,
            optional: appleGaveName == false,
          ),
        ),
      );
    } else {
      // 기존 회원: 바로 메인
      Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
    }
  }

  // ── 카카오 로그인 ────────────────────────────────────────────
  Future<void> _kakao() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final isInstalled = await kakao.isKakaoTalkInstalled();
      final token = isInstalled
          ? await kakao.UserApi.instance.loginWithKakaoTalk()
          : await kakao.UserApi.instance.loginWithKakaoAccount();
      final acquisition = await AcquisitionService.forSignup();

      final res = await http.post(
        Uri.parse('$baseUrl/api/client/social-login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'provider': 'kakao',
          'accessToken': token.accessToken,
          if (acquisition != null) 'acquisition': acquisition,
        }),
      );

      if (res.statusCode != 200) {
        _toast(jsonDecode(res.body)['message']?.toString() ?? '로그인하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
        return;
      }

      await _handleSocialResponse(jsonDecode(res.body));
    } catch (e) {
      if (!(e is kakao.KakaoClientException && e.reason == kakao.ClientErrorCause.cancelled)) _toast('카카오 로그인을 하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── 애플 로그인 (iOS 전용) ───────────────────────────────────
  String _randomNonce([int length = 32]) {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final rnd = Random.secure();
    return List.generate(length, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  String _sha256of(String input) =>
      sha256.convert(utf8.encode(input)).toString();

  Future<void> _apple() async {
    if (!Platform.isIOS) {
      _toast('Apple 로그인은 아이폰에서만 쓸 수 있어요.');
      return;
    }
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final rawNonce = _randomNonce();
      final nonce    = _sha256of(rawNonce);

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

      final fullName = [credential.givenName, credential.familyName]
          .where((e) => e != null && e.isNotEmpty)
          .join(' ');
      final acquisition = await AcquisitionService.forSignup();

      final res = await http.post(
        Uri.parse('$baseUrl/api/client/social-login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'provider': 'apple',
          'idToken':  identityToken,
          'rawNonce': rawNonce,
          'name':     fullName.isNotEmpty ? fullName : null,
          if (acquisition != null) 'acquisition': acquisition,
        }),
      );

      await _handleSocialResponse(jsonDecode(res.body), appleGaveName: fullName.isNotEmpty);
    } catch (e) {
      if (!(e is SignInWithAppleAuthorizationException && e.code == AuthorizationErrorCode.canceled)) _toast('Apple 로그인을 하지 못했어요. 잠시 뒤 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reviewLogin() async {
    final data = await showReviewLoginSheet(context, path: 'api/client/social-login');
    if (data != null) await _handleSocialResponse(data);
  }

  // ── 전화번호(PASS) ───────────────────────────────────────────
  void _goPhone() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SignupClientScreen()),
    );
  }

  // ── UI ───────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isIOS = Platform.isIOS;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.bgCard,
        appBar: AppBar(
          title: const Text('가입 방법 선택'),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '알바일주 시작하기',
                    style: TextStyle(
                      fontSize: AppFontSize.h2,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '가입하고 바로 공고를 올릴 수 있어요',
                    style: TextStyle(fontSize: AppFontSize.button, color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),

                  // 흰 카드로 한 번 더 감싸던 것 제거 — 버튼만
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 카카오
                        ElevatedButton.icon(
                          onPressed: _loading ? null : _kakao,
                          icon: const Icon(Icons.chat_bubble, size: 20, color: Color(0xFF191919)),
                          label: Text(_loading ? '처리 중...' : '카카오로 시작하기'),
                          style: _btnStyle(
                            bg: const Color(0xFFFFE812),
                            fg: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 애플 (iOS)
                        if (isIOS)
                          ElevatedButton.icon(
                            onPressed: _loading ? null : _apple,
                            icon: const Icon(Icons.apple, size: 22),
                            label: Text(_loading ? '처리 중...' : 'Apple로 시작하기'),
                            style: _btnStyle(bg: Colors.black),
                          ),
                        const SizedBox(height: 12),
                        // 휴대폰은 보조 — 카카오·애플 옆에 파란 버튼이 하나 더 있어 셋이 경쟁했다
                        AppGrayButton(
                          label: '휴대폰 번호로 시작하기',
                          icon: Icons.phone_iphone,
                          onPressed: _loading ? null : _goPhone,
                          height: 52,
                        ),
                      ],
                    ),

                  const SizedBox(height: 20),
                  const Text(
                    '공고를 올리면 지원자와 채팅으로 바로 이어져요',
                    style: TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  // 앱스토어 심사용(12-04 Guideline 2.1(a)) — 아이디·비밀번호는 서버에만
                  AppTextLink('아이디로 로그인', onPressed: _loading ? null : _reviewLogin, gray: true),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
