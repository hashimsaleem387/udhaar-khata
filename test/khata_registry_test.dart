import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:udhaar_khata/data/khata_registry.dart';
import 'package:udhaar_khata/models/shop_info.dart';

/// Which khata is open, and that accounts and shops never share a file.
void main() {
  late Directory dir;
  late KhataRegistry registry;

  setUpAll(sqfliteFfiInit);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('udhaar_registry_');
    registry = KhataRegistry(
      factoryOverride: databaseFactoryFfi,
      folderOverride: dir.path,
    );
  });
  tearDown(() async {
    await registry.close();
    dir.deleteSync(recursive: true);
  });

  const ShopInfo a = ShopInfo(id: 'A', name: 'Shop A', isOwner: true);
  const ShopInfo b = ShopInfo(id: 'B', name: 'Shop B');

  test('at first the old khata file is open', () async {
    expect(await registry.active(), isNull);
    expect(await registry.activeFile(), 'udhaar_khata.db');
  });

  test('every shop, and every account in it, has its own file', () async {
    await registry.saveShop('me', a);
    await registry.saveShop('me', b);
    await registry.saveShop('other', a);
    final Set<String?> files = {
      await registry.fileOf('A', 'me'),
      await registry.fileOf('B', 'me'),
      await registry.fileOf('A', 'other'),
      await registry.localFile(),
    };
    expect(files, hasLength(4));
    expect(files, isNot(contains(null)));

    await registry.openShop('A', 'me');
    expect(await registry.activeFile(), await registry.fileOf('A', 'me'));
    await registry.openLocal();
    expect(await registry.activeFile(), 'udhaar_khata.db');
  });

  test(
    'an account only sees its own shops, not ones it was removed from',
    () async {
      await registry.saveShop('me', a);
      await registry.saveShop('me', b);
      await registry.saveShop('other', b);
      await registry.markRemoved('B', 'me');
      expect((await registry.shopsOf('me')).map((s) => s.id), ['A']);
      expect((await registry.shopsOf('other')).map((s) => s.id), ['B']);
      // Let in again: the same file as before.
      final String? file = await registry.fileOf('B', 'me');
      await registry.saveShop('me', b);
      expect((await registry.shopsOf('me')).map((s) => s.id), ['A', 'B']);
      expect(await registry.fileOf('B', 'me'), file);
    },
  );

  test('new details never change the file; details are kept', () async {
    await registry.saveShop('me', a);
    final String? file = await registry.fileOf('A', 'me');
    await registry.saveShop(
      'me',
      a.copyWith(name: 'New name', city: 'Lahore', logo: 'abc'),
    );
    final ShopInfo saved = (await registry.shopsOf('me')).single;
    expect((saved.name, saved.city, saved.logo), ('New name', 'Lahore', 'abc'));
    expect(saved.isOwner, isTrue);
    expect(await registry.fileOf('A', 'me'), file);
  });

  test('after a move the phone khata starts empty, once', () async {
    await registry.retireLocalFile('udhaar_khata.db');
    final String next = await registry.localFile();
    expect(next, isNot('udhaar_khata.db'));
    // Doing it again for the same file changes nothing.
    await registry.retireLocalFile('udhaar_khata.db');
    expect(await registry.localFile(), next);
  });
}
