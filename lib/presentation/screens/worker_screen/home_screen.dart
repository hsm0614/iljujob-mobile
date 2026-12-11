import 'package:iljujob/widget/referral_ask_sheet.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/services/job_service.dart';
import 'job_detail_screen.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'home_main_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';
import '../../chat/chat_list_screen.dart';
import 'home_my_page_screen.dart';
import '../../../config/constants.dart';
import 'package:iljujob/data/services/promo_service.dart';
import 'package:iljujob/data/models/promo_model.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/widget/recommended_section.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/presentation/ari/worker_work_tab.dart';
import 'package:iljujob/presentation/ari/ari_todo_bubble.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart'; // 할 일 띠(게스트는 불러오기 실패로 안 보임)
import 'package:iljujob/widget/push_permission.dart';
import 'package:iljujob/widget/worker_consent_sheet.dart';
import 'package:iljujob/data/services/ari_ask_service.dart';
import 'package:iljujob/main.dart'; // sendFcmTokenUnified

class HomeScreen extends StatefulWidget {
  final int initialTabIndex;
  // 탭 순서: 0 캘린더 · 1 내 활동 · 2 홈 · 3 채팅 · 4 마이 (4탭 시도 후 롤백 2026-10-16)
  const HomeScreen({super.key, this.initialTabIndex = 2});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 2;
  bool _homeOpened = false;
  late final Widget _homeMainScreen;
  int unreadCount = 0;
  String userPhone = '';
  String userType = 'worker';
  Timer? _unreadTimer;
  IO.Socket? socket;

