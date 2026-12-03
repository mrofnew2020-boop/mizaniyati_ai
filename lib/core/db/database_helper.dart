import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../constants/app_constants.dart';
import '../utils/date_helper.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();
  factory DatabaseHelper() => instance;
  DatabaseHelper._internal();

  static Database? _db;
  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final path = join(await getDatabasesPath(), 'mizaniyati_ai.db');
    return openDatabase(
      path,
      version: 7,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
    );
  }

  // ترقية قاعدة البيانات للمستخدمين الحاليين دون فقدان أي بيانات
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createInventoriesTable(db);
    }
    if (oldVersion < 3) {
      // النقدية والمحافظ: عمود جديد + جدولان، دون المساس بالبيانات الحالية
      await db.execute('ALTER TABLE expenses ADD COLUMN cash_withdrawn REAL');
      await _createWalletTables(db);
    }
    if (oldVersion < 4) {
      // أرصدة المحافظ المسجَّلة يدوياً (بدون مصروف)
      await _createWalletBalanceEntriesTable(db);
    }
    if (oldVersion < 5) {
      // نوع الاحتساب في سيناريو «حسب وتيرتك»: التصنيفات الحالية تبقى «يتكرر بوتيرة»
      await db.execute(
          "ALTER TABLE expense_categories ADD COLUMN pace_mode TEXT DEFAULT 'pace'");
    }
    if (oldVersion < 6) {
      // مصدر دفع المصروف (كاش/محفظة/بنك) + التحويلات + نقاط بداية الأرصدة.
      // المصروفات الحالية تبقى «غير محدد المصدر» ولا يُخمَّن لها مصدر.
      await db.execute('ALTER TABLE expenses ADD COLUMN pay_source TEXT');
      await db.execute('ALTER TABLE expenses ADD COLUMN pay_wallet_id INTEGER');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_expense_pay ON expenses(pay_source, date)');
      await _createCashFlowTables(db);
    }
    if (oldVersion < 7) {
      // وجهة الدخل (بنك/كاش) + تفصيل الجرد إلى ثلاثة حسابات.
      // الدخل القديم dest = NULL ويُعتبر «بنك». الجرود القديمة has_split = 0.
      await db.execute('ALTER TABLE income_entries ADD COLUMN dest TEXT');
      await _addInventorySplitColumns(db);
      if (oldVersion >= 6) {
        // من أنشأ الجدول في الإصدار 6 يحتاج العمود، ومن ينشئه الآن يجده جاهزاً
        await db.execute(
            'ALTER TABLE balance_checkpoints ADD COLUMN inventory_id INTEGER');
      }
    }
  }

  // أسماء المحافظ الأربع الافتراضية (يمكن تعديلها من شاشة «النقدية والمحافظ»)
  static const List<String> defaultWalletNames = [
    'محفظتي', 'المحفظة ٢', 'المحفظة ٣', 'المحفظة ٤',
  ];

  static Future<void> seedDefaultWallets(DatabaseExecutor db) async {
    for (int i = 0; i < defaultWalletNames.length; i++) {
      await db.insert('wallets', {
        'name': defaultWalletNames[i],
        'sort_order': i,
      });
    }
  }

  Future<void> _createWalletTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wallets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expense_wallet_balances (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        expense_id INTEGER NOT NULL,
        wallet_id INTEGER NOT NULL,
        balance REAL NOT NULL,
        UNIQUE (expense_id, wallet_id),
        FOREIGN KEY (expense_id) REFERENCES expenses(id) ON DELETE CASCADE,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ewb_expense ON expense_wallet_balances(expense_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ewb_wallet ON expense_wallet_balances(wallet_id)');
    final count = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM wallets')) ??
        0;
    if (count == 0) await seedDefaultWallets(db);
  }

  // (قديم: لم يعد يُستخدم في الشاشة الجديدة، وبياناته باقية)
  Future<void> _createWalletBalanceEntriesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wallet_balance_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        wallet_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        entry_day TEXT NOT NULL,
        is_opening INTEGER NOT NULL DEFAULT 0,
        balance REAL NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_wbe_wallet_date ON wallet_balance_entries(wallet_id, date)');
  }

  // التحويلات بين الحسابات (بنك ← كاش، كاش ← محفظة، محفظة ← كاش)
  // ونقاط بداية الأرصدة: balance = رصيد الحساب في نهاية اليوم date
  // account_kind: cash أو wallet أو bank. inventory_id: الجرد الذي أنشأها (إن وُجد)
  Future<void> _createCashFlowTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cash_transfers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        from_kind TEXT NOT NULL,
        from_wallet_id INTEGER,
        to_kind TEXT NOT NULL,
        to_wallet_id INTEGER,
        amount REAL NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (from_wallet_id) REFERENCES wallets(id) ON DELETE CASCADE,
        FOREIGN KEY (to_wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transfer_date ON cash_transfers(date)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS balance_checkpoints (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_kind TEXT NOT NULL,
        wallet_id INTEGER,
        date TEXT NOT NULL,
        balance REAL NOT NULL,
        created_at TEXT NOT NULL,
        inventory_id INTEGER,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_cp_account ON balance_checkpoints(account_kind, wallet_id, date)');
  }

  Future<void> _createInventoriesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        inventory_date TEXT NOT NULL,
        income_total REAL NOT NULL,
        expense_before REAL NOT NULL,
        expense_today REAL NOT NULL,
        prev_adjustments REAL NOT NULL DEFAULT 0,
        expected_balance REAL NOT NULL,
        cash REAL NOT NULL,
        bank REAL NOT NULL,
        actual_balance REAL NOT NULL,
        difference REAL NOT NULL,
        reason TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_inventory_date ON inventories(inventory_date)');
  }

  // أعمدة تفصيل الجرد (كاش المنزل / المحافظ / البنك)
  Future<void> _addInventorySplitColumns(Database db) async {
    await db.execute('ALTER TABLE inventories ADD COLUMN home_cash REAL');
    await db.execute('ALTER TABLE inventories ADD COLUMN wallets_total REAL');
    await db.execute('ALTER TABLE inventories ADD COLUMN home_diff REAL');
    await db.execute('ALTER TABLE inventories ADD COLUMN wallets_diff REAL');
    await db.execute('ALTER TABLE inventories ADD COLUMN bank_diff REAL');
    await db.execute(
        'ALTER TABLE inventories ADD COLUMN has_split INTEGER NOT NULL DEFAULT 0');
  }
   Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE user_profile (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        image_path TEXT,
        role TEXT NOT NULL DEFAULT 'manager'
      )
    ''');

    await db.execute('''
      CREATE TABLE income_sources (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        default_amount REAL,
        pay_day INTEGER,
        is_archived INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE income_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_id INTEGER,
        source_name_snapshot TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL,
        dest TEXT,
        FOREIGN KEY (source_id) REFERENCES income_sources(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_income_date ON income_entries(date)');

    await db.execute('''
      CREATE TABLE expense_categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        type TEXT NOT NULL,
        icon TEXT NOT NULL,
        color TEXT,
        cap REAL,
        cap_mode TEXT DEFAULT 'manual',
        pace_mode TEXT DEFAULT 'pace',
        is_archived INTEGER DEFAULT 0,
        sort_order INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id INTEGER,
        category_name_snapshot TEXT NOT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT,
        uuid TEXT NOT NULL UNIQUE,
        member_name TEXT,
        created_at TEXT NOT NULL,
        modified_at TEXT,
        cash_withdrawn REAL,
        pay_source TEXT,
        pay_wallet_id INTEGER,
        FOREIGN KEY (category_id) REFERENCES expense_categories(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_expense_date ON expenses(date)');
    await db.execute('CREATE INDEX idx_expense_category ON expenses(category_id)');
    await db.execute('CREATE INDEX idx_expense_uuid ON expenses(uuid)');
    await db.execute('CREATE INDEX idx_expense_pay ON expenses(pay_source, date)');

    await db.execute('''
      CREATE TABLE import_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_member TEXT,
        imported_count INTEGER DEFAULT 0,
        skipped_count INTEGER DEFAULT 0,
        imported_at TEXT NOT NULL
      )
    ''');

    await _createInventoriesTable(db);
    await _addInventorySplitColumns(db);
    await _createWalletTables(db);
    await _createWalletBalanceEntriesTable(db);
    await _createCashFlowTables(db);

    final now = DateTime.now().toIso8601String();
    for (int i = 0; i < AppConstants.defaultCategories.length; i++) {
      final cat = AppConstants.defaultCategories[i];
      await db.insert('expense_categories', {
        'name': cat['name'],
        'type': cat['type'],
        'icon': cat['icon'],
        'cap': null,
        'cap_mode': 'manual',
        'is_archived': 0,
        'sort_order': i,
        'created_at': now,
      });
    }
  }

  // ===== دوال إضافية للميزانية اليومية =====
  Future<DateTime?> getFirstFixedIncomeDate() async {
    final db = await database;
    final r = await db.rawQuery('''
      SELECT MIN(date) AS first_date 
      FROM income_entries 
      JOIN income_sources ON income_entries.source_id = income_sources.id 
      WHERE income_sources.type = 'ثابت'
    ''');
    if (r.isNotEmpty && r.first['first_date'] != null) {
      return DateTime.parse(r.first['first_date'] as String);
    }
    return null;
  }

  // ===== دوال الاستعلام الحسابية =====
  Future<double> getTotalIncome(DateTime start, DateTime end) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT SUM(amount) AS total FROM income_entries WHERE date >= ? AND date <= ?',
      [DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
    );
    return (r.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<double> getTotalExpense(DateTime start, DateTime end) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT SUM(amount) AS total FROM expenses WHERE date >= ? AND date <= ?',
      [DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
    );
    return (r.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<double> getCategoryTotal(
      int categoryId, DateTime start, DateTime end) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT SUM(amount) AS total FROM expenses '
      'WHERE category_id = ? AND date >= ? AND date <= ?',
      [categoryId, DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
    );
    return (r.first['total'] as num?)?.toDouble() ?? 0;
  }

  Future<Map<int, double>> getCategoryTotalsMap(
      DateTime start, DateTime end) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT category_id, SUM(amount) AS total FROM expenses '
      'WHERE date >= ? AND date <= ? AND category_id IS NOT NULL '
      'GROUP BY category_id',
      [DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
    );
    final map = <int, double>{};
    for (final row in rows) {
      final cid = row['category_id'] as int?;
      if (cid != null) {
        map[cid] = (row['total'] as num?)?.toDouble() ?? 0;
      }
    }
    return map;
  }

  Future<double?> getCategoryAverage3Months(int categoryId, int payDay) async {
    final db = await database;
    double total = 0;
    int monthsWithData = 0;

    for (int i = 1; i <= AppConstants.spikeMonthsWindow; i++) {
      final (start, end) = DateHelper.periodOffset(payDay, -i);
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS cnt, SUM(amount) AS total FROM expenses '
        'WHERE category_id = ? AND date >= ? AND date <= ?',
        [categoryId, DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
      );
      final cnt = (r.first['cnt'] as int?) ?? 0;
      if (cnt > 0) {
        total += (r.first['total'] as num?)?.toDouble() ?? 0;
        monthsWithData++;
      }
    }

    if (monthsWithData == 0) return null;
    return total / monthsWithData;
  }

  /// متوسط مصروف كل تصنيف في الفترات السابقة (حتى [periods] فترات)،
  /// ويُستخدم للتصنيفات «غير المنتظمة» في سيناريو «حسب وتيرتك».
  /// - تُحتسب الفترة فقط إن كانت تنتهي بعد أول مصروف مسجَّل، فالفترات التي
  ///   سبقت استخدام التطبيق لا تُخفّض المتوسط.
  /// - الفترة التي لا مصروف فيها لتصنيف معيّن تُحتسب صفراً له.
  /// يعيد (متوسط كل تصنيف، عدد الفترات المحتسبة). عدد 0 = لا بيانات سابقة.
  Future<(Map<int, double>, int)> getCategoryHistoryAverages(int payDay,
      {int periods = 3}) async {
    final db = await database;
    final first = await db.rawQuery('SELECT MIN(date) AS d FROM expenses');
    final firstDate = first.first['d'] as String?;
    if (firstDate == null) return (<int, double>{}, 0);

    final sums = <int, double>{};
    var used = 0;
    for (int i = 1; i <= periods; i++) {
      final (start, end) = DateHelper.periodOffset(payDay, -i);
      if (DateHelper.toDbDate(end).compareTo(firstDate) < 0) break;
      used++;
      final rows = await db.rawQuery(
        'SELECT category_id, SUM(amount) AS total FROM expenses '
        'WHERE date >= ? AND date <= ? AND category_id IS NOT NULL '
        'GROUP BY category_id',
        [DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
      );
      for (final r in rows) {
        final cid = r['category_id'] as int?;
        if (cid == null) continue;
        sums[cid] = (sums[cid] ?? 0) + ((r['total'] as num?)?.toDouble() ?? 0);
      }
    }
    if (used == 0) return (<int, double>{}, 0);
    return ({for (final e in sums.entries) e.key: e.value / used}, used);
  }

  Future<Map<int, double>> getCategoryTotalsForPeriods(
      int categoryId, int payDay, int periodsCount) async {
    final db = await database;
    final map = <int, double>{};

    for (int i = 0; i < periodsCount; i++) {
      final (start, end) = DateHelper.periodOffset(payDay, -i);
      final r = await db.rawQuery(
        'SELECT SUM(amount) AS total FROM expenses '
        'WHERE category_id = ? AND date >= ? AND date <= ?',
        [categoryId, DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
      );
      map[i] = (r.first['total'] as num?)?.toDouble() ?? 0;
    }
    return map;
  }

  Future<bool> expenseUuidExists(String uuid) async {
    final db = await database;
    final r = await db.query('expenses',
        columns: ['id'], where: 'uuid = ?', whereArgs: [uuid], limit: 1);
    return r.isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> findSuspectExpenses({
    required double amount,
    required String date,
    required String categoryName,
  }) async {
    final db = await database;
    return db.query(
      'expenses',
      columns: ['id', 'amount', 'date', 'category_name_snapshot', 'member_name'],
      where: 'amount = ? AND date = ? AND category_name_snapshot = ?',
      whereArgs: [amount, date, categoryName],
    );
  }

  Future<List<Map<String, dynamic>>> getRecentExpenses({int limit = 10}) async {
    final db = await database;
    return db.query('expenses',
        orderBy: 'date DESC, created_at DESC', limit: limit);
  }

  // الدالة الأصلية
  Future<Map<DateTime, double>> getDailyTotals(DateTime start, DateTime end, int? categoryId) async {
    final db = await database;
    String where = 'date >= ? AND date <= ?';
    List<dynamic> args = [DateHelper.toDbDate(start), DateHelper.toDbDate(end)];
    if (categoryId != null) {
      where += ' AND category_id = ?';
      args.add(categoryId);
    }
    final rows = await db.rawQuery(
      'SELECT date, SUM(amount) AS total FROM expenses WHERE $where GROUP BY date ORDER BY date ASC',
      args,
    );
    final map = <DateTime, double>{};
    for (final row in rows) {
      final date = DateTime.parse(row['date'] as String);
      map[date] = (row['total'] as num).toDouble();
    }
    return map;
  }

  // الدالة التي يطلبها ملف التحليل (لإصلاح الخطأ)
  Future<Map<DateTime, double>> getDailyExpenses(DateTime start, DateTime end, int? categoryId) async {
    return await getDailyTotals(start, end, categoryId);
  }

  Future<Map<String, dynamic>?> getProfile() async {
    final db = await database;
    final r = await db.query('user_profile', where: 'id = 1', limit: 1);
    return r.isEmpty ? null : r.first;
  }

  Future<void> upsertProfile(Map<String, dynamic> data) async {
    final db = await database;
    await db.insert('user_profile', data,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // النسخ الاحتياطي الشامل
  Future<Map<String, dynamic>> getFullBackupData() async {
    final db = await database;
    return {
      'user_profile': await db.query('user_profile'),
      'income_sources': await db.query('income_sources'),
      'income_entries': await db.query('income_entries'),
      'expense_categories': await db.query('expense_categories'),
      'expenses': await db.query('expenses'),
      'inventories': await db.query('inventories'),
      'wallets': await db.query('wallets'),
      'expense_wallet_balances': await db.query('expense_wallet_balances'),
      'wallet_balance_entries': await db.query('wallet_balance_entries'),
      'cash_transfers': await db.query('cash_transfers'),
      'balance_checkpoints': await db.query('balance_checkpoints'),
      'backup_date': DateTime.now().toIso8601String(),
    };
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
} 
