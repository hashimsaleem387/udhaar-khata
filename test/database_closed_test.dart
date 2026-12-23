import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/app_database.dart';
import 'package:udhaar_khata/data/khata_registry.dart';
import 'package:udhaar_khata/data/customer_repository.dart';
import 'package:udhaar_khata/models/customer.dart';

// BUG (found on a real phone): "Add customer" said "Could not save".
//
// When the app opens an existing database it first peeks at its version
// (to back it up before an upgrade). sqflite hands out the SAME open
// connection to everyone who opens the same file. So when the peek closed
// "its" connection, it closed the app's connection too. The daily
// background check does this peek while the app is open, and after that
// every save failed with `database_closed`.
void main() {
  late Directory tempDir;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('udhaar_closed_');
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  test('peeking at the version never closes the open database', () async {
    final String path = join(tempDir.path, KhataRegistry.firstLocalFile);
    final AppDatabase app = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: path,
    );
    final CustomerRepository customers = CustomerRepository(app);
    await customers.insertCustomer(
      Customer(name: 'First', createdAt: DateTime(2026, 12, 22)),
    );

    // What the background check does while the app is open.
    final int version = await AppDatabase.peekVersion(databaseFactoryFfi, path);
    expect(version, greaterThan(0));

    // The app must still be able to save: a customer with a name only.
    final int id = await customers.insertCustomer(
      Customer(name: 'Name only', createdAt: DateTime(2026, 12, 22)),
    );
    final Customer? saved = await customers.getCustomer(id);
    expect(saved?.name, 'Name only');
    expect(saved?.phone, isNull);
    await app.close();
  });

  test('if something else closes the database, saving still works', () async {
    final String path = join(tempDir.path, KhataRegistry.firstLocalFile);
    final AppDatabase app = AppDatabase(
      factoryOverride: databaseFactoryFfi,
      pathOverride: path,
    );
    final CustomerRepository customers = CustomerRepository(app);
    await customers.insertCustomer(
      Customer(name: 'First', createdAt: DateTime(2026, 12, 22)),
    );
    // Another part of the process closes the shared connection.
    final Database other = await databaseFactoryFfi.openDatabase(path);
    await other.close();
    await Future<void>.delayed(const Duration(milliseconds: 2100));

    final int id = await customers.insertCustomer(
      Customer(name: 'After close', createdAt: DateTime(2026, 12, 22)),
    );
    expect((await customers.getCustomer(id))?.name, 'After close');
    expect(await customers.getCustomers(), hasLength(2));
    await app.close();
  });
}
