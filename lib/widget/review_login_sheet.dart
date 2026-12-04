// 아이디로 로그인(앱스토어 심사용, 12-04 Apple 거절 Guideline 2.1(a)).
// 우리 앱은 본인인증·카카오·Apple로만 들어와 심사원이 내용이 찬 계정에 못 들어갔다.
// 아이디·비밀번호는 서버에만 있다 — 앱에는 없다. 맞으면 소셜 로그인과 같은 응답을 돌려준다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/app_theme.dart';
import '../config/constants.dart';

/// [path]: 'api/client/social-login' 또는 'api/worker/social/login'. 성공하면 서버 응답, 닫으면 null.
Future<Map<String, dynamic>?> showReviewLoginSheet(BuildContext context, {required String path}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bgCard,
    builder: (_) => _ReviewLoginBody(path: path),
  );
}

class _ReviewLoginBody extends StatefulWidget {
  final String path;
  const _ReviewLoginBody({required this.path});
  @override
  State<_ReviewLoginBody> createState() => _ReviewLoginBodyState();
}

class _ReviewLoginBodyState extends State<_ReviewLoginBody> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/${widget.path}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'provider': 'review', 'loginId': _id.text.trim(), 'password': _pw.text}),
      );
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (!mounted) return;
      if (data['success'] == true) {
        Navigator.pop(context, data);
      } else {
        setState(() => _error = data['message']?.toString() ?? 'ID or password is incorrect.');
      }
    } catch (_) {
      if (mounted) setState(() => _error = '연결하지 못했어요. Could not connect.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('아이디로 로그인 · Sign in with ID', style: AppTextStyles.h2),
            const SizedBox(height: 16),
            TextField(
              controller: _id,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: _deco('아이디 (ID)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pw,
              obscureText: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _login(),
              decoration: _deco('비밀번호 (Password)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _busy ? null : _login,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('로그인 · Sign in'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