  bool _promoShownThisSession = false;
  late final PromoService promoService = PromoService(baseUrl);
  late final AiApi _aiApi = AiApi(baseUrl);

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialTabIndex;
    _homeOpened = _selectedIndex == 2;
    _homeMainScreen = HomeMainScreen(onAiRecommend: _openRecommendSheet);
    _initializeHomeScreen();
    WidgetsBinding.instance.addPostFrameCallback((_) => openPendingJobLink());
    // 앱이 켜져 있을 때 오는 푸시는 main.dart 가 한 번만 띄운다(탭하면 열 화면 정보 포함).
    // 여기서도 띄우면 같은 id 로 덮어써 탭해도 아무 데도 안 갔다.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeShowPromoIfHomeTab(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingApplyJob());
    // 알림 권한 안내 — 공고 상세까지 안 가는 신규가 많아 홈에서도 한 번 묻는다.
    // 다른 화면·팝업이 위에 떠 있으면(지원 이어가기·프로모) 건너뛰고 다음 기회(공고 상세)에 맡긴다.
    Future.delayed(const Duration(milliseconds: 1500), () async {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      // 가입 직후 첫 홈: '어디서 알게 되셨어요?' 한 번(#696). 답하면 이번엔 다른 안내를 겹치지 않는다.
      final asked = await maybeShowReferralAsk(context);
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (asked) {
        await prefs.remove('worker_first_home_skip_primer');
        return;
      }
      if (prefs.getBool('worker_first_home_skip_primer') ?? false) {
        await prefs.remove('worker_first_home_skip_primer');
        return; // 빈 목록에는 기존 알림 배너가 있으므로 안내 시트를 겹치지 않는다.
      }
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      // 위치·광고성 정보 동의가 없으면 그것부터(알림 권한도 같이 묻는다). 보여줬으면 이번엔 끝.
      if (await maybeShowNearbyConsentSheet(context)) return;
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      maybeShowPushPrimer(
        context,
        source: 'home_primer',
        title: '근처에 새 일급 공고가 올라오면\n바로 알려드릴까요?',
      );
    });
  }

  /// 비로그인 상태에서 '지원하기'를 누르고 가입했다면 그 공고로 돌려보낸다 (한 번만)
  Future<void> _openPendingApplyJob() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(JobDetailScreen.pendingApplyJobKey);
    if (id == null) return;
    await prefs.remove(JobDetailScreen.pendingApplyJobKey);
    try {
      final job = await JobService.fetchJobById(id);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _unreadTimer?.cancel();
    socket?.disconnect();
    super.dispose();
  }

  Future<void> _maybeShowPromoIfHomeTab() async {
    if (_selectedIndex != 2) return;
    if (_promoShownThisSession) return;
    if (!mounted) return;
    final promo = await promoService.fetchPromo(
      platform:
          Theme.of(context).platform == TargetPlatform.iOS ? 'ios' : 'android',
      userType: userType,
    );
    if (promo == null) return;
    final should = await promoService.shouldShow(promo);
    if (!should) return;
    _promoShownThisSession = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showPromoDialogFromRemote(promo);
    });
  }

  void _showPromoDialogFromRemote(PromoConfig p) {
    bool dontShow = false;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        final size = MediaQuery.of(ctx).size;
        final dialogWidth = (size.width - 48).clamp(320.0, 431.0);
        final imageHeight = dialogWidth * (p.imageH / p.imageW);
        return StatefulBuilder(
          builder:
              (context, setState) => Dialog(
                elevation: 8,
                backgroundColor: AppColors.bgCard,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      child: SizedBox(
                        width: dialogWidth,
                        height: imageHeight,
                        child: Image.network(
                          p.imageUrl,
                          cacheWidth: 1080,
                          fit: BoxFit.cover,
                          loadingBuilder:
                              (c, child, progress) =>
                                  progress == null
                                      ? child
                                      : const Center(
                                        child: CircularProgressIndicator(),
                                      ),
                          errorBuilder:
                              (c, e, s) =>
                                  const Center(child: Icon(Icons.broken_image)),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: dontShow,
                            onChanged:
                                (v) => setState(() => dontShow = v ?? false),
                          ),
                          Expanded(
                            child: Text(
                              p.checkboxLabel,
                              style: const TextStyle(fontSize: AppFontSize.button),
                            ),
                          ),
                          if (p.deeplink != null)
                            AppTextLink(
                              p.ctaLabel,
                              onPressed: () async {
                                if (dontShow) await promoService.snooze(p);
                                if (!context.mounted) return;
                                Navigator.pop(context);
                                await _openDeeplink(p.deeplink!);
                              },
                            ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: AppPrimaryButton(
                              height: 44,
                              onPressed: () async {
                                if (dontShow) await promoService.snooze(p);
                                if (!context.mounted) return;
                                Navigator.pop(context);
                              },
                              label: '닫기',
                            ),
                          ),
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

  Future<void> _openDeeplink(String link) async {}

  Future<void> _initializeHomeScreen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final phone = prefs.getString('userPhone');
      final type = prefs.getString('userType');
      if (phone != null && type != null) {
        await _sendFcmTokenToServer(phone, type);
      }
      _loadUserInfoAndUnreadCount();
      _startUnreadTimer();
    } catch (e) {
      debugPrint('초기화 오류: $e');
    }
  }

  // main.dart 의 sendFcmTokenUnified 로 위임한다.
  // 여기 있던 자체 구현은 iOS APNS 대기·응답 확인·재시도가 전부 없어서
  // 실패해도 아무도 몰랐고, userId 없이 phone 만 보내 매칭도 약했다.
  Future<void> _sendFcmTokenToServer(String? phone, String? userType) =>
      sendFcmTokenUnified();

  Future<void> _loadUserInfoAndUnreadCount() async {
    final prefs = await SharedPreferences.getInstance();
    userPhone = prefs.getString('userPhone') ?? '';
    userType = prefs.getString('userType') ?? 'worker';
    await _fetchUnreadCount();
    _initSocket();
  }

  void _startUnreadTimer() {
    _unreadTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _fetchUnreadCount(),
    );
  }

  Future<void> _initSocket() async {
    if (socket != null && socket!.connected) return;
    // 서버가 handshake에서 JWT를 요구한다. 없으면 연결이 거부되고
    // 무한 재연결만 돈다.
    final token = await AuthenticatedHttpClient.accessToken();
    if (token.isEmpty) return;
    socket = IO.io(baseUrl, <String, dynamic>{
      'transports': ['websocket'],
      // 화면마다 새 연결(지금 로그인 토큰으로). 없으면 앱 안에서 첫 소켓 하나를 같이 써서
      // 계정을 바꿔도 처음 토큰으로 보내 알바생 글이 사장님 글로 저장됐다(12-06).
      'forceNew': true,
      'autoConnect': true,
      'auth': {'token': token},
      'extraHeaders': {'Authorization': 'Bearer $token'},
    });
    socket!.onConnect(
      (_) => socket!.emit('register_user', {'userPhone': userPhone}),
    );
    socket!.on('unreadCountUpdated', (data) {
      if (!mounted || data is! Map) return;
      // userPhone 만으로 거르면 안 된다 — 서버가 userId 만 싣던 시절 payload도
      // 있어서 항상 탈락했다. userType 이 맞고 전화번호가 어긋나지 않으면 받는다.
      if (data['userType'] != userType) return;
      final phone = data['userPhone'];
      if (phone != null && phone != userPhone) return;
      final n = int.tryParse('${data['newCount']}');
      if (n != null) setState(() => unreadCount = n);
    });
    socket!.onDisconnect((_) => debugPrint('소켓 연결 종료'));
  }

  Future<void> _fetchUnreadCount() async {
    AriAskService.loadTodos();
    final prefs = await SharedPreferences.getInstance();
    userPhone = prefs.getString('userPhone') ?? '';
    userType = prefs.getString('userType') ?? 'worker';
    final token = await AuthenticatedHttpClient.accessToken();
    if (userPhone.isEmpty || userType.isEmpty || token.isEmpty) return;
    final userId = prefs.getInt('userId')?.toString() ?? '';
    try {
      final response = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/chat/unread-count?userId=$userId&userType=$userType',
        ),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(
          () => unreadCount = int.tryParse(data['unreadCount'].toString()) ?? 0,
        );
      }
    } catch (e) {
      debugPrint('안읽은 메시지 수 오류: $e');
    }
  }

  // ─────────────────────────────────────────────
  // 탭 선택
  // ─────────────────────────────────────────────
  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
      if (index == 2) _homeOpened = true;
    });
    if (index == 2) _maybeShowPromoIfHomeTab();
  }

  // 아리 카드의 화면 열기는 탭을 바꿔서
  bool _ariOpen(String route, Map<String, dynamic> _) {
    if (route != 'my_work' && route != 'my_applications' && route != 'interview_prep') return false;
    _onItemTapped(route == 'my_work' ? 0 : 1);
    return true;
  }

  Widget _screenForIndex(int index) {
    return switch (index) {
      0 => WorkerWorkTab(
        onGoHome: () => _onItemTapped(2),
        onGoApply: () => _onItemTapped(1),
      ),
      1 => MyAppliedJobsScreen(onGoHome: () => _onItemTapped(2)),
      3 => ChatListScreen(onMessagesRead: _fetchUnreadCount, onAriOpen: _ariOpen),
      4 => WorkerMyPageScreen(onGoCalendar: () => _onItemTapped(0)),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_homeOpened)
            Offstage(
              offstage: _selectedIndex != 2,
              child: TickerMode(
                enabled: _selectedIndex == 2,
                child: _homeMainScreen,
              ),
            ),
          if (_selectedIndex != 2) _screenForIndex(_selectedIndex),
          // 아리가 챙길 일 — 홈에서만, 하루 한 번(12-11 대표)
          if (_selectedIndex == 2)
            Positioned(left: 16, right: 16, bottom: 10, child: AriTodoBubble(worker: true, onOpen: _ariOpen)),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 할 일 띠 — 홈·내 근무는 화면 안에 이미 있어 뺀다. 탭을 바꿀 때마다 새로 읽는다(12-08 승인 시안)
          if (_selectedIndex != 0 && _selectedIndex != 2)
            AriWorkerLine(key: ValueKey('strip_$_selectedIndex'), strip: true),
          _buildBottomNav(),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // 탭바 — 각 항목은 화면 이동만 담당
  // ─────────────────────────────────────────────
  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(top: BorderSide(color: AppColors.borderSub)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _navItem(
                index: 0,
                icon: Icons.calendar_month_outlined,
                activeIcon: Icons.calendar_month_rounded,
                label: '내 근무',
              ),
              _navItem(
                index: 1,
                icon: Icons.assignment_outlined,
                activeIcon: Icons.assignment_rounded,
                label: '지원',
              ),
              _navItem(
                index: 2,
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                label: '홈',
              ),
              _navItemChat(),
              _navItem(
                index: 4,
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                label: '마이',
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 일반 탭
  Widget _navItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isActive = _selectedIndex == index;
    return AppBottomNavItem(
      isActive: isActive,
      icon: icon,
      activeIcon: activeIcon,
      label: label,
      onTap: () => _onItemTapped(index),
    );
  }

  // 채팅 탭 (뱃지 포함)
  Widget _navItemChat() {
    final isActive = _selectedIndex == 3;
    // 안 읽은 채팅 + 아리가 챙길 일(12-11).
    return ValueListenableBuilder<int>(
      valueListenable: AriAskService.todoCount,
      builder: (_, todo, __) {
        final n = unreadCount + AriAskService.navCount(todo);
        return AppBottomNavItem(
          isActive: isActive,
          icon: Icons.chat_bubble_outline_rounded,
          activeIcon: Icons.chat_bubble_rounded,
          label: '채팅',
          onTap: () => _onItemTapped(3),
          badgeLabel: n > 0 ? (n > 99 ? '99+' : '$n') : null,
        );
      },
    );
  }

  // ─────────────────────────────────────────────
  // AI 추천 바텀시트
  // ─────────────────────────────────────────────
  Future<void> _openRecommendSheet() async {
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: false,
      builder:
          (ctx) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.88,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            builder:
                (context, scrollController) => _RecommendSheet(
                  api: _aiApi,
                  scrollController: scrollController,
                ),
          ),
    );
  }
}

