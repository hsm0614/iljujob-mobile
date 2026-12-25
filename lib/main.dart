import 'package:iljujob/data/services/ad_request_service.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart' show openApplicantsForJob;
import 'package:iljujob/presentation/screens/post_job/promotion_request_screen.dart';
import 'dart:convert';
import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app_links/app_links.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:iljujob/presentation/screens/plan_hub_screen.dart';
import 'presentation/screens/worker_screen/home_screen.dart';
import 'presentation/screens/client_screen/client_main_screen.dart';
import 'presentation/screens/signup_client_screen/signup_client_choice_screen.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'presentation/screens/signup_worker_screen/signup_worker_screen.dart';
import 'presentation/screens/signup_client_screen/signup_client_screen.dart';
import 'presentation/screens/PostJobScreen.dart';
import 'presentation/screens/post_job/edit_job_screen.dart';
import 'presentation/screens/worker_screen/home_my_page_screen.dart';
import 'presentation/screens/client_screen/client_my_page_screen.dart';
import 'presentation/screens/worker_screen/bookmarked_jobs_screen.dart';
import 'presentation/screens/mypagescreen/event_screen.dart';
import 'presentation/screens/mypagescreen/support_screen.dart';
import 'presentation/screens/mypagescreen/notice_screen.dart';
import 'presentation/screens/mypagescreen/inquiry_screen.dart';
import 'presentation/screens/mypagescreen/notification_screen.dart';
import 'presentation/screens/mypagescreen/faq_screen.dart';
import 'presentation/screens/mypagescreen/report_history_screen.dart';
import 'presentation/screens/client_screen/edit_client_profile_screen.dart';
import 'presentation/screens/worker_screen/edit_worker_profile_screen.dart';
import 'presentation/screens/worker_screen/applicant_list_screen.dart';
import 'presentation/screens/worker_screen/worker_profile_screen.dart';
import 'presentation/screens/client_screen/client_profile_screen.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/presentation/screens/client_screen/business_info_screen.dart';
import 'package:iljujob/presentation/screens/review_screen.dart';
import 'package:iljujob/presentation/screens/TermsListScreen.dart';
import 'package:iljujob/presentation/admin/admin_main_screen.dart';
import 'package:iljujob/presentation/admin/admin_user_list_screen.dart';
import 'package:iljujob/presentation/admin/admin_grant_pass_screen.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:iljujob/presentation/admin/admin_safe_company_screen.dart';
import 'package:iljujob/presentation/admin/admin_report_screen.dart';
import 'package:iljujob/presentation/admin/admin_event_write_screen.dart';
import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/data/services/fcm_token_payload.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/data/services/acquisition_service.dart';
import 'package:iljujob/data/services/install_tracker.dart';
import 'package:iljujob/data/services/appsflyer_attribution_service.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:iljujob/presentation/screens/mypagescreen/block_detail_screen.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import 'package:iljujob/presentation/screens/potrone_screen.dart';
import 'package:iljujob/data/services/dio_client.dart';
import 'package:upgrader/upgrader.dart';
import 'package:kakao_maps_flutter/kakao_maps_flutter.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:iljujob/presentation/screens/signup_worker_screen/signup_choice_screen.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:iljujob/presentation/screens/client_screen/worker_map_screen.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:iljujob/presentation/screens/worker_calendar_screen.dart';
import 'package:iljujob/presentation/screens/signup_client_screen/client_welcome_screen.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/screens/client_screen/nearby_workers_screen.dart';
import 'package:iljujob/config/api_headers.dart';
import 'package:iljujob/config/crashlytics_error_policy.dart';
import 'package:iljujob/presentation/screens/force_update_screen.dart';
import 'package:iljujob/presentation/vacancy/vacancy_recovery_screen.dart';
import 'package:iljujob/presentation/vacancy/vacancy_offers_screen.dart';
import 'package:iljujob/presentation/ari/ari_assignment_screen.dart';
import 'package:iljujob/presentation/contract/contract_change_screen.dart';
import 'package:iljujob/presentation/ari/ari_ask_sheet.dart' show showAriAskSheet;
import 'package:iljujob/presentation/ari/ari_hiring_screens.dart';
import 'package:iljujob/presentation/agent/job_rescue_screen.dart';
import 'package:iljujob/presentation/agent/regulars_screen.dart';
import 'package:iljujob/presentation/agent/ai_manager_screen.dart';

// ============================================================
// 전역 변수
// ============================================================
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// ============================================================
// Firebase 백그라운드 메시지 핸들러
// ============================================================
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  if (Platform.isIOS) {
    await _showNotification(message);
  }
}

// ============================================================
// 초기화 함수들
// ============================================================

Future<void> _initFirebaseAndAnalytics() async {
  await Firebase.initializeApp();
  await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);

  // 이미지/지도 타일처럼 프레임워크가 복구한 오류는 비정상 종료로 집계하지 않는다.
  FlutterError.onError = (details) {
    // 디버그판은 콘솔에도 — Crashlytics로만 보내면 화면이 안 그려져도 오류가 안 보였다(12-07 퍼널 점검)
    if (kDebugMode) FlutterError.presentError(details);
    if (isRecoverableFlutterError(details)) {
      FirebaseCrashlytics.instance.recordFlutterError(details);
      return;
    }
    FirebaseCrashlytics.instance.recordFlutterFatalError(details);
  };
  // 프레임워크 밖(비동기 등) 에러 → Crashlytics
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
}

Future<void> _initializeLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@drawable/ic_stat_iljui');
  final iosInit = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
    // 출근 전날 알림 [갈게요](#576). 서버 푸시는 aps.category로 이 카테고리를 단다.
    // 앱이 꺼져 있을 때 누른 건 ios/Runner/AppDelegate.swift가 직접 답한다
    notificationCategories: [
      DarwinNotificationCategory(_workD1Category, actions: [DarwinNotificationAction.plain(_workGoAction, '갈게요')]),
    ],
  );
  final initSettings = InitializationSettings(
    android: androidInit,
    iOS: iosInit,
  );
  await flutterLocalNotificationsPlugin.initialize(
    initSettings,
    onDidReceiveNotificationResponse: (response) async {
      if (response.actionId == _workGoAction) return _answerWorkGo(response.payload);
      await _handleLocalNotificationPayload(response.payload);
    },
    onDidReceiveBackgroundNotificationResponse: _onBackgroundNotificationAction,
  );
  unawaited(_flushNativePushActionTaps());

  final androidPlugin =
      flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'chat',
      '채팅 알림',
      description: '채팅 메시지 알림',
      importance: Importance.max,
      enableVibration: true,
      playSound: true,
    ),
  );
  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'basic_channel',
      '기본 알림',
      description: '일반 알림을 위한 채널',
      importance: Importance.max,
      enableVibration: true,
      playSound: true,
    ),
  );
}

