import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _onLine;

/// True if the browser says it is connected.
Future<bool> hasInternet() async => _onLine;
