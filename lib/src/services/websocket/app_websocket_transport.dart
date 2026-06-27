import 'dart:io';

abstract interface class AppWebSocketConnection {
  Stream<String> get messages;

  Future<void> send(String text);

  Future<void> close([int? code, String? reason]);
}

abstract interface class AppWebSocketTransport {
  Future<AppWebSocketConnection> connect(Uri uri);
}

class DartIoWebSocketTransport implements AppWebSocketTransport {
  const DartIoWebSocketTransport();

  @override
  Future<AppWebSocketConnection> connect(Uri uri) async {
    final socket = await WebSocket.connect(uri.toString());
    return _DartIoWebSocketConnection(socket);
  }
}

class _DartIoWebSocketConnection implements AppWebSocketConnection {
  _DartIoWebSocketConnection(WebSocket socket)
    : _socket = socket,
      _messages = socket
          .where((event) => event is String)
          .cast<String>()
          .asBroadcastStream();

  final WebSocket _socket;
  final Stream<String> _messages;

  @override
  Stream<String> get messages => _messages;

  @override
  Future<void> send(String text) {
    _socket.add(text);
    return Future<void>.value();
  }

  @override
  Future<void> close([int? code, String? reason]) {
    return _socket.close(code, reason);
  }
}
