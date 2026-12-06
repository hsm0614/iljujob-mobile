// lib/presentation/chat/chat_room_controller.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:uuid/uuid.dart';

import '../../config/api_headers.dart';
import '../../config/constants.dart';
import '../../utils/store_review.dart';
import '../../data/services/ai_api.dart';
import '../../data/services/authenticated_http_client.dart';
import '../../data/services/work_confirmation_service.dart';
import 'chat_room_helpers.dart';
import '../../config/messages.dart';

class ChatRoomController extends ChangeNotifier {
  final int chatRoomId;
  final Map<String, dynamic> jobInfo;

  ChatRoomController({required this.chatRoomId, required this.jobInfo});

  // ─────────────────────────────────────────────
  // dispose 가드
  // ─────────────────────────────────────────────

  bool _disposed = false;

  /// notifyListeners의 안전한 래퍼 — dispose 후 호출 방지
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _markReadTimer?.cancel();
    socket?.clearListeners();
    socket?.disconnect();
    socket = null;
    // 콜백 참조 해제 (메모리 누수 방지)
    onShowSnackbar = null;
    onScrollToBottom = null;
    onSystemMessage = null;
    onShowEvaluationDialog = null;
    onWorkConfirmationAccepted = null;
    onOpenAriAssignment = null;
    onPopScreen = null;
    onShowCalendarBlockedDialog = null;
    super.dispose();
  }

  // ─────────────────────────────────────────────
  // 상태 변수
  // ─────────────────────────────────────────────

  List<Map<String, dynamic>> messages = [];
  bool isLoading = true;
  String userType = 'worker';
  IO.Socket? socket;

  bool isConfirmed = false;
  bool isCompleted = false;
  bool hasReviewed = false;
  List<WorkConfirmation> workConfirmations = [];

  Map<String, dynamic>? jobInfoDetail;
  bool isLoadingJobInfo = true;

  bool workerWorkConfirmed = false;
  bool workLoading = false;
  bool canCancel = false;
  /// 사장님이 이 방 알바생을 이미 평가했는지 (서버 work-session-state.evaluated)
  bool evaluatedByMe = false;
  String? workError;
  bool hasWorkSession = false;
  int? workSessionId;

  int? roomWorkerId;
  int? roomClientId;

  bool checkinLoading = false;
  bool checkedIn = false;
  /// 서버 checkin-status can_checkin=false·NO_WORK_TODAY(12-06 §4). 필드 없는 옛 서버면 false(예전처럼)
  bool noWorkToday = false;
  int? checkinDistanceM;
  int? checkinRadiusM;

  double? myLat;
  double? myLng;
  double? myAcc;
  int? myDistanceToJobM;
  String? geoError;
  bool geoLoading = false;
  DateTime? lastGeoAt;

  String status = 'active';
  String initiator = 'client';
  bool consentBusy = false;

  // 상대가 채팅 알림을 받을 수 있는지(토큰·동의 기준). null=아직 모름.
  // false면 "상대가 확인이 늦을 수 있어요" 안내를 띄운다.
  bool? peerReachable;

  // AI 응대가 이 방에서 아직 답하는 중(사장님 화면에 '멈추기'). 사장님이 보내면 서버가 멈춘다.
  bool aiActive = false;
  // 아리가 아직 묻는 중(알바생 화면 띠). 정리가 끝나면(complete) 알바생에겐 띠를 내린다
  bool aiAsking = false;

  Future<bool> stopAiReply() async {
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/chat/$chatRoomId/ai-stop'),
        body: const {},
      );
      if (resp.statusCode != 200) return false;
      aiActive = false;
      if (!_disposed) notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  final _uuid = const Uuid();

  // ─────────────────────────────────────────────
  // UI 콜백 (화면에서 주입)
  // ─────────────────────────────────────────────

  void Function(String)? onShowSnackbar;

  /// 목록을 최신 메시지 쪽으로 내린다.
  /// force=false 면 사용자가 바닥 근처일 때만 움직인다 — 지난 대화를 읽는 중에
  /// 상대 메시지가 와도 끌어내리지 않기 위해서다.
  /// 내가 보낸 메시지·이미지는 위에 있더라도 따라가야 하므로 force=true.
  void Function({bool force})? onScrollToBottom;
  void Function(String)? onSystemMessage;
  void Function()? onShowEvaluationDialog;
  void Function()? onPopScreen;
  void Function()? onShowCalendarBlockedDialog;
  void Function(WorkConfirmation)? onWorkConfirmationAccepted;
  /// 여러 날 [모두 할게요] — 수락한 날들
  void Function(List<WorkConfirmation> days)? onWorkConfirmationsAccepted;
  void Function(int ariAssignmentId)? onOpenAriAssignment;

  // ─────────────────────────────────────────────
  // 계산 프로퍼티
  // ─────────────────────────────────────────────

  bool get geoFresh {
    if (lastGeoAt == null) return false;
    return DateTime.now().difference(lastGeoAt!).inSeconds <= 30;
  }

  bool get isHireConfirmed => isConfirmed || workerWorkConfirmed;

  static const _openWorkConfirmationStatuses = {
    'proposed',
    'accepted',
    'scheduled',
    'day_before_confirmed',
    'day_of_confirmed',
    'checked_in',
  };

  WorkConfirmation? get openWorkConfirmation {
    for (final confirm in workConfirmations) {
      if (_openWorkConfirmationStatuses.contains(confirm.status)) {
        return confirm;
      }
    }
    return null;
  }

  bool get hasOpenWorkConfirmation {
    return openWorkConfirmation != null;
  }

  /// 근무 약속을 알바생이 수락했다(이후 단계 포함). 단골 부르기·먼저 제안으로 열린 방은 지원 기록이 없어
  /// applications.is_confirmed만 보면 수락 뒤에도 '조건을 맞춰 보세요'·'지원 취소'가 남았다(11-15)
  bool get hasAcceptedWork => workConfirmations.any(
    (c) => const {'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in', 'completed'}
        .contains(c.status),
  );

  bool get hasPendingWorkConfirmation {
    return hasOpenWorkConfirmation;
  }

  bool get inputEnabled {
    if (status == 'cancelled' ||
        status == 'canceled' ||
        status == 'blocked' ||
        status == 'archived' ||
        status == 'expired') {
      return false;
    }
    if (userType == 'client' && status == 'pending') return false;
    return true;
  }

  bool get workerSeeConsentButtons =>
      userType == 'worker' && initiator == 'client' && status == 'pending';

  bool get clientSeeWaitingBanner =>
      userType == 'client' && status == 'pending';

  bool get isClient => userType == 'client';

  bool get isWeekdaysJob {
    final s =
        (jobSource['weekdays'] ??
                jobSource['weekday'] ??
                jobSource['days'] ??
                '')
            .toString()
            .trim();
    return s.isNotEmpty;
  }

  bool get isPaidJob {
    final src = jobSource;
    return asBool(src['is_paid']) ||
        asBool(src['isPaid']) ||
        src['is_paid'] == 1;
  }

  bool shouldShowHireNudge() {
    if (userType != 'client') return false;
    if (status != 'active') return false;
    if (isConfirmed) return false;
    if (messages.length < 4) return false;
    bool clientSpoke = false, workerSpoke = false;
    for (final m in messages) {
      final s = (m['sender'] ?? '').toString();
      if (s == 'client') clientSpoke = true;
      if (s == 'worker') workerSpoke = true;
    }
    return clientSpoke && workerSpoke;
  }

  Map<String, dynamic> get jobSource {
    final w = Map<String, dynamic>.from(jobInfo);
    return {...w, ...?jobInfoDetail};
  }

  // ─────────────────────────────────────────────
  // 초기화
  // ─────────────────────────────────────────────

  Future<void> init() async {
    _connectToSocket();
    await fetchChatRoomDetail();
    await _initializeChat();
    // 나머지는 병렬로 (await 없이)
    unawaited(checkIfReviewed());
    unawaited(loadJobInfo());
    // 들어오자마자 OS 위치 팝업을 띄우지 않는다 — 사장님 채팅방에도 이유 없이 떴다(S22 11-15).
    // 알바생이 이미 허용했을 때만 조용히 거리를 잰다. 권한 요청은 [도착했어요](checkinNow)에서.
    if (!isClient) unawaited(refreshLocationAndDistance(prompt: false));
    unawaited(fetchWorkState());
    unawaited(fetchWorkConfirmations());
    unawaited(fetchCheckinStatus());
  }

  Future<void> _initializeChat() async {
    if (_disposed) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    userType = prefs.getString('userType') ?? 'worker';
    await fetchMessages();
  }

  // ─────────────────────────────────────────────
  // Auth 헬퍼
  // ─────────────────────────────────────────────

  // ─────────────────────────────────────────────
  // 메시지 정규화 / 업서트
  // ─────────────────────────────────────────────

  Map<String, dynamic> normalizeIncoming(Map raw) {
    final createdRaw =
        raw['createdAt'] ??
        raw['created_at'] ??
        raw['timestamp'] ??
        raw['sent_at'];
    int createdAtMs = toMs(createdRaw);
    if (createdAtMs == 0) {
      createdAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    }
    final createdIso =
        DateTime.fromMillisecondsSinceEpoch(
          createdAtMs,
          isUtc: true,
        ).toIso8601String();

    return {
      ...raw,
      'id': raw['id'] ?? raw['_id'],
      'clientTempId': raw['clientTempId'] ?? raw['tempId'] ?? raw['localId'],
      'sender': (raw['sender'] ?? raw['from'] ?? '').toString(),
      'message': (raw['message'] ?? raw['text'] ?? '').toString(),
      if (raw['imageUrl'] != null) 'imageUrl': raw['imageUrl'].toString(),
      if (raw['image_url'] != null) 'imageUrl': raw['image_url'].toString(),
      'is_read': (raw['is_read'] == 1 || raw['is_read'] == true),
      'createdAt': createdIso,
      'createdAtMs': createdAtMs,
      'pending': raw['pending'] ?? false,
      'failed': raw['failed'] ?? false,
    };
  }

  void upsertMessage(Map incomingRaw) {
    if (_disposed) return;
    final incoming = normalizeIncoming(incomingRaw);

    int findIdx() {
      final t = incoming['clientTempId'];
      if (t != null) {
        final i = messages.indexWhere((m) => m['clientTempId'] == t);
        if (i >= 0) return i;
      }
      final id = incoming['id'];
      if (id != null) {
        final i = messages.indexWhere((m) => m['id'] == id);
        if (i >= 0) return i;
      }
      final s = incoming['sender'];
      final txt = incoming['message'] ?? '';
      final img = incoming['imageUrl'] ?? '';
      final ts = incoming['createdAtMs'] as int;
      return messages.indexWhere((m) {
        final condSender = (m['sender'] ?? '') == s;
        final condBody =
            (m['message'] ?? '') == txt && (m['imageUrl'] ?? '') == img;
        final mts = (m['createdAtMs'] ?? toMs(m['createdAt'])) as int;
        return condSender && condBody && ((ts - mts).abs() <= 3000);
      });
    }

    final idx = findIdx();
    if (idx >= 0) {
      messages[idx] = {
        ...messages[idx],
        ...incoming,
        'pending': false,
        'failed': false,
      };
    } else {
      messages.add(incoming);
    }
    messages.sort(
      (a, b) => (a['createdAtMs'] as int).compareTo(b['createdAtMs'] as int),
    );
    _notify();
  }

  void _markFailed(String clientTempId, [String? reason]) {
    if (_disposed) return;
    final idx = messages.indexWhere((m) => m['clientTempId'] == clientTempId);
    if (idx == -1) return;
    messages[idx]['pending'] = false;
    messages[idx]['failed'] = true;
    if (reason != null) messages[idx]['error'] = reason;
    _notify();
  }

  // ─────────────────────────────────────────────
  // 소켓
  // ─────────────────────────────────────────────

  bool _socketConnecting = false;

  void _connectToSocket() async {
    if (_disposed) return;
    final prefs = await SharedPreferences.getInstance();
    final userPhone = prefs.getString('userPhone') ?? '';
    final token = await AuthenticatedHttpClient.accessToken();
    final localUserType = prefs.getString('userType') ?? 'worker';

    socket?.clearListeners();
    socket?.disconnect();
    socket = null;
    if (_disposed) return;

    socket = IO.io(baseUrl, <String, dynamic>{
      'transports': ['websocket'],
      // 화면마다 새 연결(지금 로그인 토큰으로). 없으면 앱 안에서 첫 소켓 하나를 같이 써서
      // 계정을 바꿔도 처음 토큰으로 보내 알바생 글이 사장님 글로 저장됐다(12-06).
      'forceNew': true,
      'autoConnect': false,
      'reconnection': true,
      'reconnectionAttempts': 999999,
      'reconnectionDelay': 800,
      'reconnectionDelayMax': 5000,
      'timeout': 5000,
      // 서버가 handshake에서 JWT를 요구한다. extraHeaders는 전송 방식에 따라
      // 안 실릴 수 있어 auth로도 같이 보낸다(서버가 둘 다 읽는다).
      // appVersion·platform: 서버가 새 앱의 옛 채용 확정(confirm_hire)을 막는 데 쓴다(#419)
      'auth': {
        'token': token,
        if (appHeaders['X-App-Version'] case final v?) 'appVersion': v,
        if (appHeaders['X-Platform'] case final p?) 'platform': p,
      },
      'extraHeaders': {...appHeaders, 'Authorization': 'Bearer $token'},
    });

    socket!
      ..onConnect((_) {
        if (_disposed) return;
        _joinSafe(userPhone);
      })
      ..onReconnect((_) {
        if (_disposed) return;
        _joinSafe(userPhone);
        unawaited(fetchMessages());
      })
      ..onConnectError((e) => debugPrint('⚠️ connect error: $e'))
      ..onError((e) => debugPrint('⚠️ socket error: $e'))
      ..onDisconnect((_) => debugPrint('❌ 소켓 연결 끊김'));

    socket!.on('hire_confirmed', (data) {
      if (_disposed) return;
      isConfirmed = true;
      _notify();
      onSystemMessage?.call(data['message'] ?? '채용이 확정됐어요.');
    });

    socket!.on('completed', (data) {
      if (_disposed) return;
      isCompleted = true;
      _notify();
      onSystemMessage?.call(data['message'] ?? '알바가 완료됐어요.');
    });

    socket!.on('receive_message', (data) {
      if (_disposed) return;
      // 화면 먼저, 읽음 처리는 뒤에. 예전엔 mark-read 응답을 await 한 뒤에야
      // 메시지를 그려서, 메시지가 뜨는 속도가 HTTP 왕복에 묶여 있었다.
      upsertMessage(data);
      onScrollToBottom?.call();
      _markReadDebounced(localUserType);
    });

    socket!.connect();
  }

  // 메시지가 연달아 오면 건마다 POST 하지 않고 마지막 한 번으로 묶는다.
  Timer? _markReadTimer;
  void _markReadDebounced(String readerType) {
    _markReadTimer?.cancel();
    _markReadTimer = Timer(const Duration(milliseconds: 600), () async {
      if (_disposed) return;
      try {
        await AuthenticatedHttpClient.postJson(
          Uri.parse('$baseUrl/api/chat/mark-read'),
          body: {'roomId': chatRoomId, 'reader': readerType},
        );
      } catch (_) {}
    });
  }

  void _joinSafe(String userPhone) {
    if (_disposed) return;
    final s = socket;
    if (s == null || !s.connected) return;
    // sender 를 실어야 서버가 신원을 제대로 판정한다. 이게 없으면 토큰이 만료된
    // 사장님이 워커로 취급돼 상대방의 안읽음 이벤트를 받는다.
    s.emit('join_room', {
      'roomId': chatRoomId,
      'userPhone': userPhone,
      'sender': userType,
    });
  }

  Future<void> ensureConnect() async {
    if (_disposed) return;
    if (_socketConnecting || (socket?.connected ?? false)) return;
    _socketConnecting = true;
    try {
      socket?.connect();
    } finally {
      _socketConnecting = false;
    }
  }

  // ─────────────────────────────────────────────
  // 메시지 fetch / send
  // ─────────────────────────────────────────────

  Future<void> fetchMessages() async {
    if (_disposed) return;
    final url = Uri.parse(
      '$baseUrl/api/chat/messages?roomId=$chatRoomId&reader=$userType',
    );
    try {
      final resp = await AuthenticatedHttpClient.get(url);
      if (_disposed) return;

      if (resp.statusCode != 200) {
        debugPrint('메시지 불러오기 실패 (${resp.statusCode})');
        onShowSnackbar?.call(Msg.loadFailed);
        return;
      }

      final decoded = jsonDecode(resp.body);
      final List items =
          decoded is List
              ? decoded
              : (decoded is Map && decoded['data'] is List
                  ? decoded['data'] as List
                  : const []);

      for (final raw in items) {
        if (_disposed) return;
        if (raw is Map) {
          upsertMessage({
            ...raw,
            if (raw['image_url'] != null) 'imageUrl': raw['image_url'],
          });
        }
      }
      onScrollToBottom?.call();
    } catch (e) {
      debugPrint('❌ fetchMessages error: $e');
      if (!_disposed) onShowSnackbar?.call('네트워크 오류 발생');
    } finally {
      if (!_disposed) {
        isLoading = false;
        _notify();
      }
    }
  }

  void sendMessage(String content, int userId) {
    if (_disposed) return;
    if (!inputEnabled) return;
    if (content.trim().isEmpty) return;

    final sender = userType == 'worker' ? 'worker' : 'client';
    final clientTempId = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();

    upsertMessage({
      'clientTempId': clientTempId,
      'sender': sender,
      'senderId': userId,
      'message': content,
      'createdAt': nowIso,
      'pending': true,
    });
    onScrollToBottom?.call(force: true);

    _emitSend(clientTempId);
  }

  /// 실패한 메시지 재전송 (버블 탭)
  void retryMessage(Map<String, dynamic> msg) {
    if (_disposed) return;
    final clientTempId = msg['clientTempId']?.toString();
    if (clientTempId == null || clientTempId.isEmpty) return;

    final idx = messages.indexWhere((m) => m['clientTempId'] == clientTempId);
    if (idx == -1 || messages[idx]['failed'] != true) return;

    messages[idx]['pending'] = true;
    messages[idx]['failed'] = false;
    messages[idx].remove('error');
    _notify();

    _emitSend(clientTempId);
  }

  void _emitSend(String clientTempId) {
    final idx = messages.indexWhere((m) => m['clientTempId'] == clientTempId);
    if (idx == -1) return;
    final msg = messages[idx];

    // 오프라인이면 즉시 실패 처리 — 메시지가 조용히 증발하지 않게
    if (socket == null || !socket!.connected) {
      _markFailed(clientTempId, '연결이 끊겨 있어요');
      return;
    }

    final payload = {
      'roomId': chatRoomId,
      'sender': msg['sender'],
      'senderId': msg['senderId'],
      'message': msg['message'],
      if (msg['imageUrl'] != null) 'imageUrl': msg['imageUrl'],
      'clientTempId': clientTempId,
      'clientCreatedAt': msg['createdAt'],
    };

    try {
      socket!.emitWithAck(
        'send_message',
        payload,
        ack: (dynamic resp) {
          if (_disposed) return;
          if (resp is Map && (resp['ok'] == true || resp['id'] != null)) {
            upsertMessage(<String, dynamic>{
              ...resp,
              if (resp['image_url'] != null) 'imageUrl': resp['image_url'],
              if (resp['created_at'] != null && resp['createdAt'] == null)
                'createdAt': resp['created_at'],
              'clientTempId': resp['clientTempId'] ?? clientTempId,
              'createdAt': resp['createdAt'] ?? msg['createdAt'],
              'pending': false,
              'failed': false,
            });
          } else {
            _markFailed(
              clientTempId,
              (resp is Map ? resp['error'] : null) ?? '전송 실패',
            );
          }
        },
      );
    } catch (_) {
      if (!_disposed) socket!.emit('send_message', payload);
    }

    Future.delayed(const Duration(seconds: 7), () {
      if (_disposed) return;
      final stillPending = messages.any(
        (m) => m['clientTempId'] == clientTempId && m['pending'] == true,
      );
      if (stillPending) _markFailed(clientTempId, '서버 응답 없음');
    });
  }

  // ─────────────────────────────────────────────
  // 채팅방 상세 정보
  // ─────────────────────────────────────────────

  Future<void> fetchChatRoomDetail() async {
    if (_disposed) return;
    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/chat/detail/$chatRoomId'),
      );
      if (_disposed) return;
      if (resp.statusCode != 200) return;

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map) return;

      final s =
          (decoded['roomStatus'] ?? decoded['status'] ?? 'active').toString();
      final ini =
          (decoded['initiatorType'] ?? decoded['initiator_type'] ?? 'client')
              .toString();

      final app =
          decoded['application'] is Map ? decoded['application'] as Map : null;
      final bool confirmed =
          asBool(decoded['is_confirmed']) ||
          asBool(app?['isConfirmed']) ||
          asBool(app?['is_confirmed']);
      final bool completed =
          asBool(decoded['is_completed']) ||
          asBool(app?['isCompleted']) ||
          asBool(app?['is_completed']);

      final int? wId = int.tryParse(
        (decoded['workerId'] ?? decoded['worker_id'])?.toString() ?? '',
      );
      final int? cId = int.tryParse(
        (decoded['clientId'] ?? decoded['client_id'])?.toString() ?? '',
      );

      // 상대편 도달 가능성: 내가 worker면 client 값을, client면 worker 값을 본다.
      final notify = decoded['notify'] is Map ? decoded['notify'] as Map : null;
      if (notify != null) {
        peerReachable =
            userType == 'worker'
                ? asBool(notify['clientReachable'])
                : asBool(notify['workerReachable']);
      }

      Map<String, dynamic> ji = {};
      if (decoded['job'] is Map) {
        ji = Map<String, dynamic>.from(decoded['job'] as Map);
        if (ji['job_id'] == null && ji['id'] != null) ji['job_id'] = ji['id'];
      } else {
        ji = {
          if (decoded['job_id'] != null) 'id': decoded['job_id'],
          if (decoded['title'] != null) 'title': decoded['title'],
          if (decoded['job_title'] != null) 'title': decoded['job_title'],
          if (decoded['pay'] != null) 'pay': decoded['pay'],
          if (decoded['created_at'] != null)
            'created_at': decoded['created_at'],
          if (decoded['client_company_name'] != null)
            'client_company_name': decoded['client_company_name'],
        }..removeWhere((_, v) => v == null);
      }

      if (wId != null) {
        ji['worker_id'] = wId;
        ji['workerId'] = wId;
      }
      if (cId != null) {
        ji['client_id'] = cId;
        ji['clientId'] = cId;
      }

      aiActive = const {'asking', 'complete'}.contains(decoded['aiStatus']);
      aiAsking = decoded['aiStatus'] == 'asking';
      status = s;
      initiator = ini;
      isConfirmed = confirmed;
      isCompleted = completed;
      roomWorkerId = wId;
      roomClientId = cId;
      jobInfoDetail = {...jobInfo, ...ji};
    } catch (e) {
      debugPrint('❌ fetchChatRoomDetail error: $e');
    } finally {
      if (!_disposed) {
        isLoadingJobInfo = false;
        _notify();
      }
    }
  }

  // ─────────────────────────────────────────────
  // 공고 상세 fetch
  // ─────────────────────────────────────────────

  Future<void> loadJobInfo() async {
    if (_disposed) return;
    final rawJobId =
        jobSource['id'] ?? jobSource['job_id'] ?? jobSource['jobId'];
    final jobId = int.tryParse(rawJobId?.toString() ?? '');
    if (jobId == null) return;

    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/$jobId'),
      );
      if (_disposed) return;
      if (resp.statusCode == 200) {
        final job = jsonDecode(resp.body);
        jobInfoDetail = {
          ...?jobInfoDetail,
          if (job is Map) ...Map<String, dynamic>.from(job),
        };
        _notify();
      }
    } catch (e) {
      debugPrint('❌ loadJobInfo error: $e');
    }
  }

  // ─────────────────────────────────────────────
  // 리뷰 확인
  // ─────────────────────────────────────────────

  Future<void> checkIfReviewed() async {
    if (_disposed) return;
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');
    if (workerId == null) return;

    final clientId = jobInfo['client_id'];
    final jobTitle = jobInfo['title'] ?? '';
    final url = Uri.parse(
      '$baseUrl/api/review/has-reviewed?clientId=$clientId&workerId=$workerId'
      '&jobTitle=${Uri.encodeComponent(jobTitle.toString().trim())}',
    );
    try {
      final resp = await http.get(url);
      if (_disposed) return;
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        hasReviewed = data['hasReviewed'] == true;
        _notify();
      }
    } catch (_) {}
  }

  // ─────────────────────────────────────────────
  // 출근 확정 카드
  // ─────────────────────────────────────────────

  Future<void> fetchWorkConfirmations() async {
    if (_disposed) return;
    try {
      final items = await WorkConfirmationService.getByRoom(chatRoomId);
      if (_disposed) return;
      workConfirmations = items;
      // completed 상태일 때만 채팅을 "완료" 처리 — accepted/scheduled는 여전히 진행 중
      if (items.any((c) => c.status == 'completed')) {
        isConfirmed = true;
      }
      _notify();
    } catch (e) {
      debugPrint('❌ fetchWorkConfirmations error: $e');
    }
  }

  Future<void> respondToWorkConfirmation(
    WorkConfirmation confirm,
    String nextStatus, {
    bool signContract = false,
    String? identityImpUid,
  }) async {
    if (_disposed || workLoading) return;
    workLoading = true;
    _notify();
    try {
      await WorkConfirmationService.updateStatus(
        confirm.id,
        nextStatus,
        actorType: userType,
        signContract: signContract,
        identityImpUid: identityImpUid,
      );
      await fetchWorkConfirmations();
      await fetchWorkState();
      if (nextStatus == 'accepted') {
        // 완료 화면이 같은 말을 한다 — 알림 띠가 그 위 [캘린더에서 보기]를 가렸다(11-15)
        if (onWorkConfirmationAccepted == null) {
          onShowSnackbar?.call('근무가 확정됐어요. 근무일에 꼭 출근해 주세요!');
        }
        onWorkConfirmationAccepted?.call(confirm);
      } else if (nextStatus == 'cancelled') {
        onShowSnackbar?.call(
          confirm.status == 'proposed'
              ? '제안을 거절했어요. 감점은 없어요.'
              : '근무를 취소했어요. 사장님에게 알렸어요.',
        );
      } else if (const {
        'day_before_confirmed',
        'day_of_confirmed',
        'checked_in',
      }.contains(nextStatus)) {
        onShowSnackbar?.call('사장님에게 알렸어요.');
        if (nextStatus == 'checked_in') maybeRequestStoreReview();
      }
    } catch (e) {
      debugPrint('처리에 실패했어요: $e');
      if (!_disposed) onShowSnackbar?.call(e is WorkConfirmationException ? e.message : Msg.server);
      // 재시도로 받은 409(이미 반영됨)·만료 — 지금 상태를 다시 불러와 보여 준다
      if (!_disposed) unawaited(fetchWorkConfirmations());
    } finally {
      if (_disposed) return;
      workLoading = false;
      _notify();
    }
  }

  /// 여러 날 제안 [모두 할게요](묶음 2b) — 날짜마다 차례로 수락. 중간 실패는 그 날짜만 다시 누르게 한다
  Future<void> acceptAllWorkConfirmations(List<WorkConfirmation> open) async {
    if (_disposed || workLoading || open.isEmpty) return;
    workLoading = true;
    _notify();
    var failed = 0;
    final accepted = <WorkConfirmation>[];
    for (final c in open) {
      try {
        await WorkConfirmationService.updateStatus(c.id, 'accepted', actorType: userType);
        accepted.add(c);
      } catch (_) {
        failed++;
      }
    }
    if (_disposed) return;
    await fetchWorkConfirmations();
    await fetchWorkState();
    workLoading = false;
    _notify();
    final ok = open.length - failed;
    if (failed == 0) {
      if (onWorkConfirmationsAccepted == null) onShowSnackbar?.call('${open.length}일 근무가 확정됐어요.');
      onWorkConfirmationsAccepted?.call(accepted);
    } else {
      onShowSnackbar?.call('$ok일은 확정됐고 $failed일은 처리하지 못했어요. 남은 날짜를 다시 눌러 주세요.');
    }
  }

  // ─────────────────────────────────────────────
  // 알바 완료
  // ─────────────────────────────────────────────

  static Map _jsonMap(String body) {
    try {
      final v = jsonDecode(body);
      return v is Map ? v : const {};
    } catch (_) {
      return const {};
    }
  }

  Future<void> markJobAsCompleted() async {
    if (_disposed) return;
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/chat/applications/complete'),
        body: {'roomId': chatRoomId},
      );
      if (_disposed) return;
      if (resp.statusCode == 200) {
        isCompleted = true;
        _notify();
        onShowSnackbar?.call('알바를 완료 처리했어요.');
      } else {
        // 시범 가게(아리): 출근 기록이 없으면 NEED_PUNCH → 출퇴근 기록 화면에서 [대신 적기]
        final e = WorkConfirmationException.from(_jsonMap(resp.body), '알바 완료 처리를 못 했어요.');
        onShowSnackbar?.call(e.message);
        final ariId = workConfirmations.where((c) => c.ariAssignmentId != null).firstOrNull?.ariAssignmentId;
        if (e.code == 'NEED_PUNCH' && ariId != null) onOpenAriAssignment?.call(ariId);
      }
    } catch (e) {
      debugPrint('서버 오류: $e');
      if (!_disposed) onShowSnackbar?.call(Msg.server);
    }
  }

  // ─────────────────────────────────────────────
  // 수락/거절 (consent)
  // ─────────────────────────────────────────────

  late final AiApi _api = AiApi(baseUrl);

  Future<void> sendConsent(bool accept) async {
    if (_disposed) return;
    if (consentBusy) return;
    consentBusy = true;
    _notify();

    try {
      final result = await _api.consentDecision(
        roomId: chatRoomId,
        accept: accept,
      );
      if (_disposed) return;

      consentBusy = false;
      if (!result.ok) {
        onShowSnackbar?.call(result.message ?? Msg.server);
        _notify();
        return;
      }

      status = (result.status ?? (accept ? 'active' : 'blocked')).toLowerCase();
      _notify();

      if (accept) {
        onShowSnackbar?.call('수락했어요. 이제 대화할 수 있어요.');
      } else {
        onShowSnackbar?.call('대화 요청을 거절했어요.');
        onPopScreen?.call();
      }
    } catch (e) {
      if (_disposed) return;
      consentBusy = false;
      _notify();
      debugPrint('네트워크 오류: $e');
      onShowSnackbar?.call(Msg.network);
    }
  }

  // ─────────────────────────────────────────────
  // 근무 확정 (캘박)
  // ─────────────────────────────────────────────

  Future<void> fetchWorkState() async {
    if (_disposed) return;
    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/chat/work-session-state?roomId=$chatRoomId'),
      );
      if (_disposed) return;
      if (resp.statusCode != 200) return;

      final data = jsonDecode(resp.body);
      if (data is! Map) return;

      final confirmed =
          asBool(data['confirmed']) ||
          asBool(data['workerConfirmed']) ||
          asBool(data['worker_confirmed']) ||
          data['worker_confirmed_at'] != null ||
          data['confirmed_at'] != null ||
          data['confirmedAt'] != null;

      final cancelable =
          asBool(data['canCancel']) ||
          asBool(data['can_cancel']) ||
          asBool(data['cancelable']) ||
          asBool(data['isCancelable']);

      final sessionIdRaw =
          data['sessionId'] ?? data['workSessionId'] ?? data['id'];
      final sessionId = int.tryParse(sessionIdRaw?.toString() ?? '');

      workerWorkConfirmed = confirmed;
      canCancel = cancelable;
      evaluatedByMe = asBool(data['evaluated']);
      hasWorkSession =
          asBool(data['hasSession']) ||
          asBool(data['has_session']) ||
          sessionId != null;
      workSessionId = sessionId;
      workError = null;
      _notify();
    } catch (e) {
      if (_disposed) return;
      workError = '$e';
      _notify();
    }
  }

  Future<void> cancelWorkSession() async {
    if (_disposed) return;
    workLoading = true;
    _notify();
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/chat/cancel-work'),
        body: {'roomId': chatRoomId},
      );
      if (_disposed) return;
      if (resp.statusCode == 200) {
        await fetchWorkState();
        onShowSnackbar?.call('일정이 취소됐어요.');
        return;
      }
      String msg = '일정 취소 실패 (${resp.statusCode})';
      try {
        final data = jsonDecode(resp.body);
        if (data is Map && data['message'] is String) msg = data['message'];
      } catch (_) {}
      onShowSnackbar?.call(msg);
    } catch (e) {
      debugPrint('네트워크 오류: $e');
      if (!_disposed) onShowSnackbar?.call(Msg.network);
    } finally {
      if (!_disposed) {
        workLoading = false;
        _notify();
      }
    }
  }

  // ─────────────────────────────────────────────
  // 출근 확인 (체크인)
  // ─────────────────────────────────────────────

  Future<void> fetchCheckinStatus() async {
    if (_disposed) return;
    final src = jobSource;
    final jobId = int.tryParse(
      (src['id'] ?? src['job_id'] ?? src['jobId'])?.toString() ?? '',
    );
    if (jobId == null) return;

    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/attendance/checkin-status?jobId=$jobId'),
      );
      if (_disposed) return;
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body);
      if (data is! Map) return;
      final noWork = data['can_checkin'] == false && data['reason'] == 'NO_WORK_TODAY';
      if (noWork != noWorkToday) {
        noWorkToday = noWork;
        _notify();
      }
      if (checkedInFromStatus(data)) {
        checkedIn = true;
        checkinDistanceM = data['distance_m'];
        checkinRadiusM = data['radius_m'];
        _notify();
      }
    } catch (_) {}
  }

  Future<void> refreshLocationAndDistance({bool prompt = true}) async {
    if (_disposed) return;
    if (!prompt) {
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) return;
    }
    if (geoLoading) return;
    geoLoading = true;
    geoError = null;
    _notify();

    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (_disposed) return;

      if (perm == LocationPermission.deniedForever) {
        geoError = '위치 권한이 꺼져 있어요(설정에서 허용 필요).';
        return;
      }
      if (perm == LocationPermission.denied) {
        geoError = '위치 권한이 필요해요.';
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        geoError = 'GPS가 꺼져 있어요. 위치 서비스를 켜주세요.';
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      );
      if (_disposed) return;

      final src = jobSource;
      final jobLat = asDouble(src['lat']);
      final jobLng = asDouble(src['lng']);
      int? dist;
      if (jobLat != null && jobLng != null) {
        dist = haversineMeters(jobLat, jobLng, pos.latitude, pos.longitude);
      }

      myLat = pos.latitude;
      myLng = pos.longitude;
      myAcc = pos.accuracy;
      myDistanceToJobM = dist;
      lastGeoAt = DateTime.now();
    } catch (e) {
      if (!_disposed) geoError = '위치 확인 실패: $e';
    } finally {
      if (!_disposed) {
        geoLoading = false;
        _notify();
      }
    }
  }

  Future<void> checkinNow() async {
    if (_disposed) return;
    if (checkinLoading) return;

    final src = jobSource;
    final weekdays = (src['weekdays'] ?? '').toString().trim();
    if (weekdays.isNotEmpty) {
      onShowSnackbar?.call('요일 공고는 아직 출근확인을 지원하지 않아요.');
      return;
    }

    final jobId = int.tryParse(
      (src['id'] ?? src['job_id'] ?? src['jobId'])?.toString() ?? '',
    );
    if (jobId == null) {
      onShowSnackbar?.call(Msg.loadFailed);
      return;
    }

    checkinLoading = true;
    _notify();

    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (_disposed) return;

      if (perm == LocationPermission.deniedForever) {
        onShowSnackbar?.call('위치 권한이 필요합니다. 설정에서 허용해 주세요.');
        return;
      }
      if (perm == LocationPermission.denied) {
        onShowSnackbar?.call('위치 권한이 필요합니다.');
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        onShowSnackbar?.call('GPS가 꺼져 있어요. 위치 서비스를 켜주세요.');
        return;
      }

      if (!geoFresh || myLat == null || myLng == null) {
        await refreshLocationAndDistance();
      }
      if (_disposed) return;

      if (myLat == null || myLng == null) {
        onShowSnackbar?.call('현재 위치를 가져올 수 없어요. 잠시 후 다시 시도해 주세요.');
        return;
      }

      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/attendance/checkin'),
        body: {'jobId': jobId, 'lat': myLat, 'lng': myLng, 'accuracy_m': myAcc},
      );
      if (_disposed) return;

      Map<String, dynamic> data = {};
      try {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      final msg = (data['message'] ?? 'UNKNOWN').toString();
      if (resp.statusCode == 200 && msg == 'CHECKIN_OK') {
        checkedIn = true;
        checkinDistanceM = data['distance_m'];
        checkinRadiusM = data['radius_m'];
        _notify();
        onShowSnackbar?.call('출근 확인 완료! (${checkinDistanceM ?? ''}m)');
        return;
      }

      final errMap = {
        'OUT_OF_RADIUS':
            '현장 반경 밖입니다. (${data['distance_m']}m / ${data['radius_m']}m)',
        'LOW_GPS_ACCURACY': 'GPS 정확도가 낮아요. (${data['accuracy_m']}m)',
        'CHECKIN_DEADLINE_PASSED': '출근 확인 가능 시간이 지났어요.',
        'JOB_LOCATION_MISSING': '공고 위치 정보가 없어 출근 확인이 불가합니다.',
        'LONG_TERM_NOT_SUPPORTED_YET': '요일 공고 출근확인은 아직 지원하지 않아요.',
        'CLAIM_ALREADY_EXISTS': '환급 요청이 진행 중이라 출근 확인을 할 수 없어요.',
        'JOB_NOT_ACTIVE': '진행 중인 공고가 아닙니다.',
        'NO_WORK_TODAY': '오늘 확정된 근무가 없어요. 근무일에 눌러 주세요.',
      };
      if (msg == 'NO_WORK_TODAY') {
        noWorkToday = true;
        _notify();
      }
      onShowSnackbar?.call(errMap[msg] ?? '출근 확인 실패: $msg');
    } on TimeoutException {
      if (!_disposed) onShowSnackbar?.call('위치 확인이 지연되고 있어요. 다시 시도해 주세요.');
    } catch (e) {
      debugPrint('출근 확인 중 오류: $e');
      if (!_disposed) onShowSnackbar?.call(Msg.server);
    } finally {
      if (!_disposed) {
        checkinLoading = false;
        _notify();
      }
    }
  }

  // ─────────────────────────────────────────────
  // 지원 취소
  // ─────────────────────────────────────────────

  Future<void> cancelApplication() async {
    if (_disposed) return;
    final src = jobSource;
    final jobId = int.tryParse(
      (src['id'] ?? src['job_id'] ?? src['jobId'])?.toString() ?? '',
    );
    if (jobId == null) {
      onShowSnackbar?.call('공고 정보가 없어 취소할 수 없어요.');
      return;
    }
    if (isCompleted) {
      onShowSnackbar?.call('이미 완료된 공고는 지원 취소가 불가합니다.');
      return;
    }
    if (hasWorkSession) {
      onShowCalendarBlockedDialog?.call();
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final workerId = prefs.getInt('userId');

    if (workerId == null) {
      onShowSnackbar?.call(Msg.loginExpired);
      return;
    }

    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/applications/cancel'),
        body: {'jobId': jobId, 'workerId': workerId},
      );
      if (_disposed) return;

      String message =
          resp.statusCode == 200
              ? '이 공고에 대한 지원을 취소했어요.'
              : Msg.applyCancelFailed;
      try {
        final data = jsonDecode(resp.body);
        if (data is Map && data['message'] is String) message = data['message'];
      } catch (_) {}

      if (resp.statusCode == 200) {
        status = 'cancelled';
        _notify();
      }
      onShowSnackbar?.call(message);
    } catch (e) {
      debugPrint('지원 취소 중 오류가 발생했습니다: $e');
      if (!_disposed) onShowSnackbar?.call(Msg.applyCancelFailed);
    }
  }

  // ─────────────────────────────────────────────
  // 평가 제출
  // ─────────────────────────────────────────────

  Future<void> submitEvaluation({required bool isGood}) async {
    if (_disposed) return;
    final src = jobSource;
    final targetType = (userType == 'worker') ? 'client' : 'worker';
    final targetIdRaw =
        targetType == 'worker'
            ? (roomWorkerId ?? src['worker_id'] ?? src['workerId'])
            : (roomClientId ?? src['client_id'] ?? src['clientId']);

    final targetId = int.tryParse(targetIdRaw?.toString() ?? '');
    if (targetId == null) {
      onShowSnackbar?.call('평가 대상 정보가 없어요.');
      throw Exception('targetId missing');
    }

    final jobId = int.tryParse(
      (src['job_id'] ?? src['jobId'] ?? src['id'])?.toString() ?? '',
    );
    final resp = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/chat/evaluate'),
      body: {
        'targetId': targetId,
        'targetType': targetType,
        'isGood': isGood,
        'chatRoomId': chatRoomId,
        'jobId': jobId,
      },
    );
    if (_disposed) return;

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      String msg = '평가 저장 실패';
      try {
        final data = jsonDecode(resp.body);
        msg = (data['message'] ?? data['error'] ?? msg).toString();
      } catch (_) {}
      onShowSnackbar?.call(msg);
      throw Exception('submitEvaluation failed: ${resp.statusCode}');
    }
    evaluatedByMe = true;
    _notify();
    onShowSnackbar?.call('고마워요. 다음 채용에 참고할게요');
  }

  // ─────────────────────────────────────────────
  // 이미지 전송
  // ─────────────────────────────────────────────

  Future<void> sendImage(File imageFile) async {
    if (_disposed) return;
    final sender = userType == 'worker' ? 'worker' : 'client';

    final streamedResp = await AuthenticatedHttpClient.sendMultipart((
      token,
    ) async {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/api/chat/upload-image'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['roomId'] = chatRoomId.toString();
      request.fields['sender'] = sender;
      request.files.add(
        await http.MultipartFile.fromPath('image', imageFile.path),
      );
      return request;
    });
    final resp = await http.Response.fromStream(streamedResp);
    if (_disposed) return;

    if (resp.statusCode == 200) {
      final resData = jsonDecode(resp.body);
      final imageUrl = resData['imageUrl'];
      if (imageUrl == null || imageUrl.isEmpty) {
        onShowSnackbar?.call(Msg.server);
        return;
      }
      // 텍스트와 같은 경로(ack·실패 표시·재전송). 예전엔 응답 확인 없이 쏴서
      // 연결이 끊겨 있으면 화면엔 보이는데 상대에겐 안 가는 이미지가 생겼다.
      final clientTempId = _uuid.v4();
      upsertMessage({
        'clientTempId': clientTempId,
        'sender': sender,
        'message': '[이미지]',
        'imageUrl': imageUrl,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'pending': true,
      });
      onScrollToBottom?.call(force: true);
      _emitSend(clientTempId);
    } else {
      debugPrint('이미지 업로드 실패 (${resp.statusCode})');
      onShowSnackbar?.call(Msg.server);
    }
  }
}

/// 출근 확인 상태 응답 → 오늘 출근했나. 서버 `checked_in_today`(12절)를 먼저 본다 —
/// 여러 날 근무에서 첫날 출근 기록 때문에 둘째 날 카드가 도착 전에 '출근함'이 됐다(12-05 시험).
/// 필드가 없는 옛 서버 응답이면 예전처럼 출근 성공 기록이 있으면 출근함
bool checkedInFromStatus(Map data) {
  if (data['message'] != 'CHECKIN_STATUS' || data['status'] != 'success') return false;
  return data.containsKey('checked_in_today') ? data['checked_in_today'] == true : true;
}
