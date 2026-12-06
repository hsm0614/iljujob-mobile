import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_form.dart';
import '../../../data/models/job.dart';

class PostJobScreen extends StatefulWidget {
  const PostJobScreen({super.key});

  @override
  State<PostJobScreen> createState() => _PostJobScreenState();
}

class _PostJobScreenState extends State<PostJobScreen> {
  bool _submitted = false;
  bool _allowPop = false;
  bool _leaveSheetOpen = false;
  Future<void> Function()? _saveDraft;

  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop || !mounted || _leaveSheetOpen) return;

    _leaveSheetOpen = true;
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final isRepost = args?['isRepost'] == true || args?['existingJob'] != null;

    final leave = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LeaveConfirmSheet(canRestoreDraft: !isRepost),
    );

    _leaveSheetOpen = false;
    if (leave != true || !mounted) return;
    try {
      await _saveDraft?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('임시 저장에 실패했어요. 다시 시도해 주세요.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    final bool isRepost = args?['isRepost'] ?? false;
    final Job? existingJob = args?['existingJob'];

    return PopScope(
      // 제출 완료 후엔 확인 없이 그냥 나간다.
      canPop: _submitted || _allowPop,
      onPopInvokedWithResult: (didPop, _) => _onPopInvoked(didPop),
      // 앱바·회색 바탕·흰 카드 틀 제거 — 폼이 화면 전체를 쓰고 자기 상단 줄(뒤로·제목·진행 바)을 가진다
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: PostJobForm(
          workSlot: args?['workSlot'],
          isRepost: isRepost,
          existingJob: existingJob,
          onDraftSaverReady: (saveDraft) => _saveDraft = saveDraft,
          onSubmitComplete: () => setState(() => _submitted = true),
        ),
      ),
    );
  }
}

class _LeaveConfirmSheet extends StatelessWidget {
  final bool canRestoreDraft;
  const _LeaveConfirmSheet({required this.canRestoreDraft});

  // 나가기 = true · 계속 작성 = false · 바깥을 눌러 닫으면 null(머무름)
  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: '작성 중인 공고가 있어요',
      closeButton: false,
      body: Text(
        canRestoreDraft
            ? '공고 정보는 임시 저장돼요. 사진은 다시 추가해야 해요.'
            : '다시 올리기 내용은 임시 저장되지 않아요. 이 화면에서 나갈까요?',
        style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
      ),
      bodyPadding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      bottom: AppSheetFrame.actions(
        cancelLabel: '나가기',
        onCancel: () => Navigator.of(context).pop(true),
        confirmLabel: '계속 작성하기',
        onConfirm: () => Navigator.of(context).pop(false),
      ),
    );
  }
}
