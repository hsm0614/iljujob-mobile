import 'dart:convert';

import 'package:iljujob/utils/work_days.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/main.dart' show openChatRoomById;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../widget/app_toss.dart';
import '../../../widget/app_ui.dart';
import '../../chat/chat_list_screen.dart' show chatListStage, chatWorkDayText;

/// 근무 제안이 오간 대화방들. 채팅 목록과 같은 응답·같은 상태 규칙을 쓴다(12-25 개편) —
/// 날짜별 답·계약서 원본은 서버가 목록으로 주지 않으므로 여기서 짐작하지 않고 그 대화방에서 보여 준다.
Future<List<Map<String, dynamic>>> fetchWorkRequests() async {
  final p = await SharedPreferences.getInstance();
  final id = p.getInt('userId');
  final res = await AuthenticatedHttpClient.get(
    Uri.parse('$baseUrl/api/chat/list?userType=worker${id == null ? '' : '&userId=$id'}'),
  ).timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) throw Exception('${res.statusCode}');
  return (jsonDecode(res.body) as List)
      .whereType<Map>()
      .where((c) => '${c['work_status'] ?? ''}'.isNotEmpty && (int.tryParse('${c['job_id'] ?? ''}') ?? 0) > 0)
      .map((c) => Map<String, dynamic>.from(c))
      .toList();
}

bool needsAnswer(Map c) => chatListStage(c, isWorker: true)?.needsAction ?? false;

class WorkRequestsScreen extends StatefulWidget {
  const WorkRequestsScreen({super.key});

  @override
  State<WorkRequestsScreen> createState() => _WorkRequestsScreenState();
}

class _WorkRequestsScreenState extends State<WorkRequestsScreen> {
  late Future<List<Map<String, dynamic>>> _rooms = fetchWorkRequests();

  Future<void> _reload() async {
    final next = fetchWorkRequests();
    setState(() => _rooms = next);
    await next.then((_) {}, onError: (_) {}); // 실패는 화면이 그린다
  }

  Widget _row(Map<String, dynamic> c) {
    final stage = chatListStage(c, isWorker: true);
    final days = dayStatusLine(parseWorkDays(c['work_days']), isWorker: true);
    final day = days == null ? chatWorkDayText(c) : '';
    return InkWell(
      onTap: () async {
        final id = int.tryParse('${c['id']}');
        if (id == null) return;
        await openChatRoomById(id);
        if (mounted) await _reload(); // 방에서 답하고 돌아오면 상태가 바뀐다
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${c['client_company_name'] ?? '업체'}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text([if (day.isNotEmpty) day, '${c['job_title'] ?? '공고 제목 없음'}'].join(' · '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
              if (days != null) Text(keepWords(days), style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
              if (stage != null) ...[
                const SizedBox(height: 6),
                TossBadge(stage.label, tone: stage.needsAction ? TossBadgeTone.orange : TossBadgeTone.neutral),
              ],
            ]),
          ),
          tossChevron,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bgPage,
    appBar: AppBar(title: const Text('근무 제안과 계약서')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _rooms,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) return const AppSkeletonList();
        if (s.hasError) {
          return AppEmptyState(
            icon: Icons.error_outline_rounded,
            title: '제안을 불러오지 못했어요',
            message: '받은 제안이 없다는 뜻이 아니에요.',
            actionLabel: '다시 시도',
            onAction: _reload,
            secondaryAction: true,
          );
        }
        final todo = s.data!.where(needsAnswer).toList();
        final rest = s.data!.where((c) => !needsAnswer(c)).toList();
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(top: 8, bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (s.data!.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 100),
                  child: AppEmptyState(
                    icon: Icons.event_note_outlined,
                    title: '아직 받은 근무 제안이 없어요',
                    message: '사장님이 날짜와 시급을 보내면 여기에 모여요.',
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(keepWords('누르면 대화방이 열려요. 날짜별 답과 계약서는 그 안의 근무 약속에서 볼 수 있어요.'),
                      style: AppTextStyles.body2),
                ),
              if (todo.isNotEmpty) TossCard(title: '답변 필요 ${todo.length}건', children: [for (final c in todo) _row(c)]),
              if (rest.isNotEmpty) TossCard(title: '그 밖의 제안과 근무', children: [for (final c in rest) _row(c)]),
            ],
          ),
        );
      },
    ),
  );
}