void _setupWebViewPlatform() {
  if (WebViewPlatform.instance is! WebKitWebViewPlatform &&
      defaultTargetPlatform == TargetPlatform.iOS) {
    WebViewPlatform.instance = WebKitWebViewPlatform();
  }
  if (WebViewPlatform.instance is! AndroidWebViewPlatform &&
      defaultTargetPlatform == TargetPlatform.android) {
    WebViewPlatform.instance = AndroidWebViewPlatform();
  }
}

// ============================================================
// 유저 정보 관리
// ============================================================

Future<void> _hydrateUserInfo() async {
  final prefs = await SharedPreferences.getInstance();
  final token = await AuthenticatedHttpClient.accessToken();
  if (token.isEmpty || JwtDecoder.isExpired(token)) return;

  final userId = prefs.getInt('userId');
  final userPhone = prefs.getString('userPhone');
  if (userId != null && userPhone != null) return;

  try {
    final resp = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/user/me'),
    );
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      if (data['id'] != null) await prefs.setInt('userId', data['id']);
      if (data['phone'] != null)
        await prefs.setString('userPhone', data['phone']);
      if (data['name'] != null) await prefs.setString('userName', data['name']);
      debugPrint('✅ 유저 정보 보정 완료: id=${data['id']} phone=${data['phone']}');
    }
  } catch (e) {
    debugPrint('❌ 유저 정보 보정 실패: $e');
  }
}

Future<bool> _refreshAccessToken(SharedPreferences prefs) async {
  final token = await AuthenticatedHttpClient.accessToken();
  final refreshToken = prefs.getString('refreshToken');

  if (token.isEmpty || !JwtDecoder.isExpired(token)) return true;

  debugPrint('⛔️ accessToken 만료됨 → refresh-token 요청');

  if (refreshToken == null || refreshToken.isEmpty) {
    debugPrint('❌ refreshToken 없음');
    await AuthenticatedHttpClient.clearSession();
    return false;
  }

  final refreshed = await AuthenticatedHttpClient.refreshAccessToken();
  if (refreshed) {
    debugPrint('✅ 토큰 갱신 성공');
    return true;
  }

  debugPrint('🔥 토큰 갱신 실패');
  await AuthenticatedHttpClient.clearSession();
  return false;
}

// ============================================================
// FCM 토큰 관리
// ============================================================

/// authorized 뿐 아니라 provisional(iOS 조용한 알림 허용)도 발송 가능 상태다.
/// 이걸 authorized 로만 보면 provisional 사용자의 서버 토큰을 앱 켤 때마다 지워버린다.
bool _pushAllowed(AuthorizationStatus status) =>
    status == AuthorizationStatus.authorized ||
    status == AuthorizationStatus.provisional;

/// FCM 토큰 얻기.
/// iOS 는 APNS 토큰이 붙기 전에 getToken() 을 부르면 null 이거나 예외를 던진다.
/// 앱 시작 직후가 정확히 그 타이밍이고, 한 번 실패하면 onTokenRefresh 는
/// (토큰이 이미 발급돼 있어서) 다시 안 불린다 → 그 사용자는 영영 미저장이었다.
Future<String?> _resolveFcmToken() async {
  if (Platform.isIOS) {
    for (var i = 0; i < 5; i++) {
      try {
        final apns = await FirebaseMessaging.instance.getAPNSToken();
        if (apns != null && apns.isNotEmpty) break;
      } catch (e) {
        debugPrint('⚠️ APNS 토큰 조회 실패($i): $e');
      }
      await Future.delayed(Duration(milliseconds: 400 * (i + 1)));
    }
  }
  try {
    return await FirebaseMessaging.instance.getToken();
  } catch (e) {
    debugPrint('❌ FCM getToken 실패: $e');
    return null;
  }
}

/// 서버에 토큰 저장/삭제. 응답을 확인하고 한 번 재시도한다.
/// 예전엔 http.post 결과를 버려서 실패해도 아무도 몰랐다.
Future<bool> _postFcmToken(String? token, {bool delete = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final payload = buildFcmTokenPayload(
    userId: prefs.getInt('userId'),
    userPhone: prefs.getString('userPhone'),
    userType: prefs.getString('userType'),
    fcmToken: token,
    allowNullToken: delete,
  );
  if (payload == null) {
    debugPrint('⚠️ FCM 전송 생략: 유효한 로그인 정보 없음');
    return false;
  }

  final uri = Uri.parse('$baseUrl/api/user/update-token');
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      final res = await AuthenticatedHttpClient.postJson(uri, body: payload);
      if (res.statusCode == 200) {
        debugPrint(delete ? '✅ FCM 토큰 서버에서 삭제' : '✅ FCM 토큰 저장');
        return true;
      }
      debugPrint('⚠️ FCM 토큰 저장 실패 ${res.statusCode}: ${res.body}');
    } on AuthSessionExpiredException {
      // 세션이 끊긴 상태. 재시도해도 같으니 다음 로그인에 맡긴다.
      debugPrint('⚠️ FCM 토큰 저장 생략: 세션 만료');
      return false;
    } catch (e) {
      debugPrint('❌ FCM 토큰 전송 오류(${attempt + 1}/2): $e');
    }
    if (attempt == 0) await Future.delayed(const Duration(seconds: 2));
  }
  return false;
}

/// 알림 허용 상태 → 토큰 서버에 저장
Future<void> sendFcmTokenUnified() async {
  if (kIsWeb) return;

  try {
    if (Platform.isIOS) {
      // 여기서 requestPermission 을 부르면 가입 직후 이유 없이 OS 팝업이 뜬다.
      // 권한 요청은 widget/push_permission.dart 에서만 한다.
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      if (!_pushAllowed(settings.authorizationStatus)) {
        debugPrint('⚠️ iOS 알림 권한 없음 (${settings.authorizationStatus})');
        return;
      }
    }

    final fcm = await _resolveFcmToken();
    if (fcm == null || fcm.isEmpty) {
      debugPrint('❌ FCM 토큰 null — 저장 생략');
      return;
    }

    await _postFcmToken(fcm);
  } catch (e) {
    debugPrint('❌ FCM 토큰 전송 실패: $e');
  }
}

/// 알림 거부 상태 → 서버 토큰 NULL 처리
Future<void> _clearFcmToken() async {
  if (kIsWeb) return;
  await _postFcmToken(null, delete: true);
}

