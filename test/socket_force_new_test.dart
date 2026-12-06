import 'package:flutter_test/flutter_test.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

// 12-06: 주소에 경로가 없으면 socket_io_client가 첫 소켓을 계속 돌려준다(처음 토큰 그대로).
// 계정을 바꾼 뒤 알바생 글이 사장님 글로 저장된 원인. 화면 소켓은 forceNew로 만든다.
void main() {
  test('경로 없는 주소: forceNew 없으면 같은 소켓, 있으면 새 소켓', () {
    const url = 'https://example.invalid';
    final a = IO.io(url, {'transports': ['websocket'], 'autoConnect': false, 'auth': {'token': 'A'}});
    final b = IO.io(url, {'transports': ['websocket'], 'autoConnect': false, 'auth': {'token': 'B'}});
    expect(identical(a, b), isTrue);
    expect(a.auth, {'token': 'A'});

    final c = IO.io(url, {'transports': ['websocket'], 'forceNew': true, 'autoConnect': false, 'auth': {'token': 'C'}});
    expect(identical(a, c), isFalse);
    expect(c.auth, {'token': 'C'});
  });
}
