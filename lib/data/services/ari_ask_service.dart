import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/constants.dart';
import 'ari_service.dart' show AriException;
import 'authenticated_http_client.dart';

/// 아리에게 부탁하기 · 아리가 한 일(12-08 아리 비서·에이전트 B·C·F).
/// 서버 /api/ari/ask · /api/ari/actions. 설계: backend docs/superpowers/plans/2026-12-08-ari-assistant-agent.md
/// 서버는 실행하지 않는다 — 확인 카드의 request를 사장님이 [보내기]로 누를 때 [runCard]가 기존 API를 부른다(권한·402 그대로).
class AriAskService {
  static Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse('$baseUrl$path');
    final r =
        method == 'GET'
            ? await AuthenticatedHttpClient.get(uri)
            : method == 'DELETE'
            ? await AuthenticatedHttpClient.delete(uri)
            : await AuthenticatedHttpClient.postJson(uri, body: body);
    Map<String, dynamic> m;
    try {
      m = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    } catch (_) {
      m = const {};
    }
    if (r.statusCode >= 300) {
      throw AriException(m['message']?.toString() ?? '잠시 후 다시 해 주세요.', m['code']?.toString());
    }
    return m;
  }

  static bool? _enabled;

  /// 입력창을 보여 줄지(시범 가게 사장님 · 그 가게 직원 알바생). 한 번 묻고 기억한다
  static Future<bool> enabled() async {
    if (_enabled != null) return _enabled!;
    try {
      _enabled = (await _send('GET', '/api/ari/ask'))['enabled'] == true;
    } catch (_) {
      return false; // 실패는 기억하지 않는다 — 다음에 다시 묻는다
    }
    return _enabled!;
  }

  /// {answer, cards: [...], tools, unknown?, limited?, remaining}
  /// [fresh] = [+ 새 대화] 첫 말(12-11) — 서버가 앞 대화를 잊고 답한다
  static const workQueries = {
    '근무 제안할 대화 보기', '근무 제안할 대화 다음', '오늘·내일 출근 확인',
    '오늘 출근 기록 대조', '내일 출근 미응답자', '출근 확인 다음',
    '오늘 내일 출근 확인', '오늘 출근 확인', '내일 출근 확인', '출근 미응답자 보여 줘',
  };

  static Future<Map<String, dynamic>> ask(String text, {bool fresh = false, bool workLookup = false}) =>
      _send('POST', '/api/ari/ask', {'text': text, 'history': const [], if (fresh) 'fresh': true, if (workLookup) 'work_lookup': true});

  /// 아리가 먼저 챙길 일(12-11) — {kind, text(하는 말), ask(누르면 보낼 말)}. 채팅 탭 빨간 숫자·아리 첫마디가 같이 쓴다
  static List<Map<String, dynamic>> todos = const [];

  /// 아직 안 본 챙길 일 수. 아리 대화를 열면 0이 되고([seeTodos]), 다른 일이 생기면 다시 뜬다
  static final todoCount = ValueNotifier<int>(0);
  static String get todoKey => todos.map((t) => t['text']).join('|');
  static const _seenKey = 'ari_todos_seen';
  static DateTime? _todosAt;

  /// 채팅 안 읽은 수(30초)마다 불러도 서버에는 3분에 한 번만 묻는다
  static Future<void> loadTodos({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _todosAt != null && now.difference(_todosAt!) < const Duration(minutes: 3)) return;
    _todosAt = now;
    try {
      if (!await enabled()) return;
      todos =
          ((await _send('GET', '/api/ari/todos?work_lookup=1'))['todos'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
      final p = await SharedPreferences.getInstance();
      todoCount.value = p.getString(_seenKey) == todoKey ? 0 : todos.length;
    } catch (_) {
      // 조용히 — 숫자만 안 뜬다
    }
  }


  static Future<void> seeTodos() async {
    todoCount.value = 0;
    (await SharedPreferences.getInstance()).setString(_seenKey, todoKey);
  }

  /// 아리 대화방(12-08) — 오래된 것부터. before(id)를 주면 그보다 앞의 것
  static Future<List<Map<String, dynamic>>> chat({int? before, void Function(bool)? onWorkLookup}) async {
    final data = await _send('GET', '/api/ari/chat${before == null ? '?work_lookup=1' : '?before=$before'}');
    onWorkLookup?.call(data['work_lookup'] == true);
    return (data['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
  }

  static Future<void> clearChat() => _send('DELETE', '/api/ari/chat');

  /// 아리가 기억하는 것(12-09) — kind: said(말한 것)·learned(기록에서 알아낸 것)
  static Future<List<Map<String, dynamic>>> memory() async =>
      ((await _send('GET', '/api/ari/memory'))['memory'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  static Future<void> forget(Object id) => _send('DELETE', '/api/ari/memory/$id');

  /// 대화 속 확인 카드를 '보냄(sent)/안 함(skipped)'으로 굳힌다
  static Future<void> cardState(Object msgId, Object cardId, String state) =>
      _send('POST', '/api/ari/chat/$msgId/cards/$cardId', {'state': state});

  static Future<List<Map<String, dynamic>>> actions() async =>
      ((await _send('GET', '/api/ari/actions'))['actions'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  /// 확인 카드 [보내기] — 카드가 가진 기존 API 그대로(body에 source='ari'가 들어 있어 서버가 '아리가 한 일'에 남긴다)
  static Future<Map<String, dynamic>> runCard(Map request) {
    final path = '${request['path']}';
    if (!path.startsWith('/api/ari/')) throw AriException('할 수 없는 부탁이에요.');
    return _send('${request['method'] ?? 'POST'}', path, (request['body'] as Map?)?.cast<String, dynamic>());
  }

  /// 아리가 한 일 [취소] — 남겨 둔 되돌리기 API를 부르고, 그 기록을 '취소함'으로
  static Future<void> undo(Map action) async {
    final u = action['undo'] as Map?;
    if (u == null) return;
    final path = '${u['path']}';
    if (!path.startsWith('/api/ari/')) return;
    await _send('${u['method'] ?? 'DELETE'}', '$path?source=ari&ari_action_id=${action['id']}', {
      'source': 'ari',
      'ari_action_id': action['id'],
    });
  }
}