/// ✅ 알림 상태 동기화 (앱 시작 + 복귀 시 호출)
/// - 허용(authorized·provisional) → 토큰 갱신
/// - 거부(denied)               → 서버 토큰 삭제
/// - 미결정(notDetermined)      → 아무것도 안 함
///   권한 다이얼로그가 아직 안 끝난 순간에 삭제를 때리면 멀쩡한 토큰이 날아간다.
Future<void> syncNotificationStatus() async {
  if (kIsWeb) return;
  try {
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    final status = settings.authorizationStatus;

    if (_pushAllowed(status)) {
      await sendFcmTokenUnified();
      debugPrint('✅ 알림 허용($status) — 토큰 갱신');
    } else if (status == AuthorizationStatus.denied) {
      // Android 13+ 는 아직 묻지 않은 상태도 denied 로 준다. 그때 지우면 가입 때 저장한 토큰이
      // 첫 실행·복귀마다 날아갔다(11-10 실측: 10~11월 Android 신규 61%). 실제로 물어본 뒤에만 지운다.
      final asked = (await SharedPreferences.getInstance()).getBool('push_permission_asked') ?? false;
      if (Platform.isAndroid && !asked) {
        debugPrint('⏳ Android 알림 권한 아직 안 물음 — 토큰 그대로 둠');
        return;
      }
      await _clearFcmToken();
      debugPrint('🔕 알림 거부 — 서버 토큰 삭제');
    } else {
      debugPrint('⏳ 알림 권한 미결정 — 토큰 그대로 둠');
    }
  } catch (e) {
    debugPrint('❌ 알림 상태 동기화 실패: $e');
  }
}

Future<void> _sendFirstOpenIfNeeded() async {
  final prefs = await SharedPreferences.getInstance();
  final alreadySent = prefs.getBool('first_open_sent') ?? false;
  if (!alreadySent) {
    await FirebaseAnalytics.instance.logEvent(
      name: 'first_open_custom',
      parameters: {
        'platform': Platform.isIOS ? 'ios' : 'android',
        'app': 'iljujob',
      },
    );
    await prefs.setBool('first_open_sent', true);
  }
}

// ============================================================
// 알림 관련
// ============================================================

// ── 출근 전날 알림 [갈게요] (#576) ─────────────────────────────
// 서버 work_d1_reminder: data {confirmId, action: 'attend_yes', answerStatus}. 앱을 열지 않고 상태만 바꾼다.
// 안드로이드는 앱이 백그라운드면 FCM이 알림을 직접 그려 버튼이 없다(앱이 켜져 있을 때만 버튼).
const _workD1Category = 'WORK_D1';
const _workGoAction = 'work_go';

@pragma('vm:entry-point')
Future<void> _onBackgroundNotificationAction(NotificationResponse response) async {
  if (response.actionId != _workGoAction) return;
  DartPluginRegistrant.ensureInitialized();
  await _answerWorkGo(response.payload);
}

Future<void> _answerWorkGo(String? payload) async {
  Map data = const {};
  try {
    data = jsonDecode(payload ?? '') as Map;
  } catch (_) {}
  final confirmId = int.tryParse('${data['confirmId'] ?? ''}');
  final status = data['answerStatus'] == 'day_of_confirmed' ? 'day_of_confirmed' : 'day_before_confirmed';
  var ok = false;
  if (confirmId != null) {
    try {
      final r = await AuthenticatedHttpClient.patchJson(
        Uri.parse('$baseUrl/api/work-confirmation/$confirmId/status'),
        body: {'status': status, 'actorType': 'worker'},
      );
      ok = r.statusCode == 200 || r.statusCode == 409; // 409 = 이미 답했거나 지난 약속
    } catch (e) {
      debugPrint('❌ [갈게요] 실패: $e');
    }
  }
  ScreenAnalyticsService.instance.logEvent('push_action_tap', params: {
    'type': '${data['type'] ?? ''}', 'action': '${data['action'] ?? ''}', 'confirmId': confirmId, 'ok': ok ? 1 : 0});
  if (!ok) {
    // 답한 줄 알고 있으면 안 된다 — 실패를 알리고, 누르면 원래 알림처럼 채팅으로
    // 백그라운드 isolate에선 initialize 전이라 아이콘을 직접 준다
    await flutterLocalNotificationsPlugin.show(
      confirmId ?? 0,
      '출근 확인이 전해지지 않았어요',
      '눌러서 앱에서 [갈게요]를 다시 눌러 주세요.',
      const NotificationDetails(
        android: AndroidNotificationDetails('basic_channel', '기본 알림',
            icon: 'ic_stat_iljui', importance: Importance.max, priority: Priority.high),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
      payload: payload,
    ).catchError((_) {});
  }
}

/// iOS 네이티브(AppDelegate)가 앱을 안 열고 [갈게요]를 처리한 횟수 — 다음 실행 때 이벤트로 올린다
Future<void> _flushNativePushActionTaps() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final n = prefs.getInt('push_action_pending') ?? 0;
    if (n <= 0) return;
    await prefs.remove('push_action_pending');
    for (var i = 0; i < n; i++) {
      ScreenAnalyticsService.instance.logEvent('push_action_tap',
          params: {'type': 'work_d1_reminder', 'action': 'attend_yes', 'ok': 1, 'via': 'ios_native'});
    }
  } catch (_) {}
}

Future<void> _showNotification(RemoteMessage message) async {
  final notification = message.notification;
  if (notification == null) return;
  final workGo = message.data['action'] == 'attend_yes' && message.data['confirmId'] != null;

  final isChat =
      message.data['chatRoomId'] != null ||
      message.data['type'] == 'chat' ||
      message.data['type'] == 'chat_message' ||
      message.data['type'] == 'direct_message';
  final channelId = isChat ? 'chat' : 'basic_channel';
  final channelName = isChat ? '채팅 알림' : '기본 알림';

  await flutterLocalNotificationsPlugin.show(
    notification.hashCode,
    notification.title,
    notification.body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: '$channelName 채널',
        importance: Importance.max,
        priority: Priority.high,
        actions: workGo
            ? const [AndroidNotificationAction(_workGoAction, '갈게요', cancelNotification: true)]
            : null,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        categoryIdentifier: workGo ? _workD1Category : null,
      ),
    ),
    payload: jsonEncode(message.data),
  );
}

Future<void> _handleLocalNotificationPayload(String? payload) async {
  if (payload == null || payload.isEmpty) return;
  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return;
    final data = decoded.map((key, value) => MapEntry('$key', '$value'));
    await _handleNotificationData(data);
  } catch (e) {
    debugPrint('❌ 로컬 알림 payload 처리 실패: $e');
  }
}

