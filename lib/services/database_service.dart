import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/customer.dart';
import '../models/customer_transaction.dart';

/// Saves and loads everything on the phone itself, so the app works
/// offline and nothing is lost when the app is closed.
///
/// Use it through the single shared copy: `DatabaseService.instance`.
class DatabaseService {
  // Private constructor + one static instance = only one copy of this
  // class exists in the whole app (this is called a "singleton").
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  /// File name of the database on the phone.
  static const String _fileName = 'udhaar_khata.db';

  /// Increase this number whenever the tables change, and add the
  /// change in an `onUpgrade` function, so old data is kept.
  static const int _version = 1;

  /// The open database. Null until it is opened the first time.
  Database? _database;

  /// Gives the open database, opening it the first time it is needed.
  Future<Database> get database async {
    // `??=` means: only open it if it is not open yet.
    return _database ??= await _open();
  }

  Future<Database> _open() async {
    // The folder where Android/iOS keep app databases.
    final String folder = await getDatabasesPath();
    // `join` puts folder and file name together with the right slash.
    final String filePath = join(folder, _fileName);

    return openDatabase(
      filePath,
      version: _version,
      // Runs every time the database opens. SQLite only checks the link
      // between tables (and deletes linked rows) when this is ON.
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      // Runs only once: the very first time, when the file is new.
      onCreate: _createTables,
    );
  }

  /// Creates the two tables. See the README / Milestone 2 notes.
  Future<void> _createTables(Database db, int version) async {
    // Register 1: one row per customer.
    await db.execute('''
      CREATE TABLE customers (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        name        TEXT NOT NULL,
        phone       TEXT,
        created_at  TEXT NOT NULL
      )
    ''');

    // Register 2: one row per udhaar given or payment received.
    // `customer_id` links each row to a customer. ON DELETE CASCADE means:
    // when a customer is deleted, all their transactions are deleted too.
    await db.execute('''
      CREATE TABLE transactions (
        id           INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id  INTEGER NOT NULL
                     REFERENCES customers(id) ON DELETE CASCADE,
        type         TEXT NOT NULL CHECK (type IN ('gave', 'got')),
        amount       INTEGER NOT NULL CHECK (amount > 0),
        date         TEXT NOT NULL,
        note         TEXT
      )
    ''');

    // Makes "find all transactions of one customer" fast.
    await db.execute(
      'CREATE INDEX idx_transactions_customer ON transactions(customer_id)',
    );
  }

  // ---------------- Customers ----------------

  /// Builds the SQL that reads customers with their balance calculated
  /// from their transactions (udhaar given minus payments received).
  /// `where` is optional: e.g. 'WHERE c.id = ?' to read just one.
  ///
  /// LEFT JOIN keeps customers who have no transactions yet;
  /// COALESCE turns their empty sum into 0.
  static String _customerQuery({String where = ''}) {
    return '''
      SELECT c.id, c.name, c.phone, c.created_at,
             COALESCE(SUM(CASE WHEN t.type = 'gave' THEN t.amount
                               ELSE -t.amount END), 0) AS balance
      FROM customers c
      LEFT JOIN transactions t ON t.customer_id = c.id
      $where
      GROUP BY c.id
      ORDER BY c.name COLLATE NOCASE
    ''';
  }

  /// Loads all customers, A to Z, each with their balance.
  Future<List<Customer>> getCustomers() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.rawQuery(_customerQuery());
    // Turn every database row into a Customer object.
    return rows.map(Customer.fromMap).toList();
  }

  /// Loads one customer by id, with their balance.
  /// Returns null if that customer no longer exists.
  Future<Customer?> getCustomer(int id) async {
    final Database db = await database;
    // `?` is filled with `id` by sqflite. Never paste values into SQL
    // yourself: this keeps names like O'Brien from breaking the query.
    final List<Map<String, Object?>> rows = await db.rawQuery(
      _customerQuery(where: 'WHERE c.id = ?'),
      [id],
    );
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  /// Saves a new customer and returns the id the database gave it.
  Future<int> insertCustomer(Customer customer) async {
    final Database db = await database;
    return db.insert('customers', customer.toMap());
  }

  /// Saves changes to an existing customer (name and phone).
  Future<void> updateCustomer(Customer customer) async {
    final Database db = await database;
    await db.update(
      'customers',
      customer.toMap(),
      where: 'id = ?',
      whereArgs: [customer.id],
    );
  }

  /// Deletes a customer. Their transactions are deleted automatically
  /// by the database (ON DELETE CASCADE).
  Future<void> deleteCustomer(int id) async {
    final Database db = await database;
    await db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  /// True if another customer already has this name.
  /// Capitals don't matter: "zahid khan" matches "Zahid Khan".
  /// When editing, pass `exceptId` so the customer doesn't match itself.
  Future<bool> customerNameExists(String name, {int? exceptId}) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      'SELECT COUNT(*) FROM customers '
      'WHERE name = ? COLLATE NOCASE AND id != ?',
      // -1 is never a real id, so with no exceptId nothing is skipped.
      [name, exceptId ?? -1],
    );
    return (Sqflite.firstIntValue(rows) ?? 0) > 0;
  }

  // ---------------- Transactions ----------------

  /// Loads one customer's entries, newest first.
  /// Entries on the same day are ordered by id (the one added last first).
  Future<List<CustomerTransaction>> getTransactions(int customerId) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'transactions',
      where: 'customer_id = ?',
      whereArgs: [customerId],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(CustomerTransaction.fromMap).toList();
  }

  /// Saves a new udhaar or payment and returns its new id.
  Future<int> insertTransaction(CustomerTransaction transaction) async {
    final Database db = await database;
    return db.insert('transactions', transaction.toMap());
  }

  /// Deletes one entry (e.g. one typed by mistake).
  Future<void> deleteTransaction(int id) async {
    final Database db = await database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }
}
