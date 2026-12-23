import 'dart:io';

/// True if the phone can reach the server the khata syncs with.
Future<bool> hasInternet() async {
  try {
    final Socket socket = await Socket.connect(
      'firestore.googleapis.com',
      443,
      timeout: const Duration(seconds: 4),
    );
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}