/// 행사 모집처럼 우리 웹 페이지로 보내는 푸시 — route 에 albailju.co.kr 주소를 넣으면 앱 안 브라우저로 연다.
/// 다른 도메인은 열지 않는다(어드민 오입력·피싱 방지).
Future<bool> _openPushUrl(Map<String, dynamic> data) async {
  final uri = Uri.tryParse('${data['route'] ?? ''}');
  if (uri == null || uri.scheme != 'https' ||
      (uri.host != 'albailju.co.kr' && uri.host != 'www.albailju.co.kr')) {
    return false;
  }
  if (!await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
  return true;
}

Future<void> _openRepostNudge(NavigatorState? navigator, Map<String, dynamic> data) async {
  if (navigator == null) return;
  final jobId = int.tryParse('${data['jobId'] ?? ''}');
  try {
    final job = await JobService.fetchRepostSource(jobId: jobId);
    if (!navigator.mounted) return;
    if (job == null) {
      if (jobId == null) {
        // 가입 직후 첫 공고 안내도 예전부터 같은 type을 사용한다.
        navigator.pushNamed('/post_job');
      } else {
        ScaffoldMessenger.maybeOf(navigator.context)?.showSnackBar(
          const SnackBar(content: Text('지난 공고를 불러오지 못했어요. 내 공고에서 다시 선택해 주세요.')),
        );
      }
      return;
    }
    ScreenAnalyticsService.instance.logEvent(
      'client_repost_nudge_open',
      params: {'campaign': '${data['campaign'] ?? ''}', 'source_job_id': job.id},
    );
    navigator.pushNamed('/post_job', arguments: {'isRepost': true, 'existingJob': job});
  } catch (_) {
    if (!navigator.mounted) return;
    ScaffoldMessenger.maybeOf(navigator.context)?.showSnackBar(
      const SnackBar(content: Text('지난 공고를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.')),
    );
  }
}

/// 새 앱 알바생 출근 확인 푸시(12-08)는 채팅방 없이 route 'my_work'로 온다 → 알바생 '내 근무' 탭(0)
@visibleForTesting
int? workerTabForPush(Map<String, dynamic> data) => data['route'] == 'my_work' ? 0 : null;

/// 결원 복구 푸시 → 화면. 사장님: 취소·미응답 알림 → 대체 후보, 알바생: 제안·마감 → 받은 제안
bool _openVacancy(NavigatorState? nav, Map<String, dynamic> data) {
  final type = data['type'];
  // 아리 '말한 대로 바꿔 주기'(12-24 #2122): 사장님이 바꾼 계약서 근무 시간 → 알바생 확인·서명 화면
  final changeId = int.tryParse('${data['changeId'] ?? ''}');
  if (data['action'] == 'contract_change' && changeId != null) {
    nav?.push(MaterialPageRoute(builder: (_) => ContractChangeScreen(id: changeId)));
    return true;
  }
  final workerTab = workerTabForPush(data);
  if (workerTab != null) {
    nav?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => HomeScreen(initialTabIndex: workerTab)), (_) => false);
    return true;
  }
  if (type == 'vacancy_offer' || type == 'vacancy_closed') {
    nav?.pushNamed('/vacancy-offers');
    return true;
  }
  // 일주 매니저 2호: 지원 0명 공고 살리기
  final rescueJobId = int.tryParse('${data['jobId'] ?? ''}');
  if (type == 'job_rescue' && rescueJobId != null) {
    nav?.pushNamed('/job-rescue', arguments: rescueJobId);
    return true;
  }
  if (type == 'regulars_suggest' && rescueJobId != null) {
    nav?.pushNamed('/regulars', arguments: rescueJobId);
    return true;
  }
  // 아리(#419): 알바생 묻기·대신 근무 부탁·기록 정정 → 근무 한 건, 사장님 하루 묶음 → 근무 화면
  final ariId = int.tryParse('${data['assignmentId'] ?? ''}');
  // 묶음 2b: 늦음 알림(ari_late)도 근무 한 건 — [전화]·[대신 적기]·[대타]
  if ((type == 'ari_ask' || type == 'ari_replace_ask' || type == 'ari_correction' || type == 'ari_late' ||
          data['route'] == 'ari_assignment') &&
      ariId != null) {
    nav?.push(MaterialPageRoute(builder: (_) => AriAssignmentScreen(id: ariId)));
    return true;
  }
  // 일이 생긴 순간 알림(12-12 대표): 채팅 탭 위에 아리를 열고 그 질문에 바로 답하게 한다. 옛 앱은 아래 type대로 화면만 연다
  final ask = '${data['ask'] ?? ''}';
  if (ask.isNotEmpty && data['role'] == 'client' && nav != null) {
    nav.pushNamedAndRemoveUntil('/client_main', (_) => false, arguments: {'initialTabIndex': 3});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) showAriAskSheet(ctx, first: ask);
    });
    return true;
  }
  if (type == 'ari_owner_digest' || data['route'] == 'ari_home') {
    nav?.pushNamedAndRemoveUntil('/client_main', (_) => false, arguments: {'initialTabIndex': 1, 'workSubtab': 2}); // 근무 칸 출퇴근
    return true;
  }
  // 묶음 2b: 사장님 지원 알림 묶음 → 지원자 탭(공고별 지원자 카드 길이 맨 위)
  if (type == 'ari_hiring_digest') {
    nav?.pushNamedAndRemoveUntil('/client_main', (_) => false, arguments: {'initialTabIndex': 0});
    return true;
  }
  // 묶음 2b: 알바생 24시간 무응답 → 다른 공고 3개(지원은 그대로)
  if ((type == 'apply_no_reply_alt' || data['route'] == 'job_alternatives') && rescueJobId != null) {
    nav?.push(MaterialPageRoute(builder: (_) => AriAlternativesScreen(jobId: rescueJobId)));
    return true;
  }
  final confirmId = int.tryParse('${data['confirmId'] ?? ''}');
  // 미응답은 취소가 아니다. 채팅방이 있으면 일반 채팅 알림 경로를 사용한다.
  if (type == 'work_d1_no_answer' || type == 'work_no_response_warning') {
    if (data['chatRoomId'] != null || data['roomId'] != null) return false;
    nav?.pushNamed('/client_main', arguments: {'initialTabIndex': 1, 'workSubtab': 1});
    return true;
  }
  final recover = type == 'vacancy_auto_sent' ||
      (type == 'work_confirmation_cancelled' && data['vacancy'] == '1');
  if (recover && confirmId != null) {
    nav?.pushNamed('/vacancy-recovery', arguments: confirmId);
    return true;
  }
  return false;
}

