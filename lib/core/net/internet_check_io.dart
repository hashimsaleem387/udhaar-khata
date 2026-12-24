import 'dart:io';
import 'package:flutter/foundation.dart';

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
  } catch (error) {
    // Failing IS the answer: there is no internet.
    debugPrint('Internet check: ${error.runtimeType}');
    return false;
  }
}
