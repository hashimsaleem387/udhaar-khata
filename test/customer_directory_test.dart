import 'package:flutter_test/flutter_test.dart';

import 'package:udhaar_khata/models/customer.dart';
import 'package:udhaar_khata/models/open_credit.dart';
import 'package:udhaar_khata/models/scores.dart';
import 'package:udhaar_khata/services/customer_directory.dart';

/// Tests for the Customers Directory: search, filters and sorting.
/// Amounts are in paisa.
void main() {
  // "Now" is 19 Dec 2026, 3 PM. Grace is 1 day.
  final DateTime now = DateTime(2026, 12, 19, 15);

  Customer customer(
    int id,
    String name, {
    String? phone,
    int balance = 0,
    List<OpenCredit> open = const [],
    DateTime? oldest,
    DateTime? lastActivity,
    int? limit,
  }) {
    return Customer(
      id: id,
      name: name,
      phone: phone,
      createdAt: DateTime(2026, 1, 1),
      balancePaisa: balance,
      openCredits: open,
      oldestUnpaidAt: oldest,
      lastActivityAt: lastActivity,
      creditLimitPaisa: limit,
    );
  }

  OpenCredit due(int month, int day, int paisa) =>
      OpenCredit(dueDate: DateTime(2026, month, day), remainingPaisa: paisa);

  final Customer zahid = customer(
    1,
    'Zahid Khan',
    phone: '+923001234567',
    balance: 50000,
    open: [due(12, 10, 50000)], // 9 days past due: overdue
    oldest: DateTime(2026, 12, 3),
    lastActivity: DateTime(2026, 12, 3),
  );
  final Customer bilal = customer(
    2,
    'bilal',
    phone: '+923451112233',
    balance: 120000,
    open: [due(12, 28, 120000)], // not due yet
    oldest: DateTime(2026, 12, 18),
    lastActivity: DateTime(2026, 12, 18),
  );
  final Customer urdu = customer(3, 'زاہد خان'); // cleared, no activity
  final Customer old = customer(
    4,
    'Asif',
    balance: 30000,
    open: [due(11, 1, 30000)], // 48 days past due: high risk
    oldest: DateTime(2026, 10, 25),
    lastActivity: DateTime(2026, 12, 15),
  );
  final List<Customer> all = [zahid, bilal, urdu, old];

  final DirectoryContext context = DirectoryContext(
    now: now,
    graceDays: 1,
    brokenPromiseIds: {2},
    promiseTodayIds: {1},
  );

  List<int?> ids(List<Customer> list) => [for (final c in list) c.id];

  group('search', () {
    test('name: any part, capitals and spaces do not matter', () {
      expect(matchesQuery(zahid, '  zahid '), isTrue);
      expect(matchesQuery(zahid, 'KHAN'), isTrue);
      expect(matchesQuery(zahid, 'bilal'), isFalse);
      expect(matchesQuery(zahid, ''), isTrue);
    });

    test('Urdu names work', () {
      expect(matchesQuery(urdu, 'زاہد'), isTrue);
      expect(matchesQuery(urdu, 'خان'), isTrue);
    });

    test('phone in any style, at least 3 digits', () {
      expect(matchesQuery(zahid, '0300'), isTrue);
      expect(matchesQuery(zahid, '0300-1234'), isTrue);
      expect(matchesQuery(zahid, '92300'), isTrue);
      expect(matchesQuery(zahid, '4567'), isTrue);
      expect(matchesQuery(zahid, '0345'), isFalse);
      // Too few digits: no phone search (too many false matches).
      expect(matchesQuery(zahid, '45'), isFalse);
      // No phone at all.
      expect(matchesQuery(urdu, '0300'), isFalse);
    });
  });

  group('filters', () {
    List<int?> filtered(CustomerFilter filter) => ids(
      directoryList(
        all,
        filter: filter,
        context: context,
        sort: DirectorySort.nameAZ,
      ),
    );

    test('all and has dues', () {
      expect(filtered(CustomerFilter.all), hasLength(4));
      expect(filtered(CustomerFilter.hasDues), [4, 2, 1]);
    });

    test('overdue: past due date + grace', () {
      expect(filtered(CustomerFilter.overdue), [4, 1]);
    });

    test('promise today and broken promise', () {
      expect(filtered(CustomerFilter.promiseToday), [1]);
      expect(filtered(CustomerFilter.brokenPromise), [2]);
    });

    test('cleared', () {
      expect(filtered(CustomerFilter.cleared), [3]);
    });

    test('high risk: broken promise, over limit, or 30+ days overdue', () {
      // Bilal broke a promise; Asif is 48 days overdue.
      expect(filtered(CustomerFilter.highRisk), [4, 2]);
      final Customer overLimit = customer(
        5,
        'Over',
        balance: 60000,
        open: [due(12, 28, 60000)],
        limit: 50000,
      );
      expect(isHighRisk(overLimit, context), isTrue);
      // Owes nothing = never high risk.
      expect(isHighRisk(urdu, context), isFalse);
    });

    test('search and filter work together', () {
      final List<Customer> result = directoryList(
        all,
        query: 'khan',
        filter: CustomerFilter.overdue,
        context: context,
      );
      expect(ids(result), [1]);
    });
  });

  group('sorting', () {
    List<int?> sorted(DirectorySort sort) =>
        ids(directoryList(all, sort: sort, context: context));

    test('highest due first', () {
      expect(sorted(DirectorySort.highestDue), [2, 1, 4, 3]);
    });

    test('oldest due first; nothing due goes last', () {
      expect(sorted(DirectorySort.oldestDue), [4, 1, 2, 3]);
    });

    test('name A to Z, capitals ignored', () {
      expect(sorted(DirectorySort.nameAZ), [4, 2, 1, 3]);
    });

    test('recent activity first; no activity goes last', () {
      expect(sorted(DirectorySort.recentActivity), [2, 4, 1, 3]);
    });

    test('ties are broken by name', () {
      final List<Customer> twins = [
        customer(8, 'Babar', balance: 100),
        customer(9, 'Ahmed', balance: 100),
      ];
      expect(ids(directoryList(twins, context: context)), [9, 8]);
    });

    test('the original list is not changed', () {
      final List<Customer> copy = List.of(all);
      directoryList(all, sort: DirectorySort.nameAZ, context: context);
      expect(all, copy);
    });
  });

  group('trust scores', () {
    final DirectoryContext withTrust = DirectoryContext(
      now: now,
      graceDays: 1,
      trust: {
        1: const TrustScore(score: 40, tier: TrustTier.d),
        2: const TrustScore(score: 85, tier: TrustTier.a),
        3: const TrustScore(score: 50),
      },
    );

    test('tier D or E counts as high risk (when they owe)', () {
      expect(isHighRisk(zahid, withTrust), isTrue);
      expect(isHighRisk(zahid, context), isFalse);
    });

    test('sort by trust, lowest first; not scored goes last', () {
      expect(
        ids(
          directoryList(
            all,
            sort: DirectorySort.trustLowFirst,
            context: withTrust,
          ),
        ),
        [1, 3, 2, 4],
      );
    });
  });
}