Future<void> _handleNotificationData(Map<String, String> data) async {
  if (await _openPushUrl(data)) return;
  final type = data['type'];
  // nearby_job_alert도 공고 알림(서버가 jobId 포함) — 예전엔 new_nearby_job만 봐서 탭해도 안 열렸다
  if (type == 'new_nearby_job' ||
      type == 'custom_matched_job' ||
      type == 'nearby_job_alert') {
    await _handleJobNotification(RemoteMessage(data: data));
  } else if (type == 'inquiry') {
    navigatorKey.currentState?.pushNamed('/inquiry');
  } else if (type == 'ai_manager_trial') {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('userType') == 'client') {
      navigatorKey.currentState?.pushNamed('/ai-manager');
    }
  } else if (type == 'repost_nudge') {
    await _openRepostNudge(navigatorKey.currentState, data);
  } else if (type == 'job_closed' && data['role'] == 'client') {
    await _openRepostNudge(navigatorKey.currentState, data);
  } else if ((type == 'phone_interview_done' || type == 'phone_interview_offer' || type == 'phone_interview_missed') &&
      int.tryParse('${data['chatRoomId'] ?? data['roomId'] ?? ''}') != null) {
    // 12-16 시안: 전화 제안·결과·안 받음은 그 지원자 채팅방에서(카드 큰 버튼·답·띠). 지원자 탭엔 전화 버튼이 없다(Codex 사용성 v2 관문2·3)
    await openChatRoomById(int.parse('${data['chatRoomId'] ?? data['roomId']}'));
  } else if ((type == 'phone_interview_done' || type == 'phone_interview_offer' || type == 'phone_interview_missed') && data['jobId'] != null) {
    // offer(12-16): 꺼진 공고에 지원자 → 지원자 탭 그 공고, 머리 아래 [켜기] 줄이 바로 보인다
    // AI 전화 면접 끝 → 답은 지원자 줄에 있다(12-15 전체 오픈). 옛 앱은 chatRoomId 로 채팅방을 연다
    // 지원자 탭(0)에서 그 공고를 고른 채로 — 탭이 공고 목록을 읽은 뒤 고른다(663dcd5)
    openApplicantsForJob.value = int.tryParse('${data['jobId']}');
    navigatorKey.currentState?.pushNamedAndRemoveUntil('/client_main', (_) => false, arguments: {'initialTabIndex': 0});
  } else if (type == 'zero_applicant_care') {
    navigatorKey.currentState?.pushNamed('/post_job');
  } else if (type == 'web_sub_expiring') {
    // 웹·안드로이드 구독 끝나기 3일 전·당일(12-15 웹 1540, 서버는 대표 승인 뒤 켬) → 구독 화면
    navigatorKey.currentState?.pushNamed('/subscription/manage', arguments: 'push_web_sub_expiring');
  } else if (type == 'urgent_not_sent') {
    // 긴급 호출로 올리고 아무에게도 안 보냈을 때 — 후보 고르는 화면으로 바로
    navigatorKey.currentState?.pushNamed('/nearby-workers', arguments: <String, dynamic>{...data});
  } else if (type == 'ad_request_review') {
    // 채용 홍보 검수 결과 — 내 신청이 맨 위에 보이는 화면으로
    if (navigatorKey.currentState case final nav?) openAds(nav, mine: true);
  } else if (_openVacancy(navigatorKey.currentState, data)) {
    // 결원 복구 화면으로 열었다
  } else if (data['chatRoomId'] != null || data['roomId'] != null) {
    // 채팅 초대·동의 결과 푸시는 예전 서버가 roomId 로만 보냈다(눌러도 안 열렸음).
    await _handleChatNotification(RemoteMessage(data: data));
    await _offerAriClosing(data);
  }
}

/// 묶음 2b: 시범 가게 사장님이 '근무를 수락했어요'를 누르면 채팅방 위에 '나머지 N명에게 마감 안내' 시트(보낼 사람이 있을 때만)
Future<void> _offerAriClosing(Map<String, dynamic> data) async {
  final jobId = int.tryParse('${data['jobId'] ?? ''}');
  final nav = navigatorKey.currentState;
  if (data['type'] != 'work_confirmation_accepted' || jobId == null || nav == null) return;
  await maybeOfferAriClosing(nav.context, jobId);
}

Future<void> _handleJobNotification(RemoteMessage message) async {
  final jobIdStr = message.data['jobId'];
  if (jobIdStr == null) return;
  final jobId = int.tryParse(jobIdStr);
  if (jobId == null) return;

  final token = await AuthenticatedHttpClient.accessToken();
  final job = await JobService.fetchJobByIdWithToken(jobId, token);
  if (job == null) return;

  navigatorKey.currentState?.push(
    MaterialPageRoute(builder: (_) => JobDetailScreen(job: job, source: 'push', campaign: message.data['campaign']?.toString())),
  );
}

Future<void> _handleChatNotification(RemoteMessage message, {bool workReview = false, bool propose = false}) async {
  final data = message.data;
  final chatRoomId = int.tryParse(data['chatRoomId'] ?? data['roomId'] ?? '');

  if (chatRoomId == null) {
    debugPrint('❌ chatRoomId 누락');
    return;
  }

  try {
    final resp = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/chat/detail/$chatRoomId'),
    );

    if (resp.statusCode == 200) {
      final body = jsonDecode(resp.body);
      final jobInfo = Map<String, dynamic>.from(body['jobInfo'] ?? body);
      // '계약서도 바로'(hire_contract) → 채팅방에서 그 약속의 [계약서 보내기]를 바로 연다 (#576)
      if (data['action'] == 'contract_compose') jobInfo['_openContractFor'] = data['confirmId'];
      if (workReview) {
        jobInfo['_ariWorkReview'] = true;
        jobInfo['_ariPropose'] = propose;
      }
      navigatorKey.currentState?.pushNamed(
        '/chat-room',
        arguments: {
          'chatRoomId': chatRoomId,
          'jobInfo': jobInfo,
        },
      );
    } else if (resp.statusCode == 401 || resp.statusCode == 403) {
      debugPrint('❌ 권한 오류(${resp.statusCode})');
    } else {
      debugPrint('❌ jobInfo 조회 실패(${resp.statusCode})');
    }
  } catch (e) {
    debugPrint('❌ 알림 클릭 처리 중 예외: $e');
  }
}

/// 웹 앱 안내 화면의 "앱에서 이 공고 열기" — albailju://job/{id}.
/// 로그인 전이면 기억해 뒀다가 구직자 홈이 열릴 때 연다(openPendingJobLink).
/// albailju://callback(결제 복귀)은 웹뷰가 처리하므로 여기선 무시한다.
int? _pendingJobLinkId;

Future<void> _openJobLink(Uri uri) async {
  await AcquisitionService.captureDeepLink(uri);
  if (uri.scheme == 'albailju' && uri.host == 'ai-trial') return _openAiTrialLink();
  // 사장님 출퇴근 QR을 휴대폰 카메라로 찍으면 albailju://ari/punch?qr=… 로 열린다(#419)
  if (uri.scheme == 'albailju' && uri.host == 'ari') return openAriQrLink(navigatorKey.currentState, uri);
  if (uri.scheme != 'albailju' || uri.host != 'job') return;
  final id = int.tryParse(uri.pathSegments.isEmpty ? '' : uri.pathSegments.first);
  if (id == null) return;
  // 사장님이 퍼뜨린 링크(#462) — 이 공고에 지원하면 apply_channel로 남긴다(로그인 뒤 열려도 유지)
  final src = uri.queryParameters['src'] ?? '';
  if (RegExp(r'^owner_share_[a-z]{1,12}$').hasMatch(src)) JobDetailScreen.linkSrc['$id'] = src;
  final token = await AuthenticatedHttpClient.accessToken();
  if (token.isEmpty) {
    _pendingJobLinkId = id;
    return;
  }
  final job = await JobService.fetchJobByIdWithToken(id, token);
  if (job == null) {
    final ctx = navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('마감됐거나 삭제된 공고예요')),
      );
    }
    return;
  }
  navigatorKey.currentState?.push(
    MaterialPageRoute(builder: (_) => JobDetailScreen(job: job, source: 'share')),
  );
}

