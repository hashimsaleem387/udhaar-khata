import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';

/// The web reads the version straight from the file, to save a copy of
/// the khata before an upgrade.
void main() {
  test('reads the version from a real database file', () async {
    sqfliteFfiInit();
    final Directory dir = Directory.systemTemp.createTempSync('udhaar_ver_');
    final String path = '${dir.path}/khata.db';
    for (final int version in [1, 5, 300]) {
      final Database db = await databaseFactoryFfi.openDatabase(path);
      await db.execute('CREATE TABLE IF NOT EXISTS t (a INTEGER)');
      await db.setVersion(version);
      await db.close();
      expect(AppDatabase.versionInFile(File(path).readAsBytesSync()), version);
    }
    dir.deleteSync(recursive: true);
  });

  test('an empty file has no version', () {
    expect(AppDatabase.versionInFile(Uint8List(0)), 0);
  });
}
