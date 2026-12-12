import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../core/db/database_helper.dart';
import '../core/utils/date_helper.dart';
import '../models/expense.dart';
import 'basket_service.dart';
import 'item_service.dart';
import 'offer_service.dart';

enum ImportStatus { fresh, duplicate, suspect }

class ImportCandidate {
  final Map<String, dynamic> json;
  final ImportStatus status;
  final String? matchedNote;
  ImportCandidate({required this.json, required this.status, this.matchedNote});
  String get uuid => json['uuid'] as String;
  double get amount => (json['amount'] as num).toDouble();
  String get category => json['category'] as String? ?? 'أخرى';
  String get date => json['date'] as String;
  String? get note => json['note'] as String?;
}

class ImportPreview {
  final String memberName;
  final List<ImportCandidate> candidates;
  final DateTime exportedAt;
  ImportPreview({required this.memberName, required this.candidates, required this.exportedAt});
  int get freshCount => candidates.where((c) => c.status == ImportStatus.fresh).length;
  int get duplicateCount => candidates.where((c) => c.status == ImportStatus.duplicate).length;
  int get suspectCount => candidates.where((c) => c.status == ImportStatus.suspect).length;
}

/// ملخص نسخة احتياطية شاملة قبل استعادتها.
class FullBackupInfo {
  final int expenses;
  final int incomeEntries;
  final int incomeSources;
  final int categories;
  final DateTime? backupDate;
  const FullBackupInfo({
    required this.expenses,
    required this.incomeEntries,
    required this.incomeSources,
    required this.categories,
    required this.backupDate,
  });
}

class ExportImportService {
  final _db = DatabaseHelper.instance;

  /// بيانات النسخة الكاملة مضافاً إليها أصناف المصروفات.
  Future<Map<String, dynamic>> _fullBackupData() async {
    final data = await _db.getFullBackupData();
    try {
      data['expense_items'] = await ItemService().allRows();
    } catch (_) {
      // فشل قراءة الأصناف لا يمنع بقية النسخة
    }
    try {
      data['basket_items'] = await BasketService().allRows();
    } catch (_) {
      // فشل قراءة السلة لا يمنع بقية النسخة
    }
    try {
      data['offers'] = await OfferService().allRows();
    } catch (_) {
      // فشل قراءة العروض لا يمنع بقية النسخة
    }
    return data;
  }

  Future<File> exportPeriod({
    required String memberName,
    required DateTime start,
    required DateTime end,
    required String? roleHint,
  }) async {
    final db = await _db.database;
    final rows = await db.query('expenses',
      where: 'date >= ? AND date <= ?',
      whereArgs: [DateHelper.toDbDate(start), DateHelper.toDbDate(end)],
      orderBy: 'date ASC');
    final expenses = rows.map(Expense.fromMap).toList();
    final payload = {
      'app': 'MizaniyatiAI', 'version': 1,
      'memberName': memberName, 'role': roleHint,
      'exportedAt': DateTime.now().toIso8601String(),
      'periodStart': DateHelper.toDbDate(start),
      'periodEnd': DateHelper.toDbDate(end),
      'expenses': expenses.map((e) => e.toExportJson()).toList(),
    };
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final file = File('${dir.path}/mizaniyati_$stamp.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return file;
  }

  Future<String?> backupFullDatabase(String defaultFileName) async {
    final data = await _fullBackupData();
    final jsonString = const JsonEncoder.withIndent('  ').convert(data);
    String? outputFile = await FilePicker.platform.saveFile(
      dialogTitle: 'اختر مكان حفظ النسخة الاحتياطية',
      fileName: defaultFileName,
      bytes: utf8.encode(jsonString),
    );
    return outputFile;
  }

  /// يفحص الملف دون تعديل أي بيانات. يرجع null إذا لم يكن نسخة احتياطية شاملة.
  Future<FullBackupInfo?> inspectFullBackup(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      if (!decoded.containsKey('income_sources') ||
          !decoded.containsKey('expense_categories')) {
        return null;
      }
      int count(String key) => (decoded[key] as List?)?.length ?? 0;
      return FullBackupInfo(
        expenses: count('expenses'),
        incomeEntries: count('income_entries'),
        incomeSources: count('income_sources'),
        categories: count('expense_categories'),
        backupDate: DateTime.tryParse(decoded['backup_date'] as String? ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  /// نسخة أمان تلقائية داخل التطبيق قبل أي استعادة (نحتفظ بآخر 3 فقط).
  Future<String?> createSafetyBackup() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/safety_backups');
      if (!await folder.exists()) await folder.create(recursive: true);
      final stamp =
          DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      final file = File('${folder.path}/before_restore_$stamp.json');
      final data = await _fullBackupData();
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));

      final files = folder.listSync().whereType<File>().toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final old in files.skip(3)) {
        await old.delete();
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// مسار أحدث نسخة أمان، أو null إذا لم توجد.
  Future<String?> latestSafetyBackup() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/safety_backups');
      if (!await folder.exists()) return null;
      final files = folder.listSync().whereType<File>().toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      return files.isEmpty ? null : files.first.path;
    } catch (_) {
      return null;
    }
  }