/// 로그인·가입 직후 구직자 홈에서 부른다 — 링크로 들어왔던 공고로 이어 준다.
Future<void> openPendingJobLink() async {
  final id = _pendingJobLinkId;
  if (id == null) return;
  _pendingJobLinkId = null;
  await _openJobLink(Uri.parse('albailju://job/$id'));
}

/// 앱스토어 인앱 이벤트 '사장님 AI 자동화 무료 체험'(3.0.34 제출) — albailju://ai-trial → 아리(옛 AI 일주 매니저).
/// 사장님 로그인이 아니면 사장님 로그인 화면을 띄우고, 로그인 뒤 사장님 메인에서 이어 연다(openPendingAiTrial).
bool _pendingAiTrial = false;

Future<void> _openAiTrialLink() async {
  final prefs = await SharedPreferences.getInstance();
  final token = await AuthenticatedHttpClient.accessToken();
  if (token.isNotEmpty && prefs.getString('userType') == 'client') {
    navigatorKey.currentState?.pushNamed('/ai-manager');
    return;
  }
  _pendingAiTrial = true;
  navigatorKey.currentState?.push(
    MaterialPageRoute(builder: (_) => const SignupClientChoiceScreen()),
  );
}

/// 사장님 로그인·가입 직후 사장님 메인에서 부른다.
void openPendingAiTrial() {
  if (!_pendingAiTrial) return;
  _pendingAiTrial = false;
  navigatorKey.currentState?.pushNamed('/ai-manager');
}

/// 홈 카드 등에서 채팅방 열기 — 푸시 탭과 같은 경로(상세 조회 후 이동).
Future<void> openChatRoomById(int chatRoomId, {bool workReview = false, bool propose = false}) =>
    _handleChatNotification(RemoteMessage(data: {'chatRoomId': '$chatRoomId'}), workReview: workReview, propose: propose);

/// 푸시 오픈 계측.
/// 서버는 발송만 기록하고 있어서 "어떤 캠페인이 실제로 앱을 열게 했나"를 알 수 없었다.
/// campaign 이 없는 트랜잭션 푸시(채팅 등)는 type 으로 대신 집계한다.
void _logPushOpen(Map<String, dynamic> data, String openedFrom) {
  final campaign = data['campaign']?.toString();
  final type = data['type']?.toString();
  if ((campaign == null || campaign.isEmpty) &&
      (type == null || type.isEmpty)) {
    return;
  }
  ScreenAnalyticsService.instance.logEvent(
    'push_open',
    params: {
      'campaign': (campaign != null && campaign.isNotEmpty) ? campaign : type,
      if (type != null) 'push_type': type,
      if (data['jobId'] != null) 'job_id': data['jobId'].toString(),
      'opened_from': openedFrom,
    },
  );
}

Future<void> _handleInitialMessage(
  SharedPreferences prefs,
  String userType,
) async {
  final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
  if (initialMessage == null) return;

  // 앱이 완전히 꺼진 상태에서 푸시로 켠 경우
  _logPushOpen(initialMessage.data, 'terminated');

  final navigator = navigatorKey.currentState;
  if (navigator == null) return;

  final type = initialMessage.data['type'];

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (await _openPushUrl(initialMessage.data)) return;
    if (type == 'new_nearby_job' ||
        type == 'custom_matched_job' ||
        type == 'nearby_job_alert') {
      final jobId = int.tryParse(initialMessage.data['jobId'] ?? '');
      if (jobId != null) {
        final token = await AuthenticatedHttpClient.accessToken();
        final job = await JobService.fetchJobByIdWithToken(jobId, token);
        if (job != null) {
          navigator.push(
            MaterialPageRoute(builder: (_) => JobDetailScreen(job: job, source: 'push',
                campaign: initialMessage.data['campaign']?.toString())),
          );
        }
      }
    } else if (type == 'inquiry') {
      navigator.pushNamed('/inquiry');
    } else if (userType == 'client' && type == 'ai_manager_trial') {
      navigator.pushNamed('/ai-manager');
    } else if (userType == 'client' && type == 'repost_nudge') {
      await _openRepostNudge(navigator, initialMessage.data);
    } else if (userType == 'client' && type == 'job_closed') {
      await _openRepostNudge(navigator, initialMessage.data);
    } else if (userType == 'client' && type == 'zero_applicant_care') {
      navigator.pushNamed('/post_job');
    } else if (userType == 'client' && type == 'web_sub_expiring') {
      navigator.pushNamed('/subscription/manage', arguments: 'push_web_sub_expiring');
    } else if (type == 'urgent_not_sent') {
      navigator.pushNamed('/nearby-workers', arguments: <String, dynamic>{...initialMessage.data});
    } else if (userType == 'client' && type == 'ad_request_review') {
      openAds(navigator, mine: true);
    } else if (_openVacancy(navigator, initialMessage.data)) {
      // 결원 복구 화면으로 열었다
    } else if (initialMessage.data['chatRoomId'] != null ||
        initialMessage.data['roomId'] != null) {
      final homeWithChatTab =
          userType == 'client'
              ? const ClientMainScreen(initialTabIndex: 3)
              : const HomeScreen(initialTabIndex: 3);
      navigator.push(MaterialPageRoute(builder: (_) => homeWithChatTab));
      // 상세 조회로 연다 — 푸시 데이터만으로 만든 jobInfo 엔 먼저 연락 수락 버튼 정보가 없다.
      await _handleChatNotification(initialMessage);
      await _offerAriClosing(initialMessage.data);
    }
  });
}

// ============================================================
// 강제 업데이트 체크
// ============================================================
Future<Widget?> _checkForceUpdate() async {
  try {
    final resp = await http
        .get(Uri.parse('$baseUrl/api/version'), headers: appHeaders)
        .timeout(const Duration(seconds: 5));
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      if (data['force_update'] == true) {
        return ForceUpdateScreen(
          iosUrl:
              data['ios_url'] ?? 'https://apps.apple.com/kr/app/id6748399207',
          androidUrl:
              data['android_url'] ??
              'https://play.google.com/store/apps/details?id=kr.co.iljujob',
        );
      }
    }
  } catch (_) {}
  return null;
}

