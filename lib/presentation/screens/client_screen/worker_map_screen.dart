import 'package:flutter/material.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'worker_map_view.dart';

class WorkerMapScreen extends StatefulWidget {
  const WorkerMapScreen({super.key});

  @override
  State<WorkerMapScreen> createState() => _WorkerMapScreenState();
}

class _WorkerMapScreenState extends State<WorkerMapScreen> {
  @override
  void initState() {
    super.initState();
    // 지도 화면 조회수를 몰랐다 — 탭에서 빼도 되는지 4주 뒤 본다(12-07 출시 설계 §3)
    ScreenAnalyticsService.instance.logScreenView('client_job_map');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AlbailjuAppBar(
        title: '공고 지도',
        brand: true,
        actions: [
          AlbailjuPostJobCta(
            onPressed: () => Navigator.pushNamed(context, "/post_job"),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // 하단 탭바 영역을 침범하지 않게 처리
      body: const SafeArea(top: false, bottom: true, child: WorkerMapView()),
    );
  }
}
