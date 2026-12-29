import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../config/constants.dart';
import 'authenticated_http_client.dart';

// 광고 직접 등록(12-11) — 홈 배너 30일 하나. 저장 → 주문 → 결제창 → 확인.
// 서버 API: backend docs/superpowers/plans/2026-12-11-ad-pay-api.md

/// 아이폰의 '광고 하기'는 앱 밖 브라우저로 열린다(12-11 대표). 서버 값(mine의 ios_web)으로 켜고 끈다 — 못 읽으면 안 보인다.
/// 안드로이드는 앱 안에서 하므로 늘 켜짐. 값·결제 이야기는 아이폰 화면에 쓰지 않는다(애플 3.1.1)
final adEntryOn = ValueNotifier<bool>(!Platform.isIOS);

Future<void> loadAdEntry() async {
  if (!Platform.isIOS) return;
  try {
    final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/ad-requests/mine'));
    if (r.statusCode == 200) adEntryOn.value = (jsonDecode(r.body) as Map)['ios_web'] == true;
  } catch (_) {}
}

/// '광고 하기'·광고 알림을 눌렀을 때. [mine]이면 내 광고 목록(알림)
Future<void> openAds(NavigatorState nav, {bool mine = false, int? jobId}) async {
  if (!Platform.isIOS) {
    nav.pushNamed('/promotion');
    return;
  }
  if (!adEntryOn.value) await loadAdEntry(); // 알림으로 막 켰을 때
  if (!adEntryOn.value) return;
  await launchUrl(
    Uri.parse('https://albailju.co.kr/employer/ads${mine ? '' : '/new'}?from=ios_app${jobId == null || mine ? "" : "&jobId=$jobId"}'),
    mode: LaunchMode.externalApplication,
  );
}

class AdEligibleJob {
  const AdEligibleJob({required this.id, required this.title, this.location, this.endDate});
  final int id;
  final String title;
  final String? location;

  /// 근무가 끝나는 날 'YYYY-MM-DD'. 없으면 상시
  final String? endDate;
}

class AdRequestSummary {
  const AdRequestSummary({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    this.paid = false,
    this.reviewNote,
    this.companyName,
    this.subtitle,
    this.description,
    this.imageUrl,
    this.destinationType,
    this.destinationUrl,
    this.jobId,
    this.contactPhone,
    this.startDate,
    this.startAt,
    this.endAt,
  });
  final int id;
  final String kind;
  final String title;
  final String status;
  final bool paid;
  final String? reviewNote;
  final String? companyName;
  final String? subtitle;
  final String? description;
  final String? imageUrl;
  final String? destinationType;
  final String? destinationUrl;
  final int? jobId;
  final String? contactPhone;
  final String? startDate;
  final DateTime? startAt, endAt;

  bool get canPay => kind == 'home_banner' && status == 'payment_pending';
  bool get canFix => kind == 'home_banner' && status == 'changes_requested' && paid;
}

bool bannerInProgress(AdRequestSummary ad) =>
    ad.kind == 'home_banner' && ad.jobId != null && !const {'ended', 'refunded', 'rejected', 'cancelled', 'canceled'}.contains(ad.status);

class AdRequestDraft {
  const AdRequestDraft({
    this.requestId,
    required this.companyName,
    required this.title,
    required this.destinationType,
    this.subtitle = '',
    this.description = '',
    this.destinationUrl,
    this.jobId,
    this.contactPhone,
    this.startDate = '',
    this.imageFile,
  });
  final int? requestId;
  final String companyName;
  final String title;
  final String subtitle;
  final String description;
  final String destinationType;
  final String? destinationUrl;
  final int? jobId;
  final String? contactPhone;

  /// 'YYYY-MM-DD', 비우면 바로
  final String startDate;
  final File? imageFile;
}

/// 결제창에 넘길 주문 — 금액은 서버가 정한 값
typedef AdOrder = ({String merchantUid, int amount, String name, String? userCode, String tel});

class AdAlreadyPaid implements Exception {}

abstract class AdRequestApi {
  Future<List<AdEligibleJob>> fetchEligibleJobs();
  Future<List<AdRequestSummary>> fetchMine();
  Future<int> submit(AdRequestDraft draft);
  Future<AdOrder> order(int id, {required String name});

  /// 결제 확인. 두 번 결제됐으면 안내 문구
  Future<String?> complete(int id, {required String impUid, required String merchantUid});
}