// ─────────────────────────────────────────────
// AI 추천 시트 (기존 동일)
// ─────────────────────────────────────────────
class _RecommendSheet extends StatefulWidget {
  final AiApi api;
  final ScrollController? scrollController;
  const _RecommendSheet({required this.api, this.scrollController});

  @override
  State<_RecommendSheet> createState() => _RecommendSheetState();
}

class _RecommendSheetState extends State<_RecommendSheet> {
  int _reloadTick = 0;
  final List<String> _chips = const [
    '오늘 마감',
    '초보 가능',
    '단기/하루',
    '주급',
    '당일지급',
    '인기 공고',
  ];
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: CustomScrollView(
        controller: widget.scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI 맞춤 추천', style: AppTextStyles.h2),
                        SizedBox(height: 2),
                        Text(
                          '프로필과 위치를 기준으로 공고를 추천합니다.',
                          style: AppTextStyles.body2,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '새로고침',
                    onPressed: () => setState(() => _reloadTick++),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children:
                    _chips.map((label) {
                      final selected = _selected.contains(label);
                      return GestureDetector(
                        onTap:
                            () => setState(() {
                              selected
                                  ? _selected.remove(label)
                                  : _selected.add(label);
                              _reloadTick++;
                            }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          // 고른 칩 = 파랑 채움, 안 고른 칩 = 회색 면(DESIGN '작은 칩은 파랑 채움')
                          decoration: BoxDecoration(
                            color:
                                selected
                                    ? AppColors.primary
                                    : AppColors.bgMuted,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: AppFontSize.body2,
                              fontWeight: FontWeight.w600,
                              color:
                                  selected
                                      ? Colors.white
                                      : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Container(
              height: 1,
              color: AppColors.borderSub,
              margin: const EdgeInsets.only(bottom: 10),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.bgMuted,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '거리, 일정, 선호 조건, 최근 지원 이력을 반영합니다.',
                          style: TextStyle(
                            fontSize: AppFontSize.body2,
                            color: AppColors.textPrimary,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                RecommendedSection(
                  key: ValueKey('reco_${_reloadTick}_${_selected.join("|")}'),
                  api: widget.api,
                ),
                const SizedBox(height: 12),
                const Opacity(
                  opacity: 0.55,
                  child: Text(
                    '추천 결과는 조건에 따라 달라질 수 있어요.',
                    style: TextStyle(fontSize: AppFontSize.meta),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