// ============================================================
// 시작 화면 결정
// ============================================================
Widget _determineStartScreen({
  required bool hasSeenOnboarding,
  required String? userPhone,
  required int? userId,
  required String token,
  required String userType,
}) {
  if (!hasSeenOnboarding) return const OnboardingScreen();
  if (userPhone == null && userId == null) return const OnboardingScreen();
  if (token.isNotEmpty) {
    return userType == 'client' ? const ClientMainScreen() : const HomeScreen();
  }
  return const OnboardingScreen();
}

// ============================================================
// main 함수
// ============================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 갤럭시 아래 버튼 줄까지 앱이 그린다 — 검은 띠 없이 (app_theme.dart AppTheme.systemUi)
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.systemUi);
  unawaited(AppsFlyerAttributionService.initialize());
  AcquisitionService.capturePlayInstallReferrer();
  unawaited(InstallTracker.report());
  debugPrint('🚀 [main.dart] Flutter 바인딩 초기화 완료');

  kakao.KakaoSdk.init(
    nativeAppKey: 'f1091d43764e475154945e49f2aec294',
    loggingEnabled: true,
  );
  initializeDio();
  await KakaoMapsFlutter.init('f1091d43764e475154945e49f2aec294');

  _setupWebViewPlatform();

  final upgrader = Upgrader(
    countryCode: 'KR',
    messages: UpgraderMessagesKo(),
    durationUntilAlertAgain: const Duration(days: 3),
  );

  await initializeDateFormatting('ko', null);
  await _initializeLocalNotifications();
  await _initFirebaseAndAnalytics();
  await initAppMeta();

  // 알림 권한은 앱 시작 때 묻지 않는다 — widget/push_permission.dart 참고.
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  final prefs = await SharedPreferences.getInstance();
  await Future.delayed(const Duration(milliseconds: 300));

  await _refreshAccessToken(prefs);
  await _hydrateUserInfo();

  // ⚠️ 리스너 등록은 로그인 정보 복원(_hydrateUserInfo) 뒤여야 한다.
  // 앞에 두면 앱 시작 직후 발화한 refresh 가 prefs 가 비어 있는 채로
  // sendFcmTokenUnified 를 불러 '로그인 정보 없음'으로 조용히 버려졌다.
  FirebaseMessaging.instance.onTokenRefresh.listen((_) async {
    await _sendFirstOpenIfNeeded();
    await sendFcmTokenUnified();
  });

  final hasSeenOnboarding = prefs.getBool('hasSeenOnboarding') ?? false;
  final refreshedToken = await AuthenticatedHttpClient.accessToken();
  final refreshedUserType = prefs.getString('userType') ?? 'worker';
  final refreshedUserPhone = prefs.getString('userPhone');
  final refreshedUserId = prefs.getInt('userId');

  // ✅ 앱 시작 시 알림 상태 동기화
  await syncNotificationStatus();

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    _showNotification(message);
  });

  FirebaseMessaging.onMessageOpenedApp.listen((message) async {
    // 백그라운드에 있던 앱을 푸시로 되살린 경우
    _logPushOpen(message.data, 'background');
    await _handleNotificationData(
      message.data.map((key, value) => MapEntry(key, value.toString())),
    );
  });

  final startScreen = _determineStartScreen(
    hasSeenOnboarding: hasSeenOnboarding,
    userPhone: refreshedUserPhone,
    userId: refreshedUserId,
    token: refreshedToken,
    userType: refreshedUserType,
  );

  final forceUpdateScreen = await _checkForceUpdate();

  runApp(
    MyApp(startScreen: forceUpdateScreen ?? startScreen, upgrader: upgrader),
  );

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await _maybeShowUpgradeDialog(upgrader);
  });

  // 콜드 스타트 링크도 이 스트림으로 온다(app_links 6). 첫 화면이 뜬 뒤 구독
  WidgetsBinding.instance.addPostFrameCallback((_) {
    AppLinks().uriLinkStream.listen(_openJobLink);
  });

  await _handleInitialMessage(prefs, refreshedUserType);
}

// ============================================================
// MyApp 위젯 — ✅ StatefulWidget으로 변경 (생명주기 감지)
// ============================================================
class MyApp extends StatefulWidget {
  final Widget startScreen;
  final Upgrader upgrader;

  const MyApp({super.key, required this.startScreen, required this.upgrader});