  // دالة استعادة النسخة الاحتياطية الشاملة
  Future<bool> restoreFullBackup(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;
      final raw = await file.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;

      // التحقق مما إذا كان ملفاً شاملاً
      if (map.containsKey('income_sources') && map.containsKey('expense_categories')) {
        final db = await _db.database;
        await db.transaction((txn) async {
          // مسح البيانات القديمة (لتفادي التعارض)
          await ItemService.ensureTable(txn);
          await BasketService.ensureTable(txn);
          await OfferService.ensureTable(txn);
          await txn.delete('expense_items');
          await txn.delete('basket_items');
          await txn.delete('offers');
          await txn.delete('cash_transfers');
          await txn.delete('balance_checkpoints');
          await txn.delete('expense_wallet_balances');
          await txn.delete('wallet_balance_entries');
          await txn.delete('expenses');
          await txn.delete('wallets');
          await txn.delete('inventories');
          await txn.delete('income_entries');
          await txn.delete('income_sources');
          await txn.delete('expense_categories');
          await txn.delete('user_profile');

          // إعادة إدخال البيانات
          for (final row in (map['user_profile'] as List)) {
            await txn.insert('user_profile', Map<String, dynamic>.from(row));
          }
          for (final row in (map['income_sources'] as List)) {
            await txn.insert('income_sources', Map<String, dynamic>.from(row));
          }
          for (final row in (map['income_entries'] as List)) {
            await txn.insert('income_entries', Map<String, dynamic>.from(row));
          }
          for (final row in (map['expense_categories'] as List)) {
            await txn.insert('expense_categories', Map<String, dynamic>.from(row));
          }
          for (final row in (map['expenses'] as List)) {
            await txn.insert('expenses', Map<String, dynamic>.from(row));
          }
          // أصناف المصروفات وسلة التسوق والعروض: النسخ القديمة لا تحتويها
          for (final row in ((map['expense_items'] as List?) ?? const [])) {
            await txn.insert('expense_items', Map<String, dynamic>.from(row));
          }
          for (final row in ((map['basket_items'] as List?) ?? const [])) {
            await txn.insert('basket_items', Map<String, dynamic>.from(row));
          }
          for (final row in ((map['offers'] as List?) ?? const [])) {
            await txn.insert('offers', Map<String, dynamic>.from(row));
          }
          // المحافظ وأرصدتها: النسخ القديمة لا تحتويها، فنعيد المحافظ الأربع الافتراضية
          final walletRows = (map['wallets'] as List?) ?? const [];
          if (walletRows.isEmpty) {
            await DatabaseHelper.seedDefaultWallets(txn);
          } else {
            for (final row in walletRows) {
              await txn.insert('wallets', Map<String, dynamic>.from(row));
            }
          }
          for (final row in ((map['expense_wallet_balances'] as List?) ?? const [])) {
            await txn.insert(
                'expense_wallet_balances', Map<String, dynamic>.from(row));
          }
          for (final row in ((map['wallet_balance_entries'] as List?) ?? const [])) {
            await txn.insert(
                'wallet_balance_entries', Map<String, dynamic>.from(row));
          }
          // التحويلات ونقاط بداية الأرصدة: النسخ القديمة لا تحتويها
          for (final row in ((map['cash_transfers'] as List?) ?? const [])) {
            await txn.insert('cash_transfers', Map<String, dynamic>.from(row));
          }
          for (final row in ((map['balance_checkpoints'] as List?) ?? const [])) {
            await txn.insert(
                'balance_checkpoints', Map<String, dynamic>.from(row));
          }
          // الجرد: النسخ القديمة لا تحتوي هذا المفتاح، فنتعامل معه كقائمة فارغة
          for (final row in ((map['inventories'] as List?) ?? const [])) {
            await txn.insert('inventories', Map<String, dynamic>.from(row));
          }
        });
        return true;
      }
      return false; // ليس ملفاً شاملاً
    } catch (e) {
      return false;
    }
  }

  Future<ImportPreview?> previewImport(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['app'] != 'MizaniyatiAI') return null;
      final memberName = (map['memberName'] as String?) ?? 'عضو';
      final exportedAt = DateTime.tryParse(map['exportedAt'] as String? ?? '') ?? DateTime.now();
      final list = (map['expenses'] as List<dynamic>? ?? []);
      final candidates = <ImportCandidate>[];
      for (final item in list) {
        final j = item as Map<String, dynamic>;
        final uuid = j['uuid'] as String?;
        if (uuid == null || uuid.isEmpty) continue;
        final exists = await _db.expenseUuidExists(uuid);
        if (exists) {
          candidates.add(ImportCandidate(json: j, status: ImportStatus.duplicate));
          continue;
        }
        final suspects = await _db.findSuspectExpenses(
          amount: (j['amount'] as num).toDouble(),
          date: j['date'] as String,
          categoryName: (j['category'] as String?) ?? 'أخرى');
        if (suspects.isNotEmpty) {
          candidates.add(ImportCandidate(json: j, status: ImportStatus.suspect,
            matchedNote: 'مطابق لمصروف من (${suspects.first['member_name'] ?? 'غير معروف'})'));
        } else {
          candidates.add(ImportCandidate(json: j, status: ImportStatus.fresh));
        }
      }
      return ImportPreview(memberName: memberName, candidates: candidates, exportedAt: exportedAt);
    } catch (_) {
      return null;
    }
  }

  Future<ImportResult> commitImport({
    required ImportPreview preview,
    required Set<String> selectedUuids,
    required Future<int?> Function(String) resolveCategoryId,
  }) async {
    final db = await _db.database;
    int imported = 0;
    int skipped = 0;
    for (final c in preview.candidates) {
      if (c.status == ImportStatus.duplicate || !selectedUuids.contains(c.uuid)) {
        skipped++;
        continue;
      }
      final catId = await resolveCategoryId(c.category);
      if (catId == null) {
        skipped++;
        continue;
      }
      final catRows = await db.query('expense_categories',
        columns: ['name'], where: 'id = ?', whereArgs: [catId], limit: 1);
      final resolvedName = catRows.isEmpty ? c.category : catRows.first['name'] as String;
      await db.insert('expenses', {
        'category_id': catId,
        'category_name_snapshot': resolvedName,
        'amount': c.amount, 'date': c.date, 'note': c.note,
        'uuid': c.uuid, 'member_name': preview.memberName,
        'created_at': c.json['createdAt'] as String? ?? DateTime.now().toIso8601String(),
        'modified_at': c.json['modifiedAt'],
      });
      imported++;
    }
    await db.insert('import_log', {
      'source_member': preview.memberName,
      'imported_count': imported, 'skipped_count': skipped,
      'imported_at': DateTime.now().toIso8601String(),
    });
    return ImportResult(imported: imported, skipped: skipped);
  }
}

class ImportResult {
  final int imported;
  final int skipped;
  const ImportResult({required this.imported, required this.skipped});
}
