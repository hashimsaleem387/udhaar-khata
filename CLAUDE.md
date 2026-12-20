# Udhaar Khata (Flutter)
- Stack: Flutter + Dart, state: plain `setState` + `ChangeNotifier` controllers (no Riverpod/Provider), DB: SQLite via `sqflite` (`sqflite_common_ffi_web` on web)
- Structure: lib/core (theme, utils), lib/data (database + repositories), lib/models, lib/services, lib/screens, lib/widgets
- Rules: null-safe, small widgets, no unused imports, run `flutter analyze` before done
- Don't read: build/, .dart_tool/, ios/Pods/, *.g.dart