  // ponytail: 작은 화면의 고정 높이 영역을 고려해 시스템 글자 크기는 1.3배까지 적용한다.
  static Widget applyTextScale(BuildContext context, Widget? child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: child ?? const SizedBox.shrink(),
    );
  }

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 앱 첫 실행(콜드 스타트) 시 접속 점수 기록
    WidgetsBinding.instance.addPostFrameCallback((_) => _recordAppOpen());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ✅ 앱 복귀할 때마다 알림 상태 동기화
  // 알림 켜면 토큰 갱신, 끄면 서버 토큰 삭제
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncNotificationStatus();
      _recordAppOpen();
    }
  }

  Future<void> _recordAppOpen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = await AuthenticatedHttpClient.accessToken();
      final userType = prefs.getString('userType') ?? '';
      if (token.isEmpty || userType != 'worker') return;
      await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/worker/app-open'),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: '알바일주',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.theme,
      themeMode: ThemeMode.light, // 시스템 다크를 따라가지 않는다
      builder: MyApp.applyTextScale,
      navigatorObservers: [
        // 이름 없는 화면('(not set)' 11,807회)과 탭 바탕 '/'(11,073회)는 세지 않는다 — 28일 기록의 절반이 이름 없이 쌓여
        // 어떤 화면인지 몰랐다(11-03). 탭 화면은 각자 logScreenView('worker_home' 등)로 이름을 남긴다
        FirebaseAnalyticsObserver(
          analytics: FirebaseAnalytics.instance,
          routeFilter: (route) {
            final name = route?.settings.name;
            return route is PageRoute && name != null && name.isNotEmpty && name != '/';
          },
        ),
      ],
      home: widget.startScreen,
      routes: {
        '/admin': (context) => const AdminMainScreen(),
        '/admin_users': (context) => const AdminUserListScreen(),
        '/admin_grant_pass': (context) => const AdminGrantPassScreen(),
        '/admin_safe_company': (context) => const AdminSafeCompanyScreen(),
        '/admin_report': (context) => const AdminReportScreen(),
        '/admin_event_write': (context) => const EventWriteScreen(),
        '/onboarding': (context) => const OnboardingScreen(),
        '/home': (context) => const HomeScreen(),
        '/signup_worker': (context) => const SignupWorkerScreen(),
        '/signup_client': (context) => const SignupClientScreen(),
        '/post_job': (context) => const PostJobScreen(),
        '/client_main': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          int initialTabIndex = 2;
          if (args is Map && args['initialTabIndex'] is int) {
            initialTabIndex = args['initialTabIndex'];
          }
          final sub = args is Map && args['workSubtab'] is int ? args['workSubtab'] as int : null;
          return ClientMainScreen(initialTabIndex: initialTabIndex, workSubtab: sub);
        },
        '/edit_job': (context) => const EditJobScreen(),
        '/mypage': (context) => const WorkerMyPageScreen(),
        '/client-mypage': (context) => const ClientMyPageScreen(),
        '/ai-manager': (context) => const AiManagerScreen(),
        '/bookmarked-jobs': (context) => const BookmarkedJobsScreen(),
        '/notices': (context) => const NoticeListScreen(),
        '/events': (context) => const EventScreen(),
        '/support': (context) => const SupportScreen(),
        '/promotion': (context) => const PromotionRequestScreen(),
        '/inquiry': (context) => const InquiryScreen(),
        '/faq': (context) => const FaqScreen(),
        '/report-history': (context) => const ReportHistoryScreen(),
        '/applicants': (context) => const ApplicantListScreen(),
        '/client_business_info': (context) => const ClientBusinessInfoScreen(),
        '/review': (context) => ReviewScreenRouter(),
        // 이용권 구매·구독 플랜·구독 관리 → '내 이용권·구독' 한 화면(가격 V4, 12-05). 옛 주소는 그대로 받는다
        '/purchase-pass': (context) => PlanHubScreen(
          source: ModalRoute.of(context)?.settings.arguments as String? ?? 'purchase_pass',
          initialPick: 'pass',
        ),
        '/blocked-users': (context) => const BlockedUserListScreen(),
        '/worker_map': (context) => const WorkerMapScreen(),
        '/client_welcome': (context) => const ClientWelcomeScreen(),
        '/portone-payment': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          if (args == null || args is! Map<String, dynamic>) {
            return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          }
          return PortonePaymentScreen(
            count: args['count'],
            companyName: args['companyName'],
            companyPhone: args['companyPhone'],
          );
        },
        '/subscribe': (context) => PlanHubScreen(
          source: ModalRoute.of(context)?.settings.arguments as String? ?? 'subscribe',
          initialPick: 'many',
        ),
        '/nearby-workers': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          if (args == null || args is! Map<String, dynamic>) {
            return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          }
          int toInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
          return NearbyWorkersScreen(
            jobId: toInt(args['jobId']),
            clientId: toInt(args['clientId']),
            jobTitle: args['jobTitle']?.toString() ?? '',
          );
        },
        '/subscription/manage': (context) => PlanHubScreen(
          source: ModalRoute.of(context)?.settings.arguments as String? ?? 'subscription_manage',
        ),
        '/vacancy-offers': (_) => const VacancyOffersScreen(),
        '/regulars': (context) {
          final id = ModalRoute.of(context)?.settings.arguments;
          if (id is! int) return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          return RegularsScreen(jobId: id);
        },
        '/job-rescue': (context) {
          final id = ModalRoute.of(context)?.settings.arguments;
          if (id is! int) return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          return JobRescueScreen(jobId: id);
        },
        '/vacancy-recovery': (context) {
          final id = ModalRoute.of(context)?.settings.arguments;
          if (id is! int) return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          return VacancyRecoveryScreen(confirmId: id);
        },
        '/job-detail': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          if (args == null || args is! Job) {
            return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          }
          return JobDetailScreen(job: args);
        },
        '/worker-profile': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          if (args == null || args is! int) {
            return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          }
          return WorkerProfileScreen(workerId: args);
        },
        '/client-profile': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          if (args == null || args is! int) {
            return const Scaffold(body: Center(child: Text('잘못된 접근입니다.')));
          }
          return ClientProfileScreen(clientId: args);
        },
        '/signup-choice': (context) => const SignupChoiceScreen(),
        '/edit_profile': (context) => const EditClientProfileScreen(),
        '/edit_profile_worker': (_) => const EditWorkerProfileScreen(),
        '/notifications': (context) => const NotificationSettingsScreen(),
        '/terms-list': (context) => const TermsListScreen(),
        '/worker-calendar': (_) => const WorkerCalendarScreen(),
      },
      onGenerateRoute: (settings) {
        if (settings.name == '/chat-room') {
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
            builder:
                (context) => ChatRoomScreen(
                  chatRoomId: args['chatRoomId'],
                  jobInfo: args['jobInfo'],
                ),
          );
        }
        return MaterialPageRoute(
          builder:
              (_) =>
                  const Scaffold(body: Center(child: Text('페이지를 찾을 수 없어요.'))),
        );
      },
    );
  }
}

// ============================================================
// 한국어 업데이트 메시지
// ============================================================
class UpgraderMessagesKo extends UpgraderMessages {
  @override
  String get title => '업데이트 안내';
  @override
  String get body => '새 버전이 공개되었습니다. 지금 업데이트하시겠어요?';
  @override
  String get prompt => '스토어로 이동';
  @override
  String get buttonTitleIgnore => '나중에';
  @override
  String get buttonTitleLater => '다음에';
  @override
  String get releaseNotes => '변경사항';
}

bool _upgradeDialogShown = false;

Future<void> _maybeShowUpgradeDialog(Upgrader upgrader) async {
  if (_upgradeDialogShown) return;
  _upgradeDialogShown = true;

  try {
    await upgrader.initialize();
    final shouldDisplay = upgrader.shouldDisplayUpgrade();
    if (!shouldDisplay) return;

    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;

    const force = false;

    await showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      isDismissible: !force,
      enableDrag: !force,
      builder: (_) => PopScope(
        canPop: !force,
        child: _AlbailjuUpgradeDialog(upgrader: upgrader, force: force),
      ),
    );
  } catch (e) {
    debugPrint('❌ 업그레이드 모달 체크 실패: $e');
  }
}

class _AlbailjuUpgradeDialog extends StatelessWidget {
  final Upgrader upgrader;
  final bool force;
  const _AlbailjuUpgradeDialog({required this.upgrader, required this.force});

  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: '업데이트가 있어요',
      subtitle: force
          ? '안정적인 이용을 위해 최신 버전으로 업데이트가 필요합니다.'
          : '더 빠르고 편해진 알바일주를 써보세요.',
      closeButton: false,
      body: _ReleaseNotesBox(text: upgrader.releaseNotes),
      bottom: Row(
        children: [
          Expanded(
            child: AppGrayButton(
              onPressed: force ? null : () => Navigator.pop(context),
              height: 48,
              label: force ? '필수 업데이트' : '나중에',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: AppPrimaryButton(
              onPressed: () async {
                await upgrader.sendUserToAppStore();
                if (!force && context.mounted) Navigator.pop(context);
              },
              height: 48,
              label: '업데이트하기',
            ),
          ),
        ],
      ),
    );
  }
}

class _ReleaseNotesBox extends StatelessWidget {
  final String? text;
  const _ReleaseNotesBox({this.text});

  @override
  Widget build(BuildContext context) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        t,
        style: const TextStyle(
          fontSize: AppFontSize.meta,
          height: 1.35,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
