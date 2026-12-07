import 'dart:convert';

import 'package:geolocator/geolocator.dart';

import '../../config/constants.dart';
import 'authenticated_http_client.dart';
import 'install_tracker.dart';

/// 위치로 출근 확인 한 번의 결과.
/// - [ok]: 출근으로 남음
/// - [reason]: 사장님께 '출근 요청'으로 넘길 수 있는 실패(거리 밖·위치 거부·측정 실패 …)
/// - [message]: 요청으로 넘길 수 없는 실패의 안내 문구 · [code]: 서버 코드(NO_WORK_TODAY 등)
typedef CheckinResult = ({
  bool ok,
  String? reason,
  bool settings,
  String? message,
  String? code,
  int? distanceM,
  int? radiusM,
});

/// 채팅방과 알바생 '내 활동' 출근 카드가 같이 쓰는 위치 출근 확인(12-07 — 카드에서 누르면
/// 채팅으로 넘어가 한 번 더 눌러야 했다). 화면 상태는 부르는 쪽이 다룬다.
Future<CheckinResult> attendanceCheckinHere({
  required int jobId,
  int? confirmationId,
}) async {
  CheckinResult fail({String? reason, bool settings = false, String? message, String? code}) =>
      (ok: false, reason: reason, settings: settings, message: message, code: code, distanceM: null, radiusM: null);

  late final Position position;
  try {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      return fail(reason: '위치 거부', settings: permission == LocationPermission.deniedForever);
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return fail(reason: '측정 실패');
    }
    position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 10),
      ),
    );
  } on PermissionDeniedException {
    return fail(reason: '위치 거부');
  } catch (_) {
    return fail(reason: '측정 실패');
  }

  final installId = await InstallTracker.existingId();
  final resp = await AuthenticatedHttpClient.postJson(
    Uri.parse('$baseUrl/api/attendance/checkin'),
    body: {
      'jobId': jobId,
      if (installId != null) 'install_id': installId,
      if (confirmationId != null) 'confirmation_id': confirmationId,
      'lat': position.latitude,
      'lng': position.longitude,
      'accuracy_m': position.accuracy,
    },
  );

  Map<String, dynamic> data = {};
  try {
    final decoded = jsonDecode(resp.body);
    if (decoded is Map<String, dynamic>) data = decoded;
  } catch (_) {}

  final msg = (data['detail'] ?? data['message'] ?? 'UNKNOWN').toString();
  if (resp.statusCode == 200 && msg == 'CHECKIN_OK') {
    return (
      ok: true, reason: null, settings: false, message: null, code: null,
      distanceM: (data['distance_m'] as num?)?.toInt(), radiusM: (data['radius_m'] as num?)?.toInt(),
    );
  }

  if (resp.statusCode == 409) {
    final reason = switch (data['code'] ?? msg) {
      'OUT_OF_RADIUS' => '거리 밖',
      'LOW_GPS_ACCURACY' => '정확도 낮음',
      'JOB_LOCATION_MISSING' => '매장 위치 없음',
      'CHECKIN_REQUEST_REQUIRED' => '기기 확인 필요',
      _ => null,
    };
    if (reason != null) return fail(reason: reason);
  }

  const errMap = {
    'CHECKIN_DEADLINE_PASSED': '출근 확인 가능 시간이 지났어요.',
    'JOB_LOCATION_MISSING': '공고 위치 정보가 없어 출근 확인이 불가합니다.',
    'LONG_TERM_NOT_SUPPORTED_YET': '요일 공고 출근확인은 아직 지원하지 않아요.',
    'CLAIM_ALREADY_EXISTS': '환급 요청이 진행 중이라 출근 확인을 할 수 없어요.',
    'JOB_NOT_ACTIVE': '진행 중인 공고가 아닙니다.',
    'NO_WORK_TODAY': '오늘 확정된 근무가 없어요. 근무일에 눌러 주세요.',
    'TOO_EARLY': '근무 2시간 전부터 출근할 수 있어요.',
    'ENDED': '근무 시간이 지났어요.',
  };
  final message = switch (msg) {
    'OUT_OF_RADIUS' => '현장 반경 밖입니다. (${data['distance_m']}m / ${data['radius_m']}m)',
    'LOW_GPS_ACCURACY' => 'GPS 정확도가 낮아요. (${data['accuracy_m']}m)',
    _ => errMap[msg] ?? '출근 확인 실패: $msg',
  };
  return fail(message: message, code: msg);
}