class AdRequestService implements AdRequestApi {
  static Map<String, dynamic> _json(String body) {
    try {
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<List<AdRequestSummary>> fetchMine() async {
    final response = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/ad-requests/mine'));
    if (response.statusCode != 200) throw Exception('광고를 불러오지 못했어요.');
    final rows = jsonDecode(response.body)['requests'] as List<dynamic>;
    return rows
        .map(
          (row) => AdRequestSummary(
            id: (row['id'] as num).toInt(),
            kind: row['kind'] as String,
            title: row['title'] as String,
            status: (row['status'] == 'refunded' ? 'refunded' : row['display_status'] ?? row['status']) as String,
            paid: row['paid_at'] != null,
            reviewNote: row['review_note'] as String?,
            companyName: row['company_name'] as String?,
            subtitle: row['subtitle'] as String?,
            description: row['description'] as String?,
            imageUrl: row['image_url'] as String?,
            destinationType: row['destination_type'] as String?,
            destinationUrl: row['destination_url'] as String?,
            jobId: (row['job_id'] as num?)?.toInt(),
            contactPhone: row['contact_phone'] as String?,
            startDate: row['desired_start_date'] as String?,
            startAt: DateTime.tryParse('${row['start_at'] ?? ''}'),
            endAt: DateTime.tryParse('${row['end_at'] ?? ''}'),
          ),
        )
        .toList();
  }

  @override
  Future<List<AdEligibleJob>> fetchEligibleJobs() async {
    final response = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/ad-requests/my-jobs'));
    if (response.statusCode != 200) throw Exception('공고를 불러오지 못했어요.');
    final jobs = (jsonDecode(response.body)['jobs'] as List<dynamic>);
    return jobs
        .map(
          (job) => AdEligibleJob(
            id: (job['id'] as num).toInt(),
            title: job['title'] as String,
            location: job['location'] as String?,
            endDate: job['end_date'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<int> submit(AdRequestDraft draft) async {
    final id = draft.requestId;
    final response = await AuthenticatedHttpClient.sendMultipart((token) async {
      final request = http.MultipartRequest(id == null ? 'POST' : 'PUT', Uri.parse('$baseUrl/api/ad-requests${id == null ? '' : '/$id'}'));
      request.headers['Authorization'] = 'Bearer $token';
      request.fields.addAll({
        'pay_first': '1',
        'kind': 'home_banner',
        'company_name': draft.companyName,
        'title': draft.title,
        'subtitle': draft.subtitle,
        'description': draft.description,
        'destination_type': draft.destinationType,
        if (draft.destinationUrl != null) 'destination_url': draft.destinationUrl!,
        if (draft.jobId != null) 'job_id': '${draft.jobId}',
        if (draft.contactPhone != null) 'contact_phone': draft.contactPhone!,
        'desired_start_date': draft.startDate,
      });
      if (draft.imageFile != null) request.files.add(await http.MultipartFile.fromPath('image', draft.imageFile!.path));
      return request;
    });
    final body = _json(await response.stream.bytesToString());
    if (response.statusCode != (id == null ? 201 : 200)) throw Exception(body['message'] ?? '저장하지 못했어요. 잠시 뒤 다시 눌러 주세요.');
    return (body['id'] as num).toInt();
  }

  @override
  Future<AdOrder> order(int id, {required String name}) async {
    final r = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/ad-requests/$id/order'),
      body: {
        'buyer': {'name': name, 'companyName': name},
      },
    );
    final b = _json(r.body);
    if (b['code'] == 'AD_ALREADY_PAID') throw AdAlreadyPaid();
    if (r.statusCode != 200 || b['ok'] != true) throw Exception(b['message'] ?? '결제창을 열지 못했어요. 다시 눌러 주세요.');
    return (
      merchantUid: '${b['merchantUid']}',
      amount: (b['amount'] as num).toInt(),
      name: '${(b['product'] as Map?)?['name'] ?? '홈 배너 30일'}',
      userCode: b['portoneUserCode'] as String?,
      tel: '${(b['buyer'] as Map?)?['tel'] ?? ''}',
    );
  }

  @override
  Future<String?> complete(int id, {required String impUid, required String merchantUid}) async {
    final r = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/ad-requests/$id/complete'),
      body: {'impUid': impUid, 'merchantUid': merchantUid},
    );
    final b = _json(r.body);
    if (r.statusCode != 200 || b['ok'] != true) throw Exception(b['message'] ?? '결제를 확인하지 못했어요.');
    return (b['grant'] as Map?)?['conflict'] == 'ad_already_paid' ? '${b['message'] ?? '두 번 결제됐어요. 고객센터로 알려 주세요.'}' : null;
  }
}
