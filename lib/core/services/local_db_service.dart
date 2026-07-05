import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
// import 'package:csv/csv.dart'; // Removing to avoid compile errors with v8.0.0
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart' show rootBundle;
import 'dart:developer';

class LocalDbService {
  static Database? _db;
  static final LocalDbService instance = LocalDbService._();

  LocalDbService._();

  Future<Database> get database async {
    _db ??= await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'vpnlbc_attendance.db');
    return openDatabase(path, version: 4, onCreate: _onCreate, onUpgrade: _onUpgrade);
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE sessions(
        id TEXT PRIMARY KEY,
        sessionName TEXT,
        startTime TEXT,
        endTime TEXT,
        synced INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE attendance(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sessionId TEXT,
        memberName TEXT,
        department TEXT,
        isFirstVisit INTEGER,
        timestamp TEXT,
        synced INTEGER DEFAULT 0,
        FOREIGN KEY (sessionId) REFERENCES sessions (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE members(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT UNIQUE,
        department TEXT,
        synced INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE visitors(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT,
        phone TEXT,
        email TEXT,
        timestamp TEXT,
        synced INTEGER DEFAULT 0
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE sessions ADD COLUMN sessionName TEXT');
      await db.execute('ALTER TABLE attendance ADD COLUMN department TEXT');
    }
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS members(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT UNIQUE,
          department TEXT
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS visitors(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT,
          phone TEXT,
          email TEXT,
          timestamp TEXT
        )
      ''');
    }
    if (oldVersion < 4) {
      // Add synced column to existing tables for version 4 upgrade
      try {
        await db.execute('ALTER TABLE sessions ADD COLUMN synced INTEGER DEFAULT 0');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE attendance ADD COLUMN synced INTEGER DEFAULT 0');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE members ADD COLUMN synced INTEGER DEFAULT 0');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE visitors ADD COLUMN synced INTEGER DEFAULT 0');
      } catch (_) {}
    }
  }

  Future<String> createSession(String sessionName) async {
    final db = await database;
    final sessionId = const Uuid().v4();
    await db.insert('sessions', {
      'id': sessionId,
      'sessionName': sessionName,
      'startTime': DateTime.now().toIso8601String(),
    });
    return sessionId;
  }

  Future<void> endSession(String sessionId) async {
    final db = await database;
    await db.update(
      'sessions',
      {'endTime': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> deleteSession(String sessionId) async {
    final db = await database;
    // Explicitly delete attendance to be safe if PRAGMA foreign_keys is not enabled
    await db.delete('attendance', where: 'sessionId = ?', whereArgs: [sessionId]);
    await db.delete('sessions', where: 'id = ?', whereArgs: [sessionId]);
  }

  Future<bool> hasUserCheckedIn(String sessionId, String memberName) async {
    final db = await database;
    final result = await db.query(
      'attendance',
      where: 'sessionId = ? AND LOWER(TRIM(memberName)) = ?',
      whereArgs: [sessionId, memberName.trim().toLowerCase()],
      limit: 1,
    );
    return result.isNotEmpty;
  }

  Future<void> addAttendance(
    String sessionId,
    String memberName,
    String department,
    bool isFirstVisit,
    String timestamp, {
    String? phone,
    String? address,
    String? email,
  }) async {
    final db = await database;
    await db.insert('attendance', {
      'sessionId': sessionId,
      'memberName': memberName,
      'department': department,
      'isFirstVisit': isFirstVisit ? 1 : 0,
      'timestamp': timestamp,
    });

    if (isFirstVisit) {
      await db.insert('visitors', {
        'name': memberName,
        'phone': phone ?? '',
        'email': (address ?? email) ?? '',
        'timestamp': timestamp,
      });
    } else {
      // Auto-insert regular members into the members table
      await db.insert(
        'members',
        {
          'name': memberName,
          'department': department,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  Future<List<Map<String, dynamic>>> getMembers() async {
    final db = await database;
    return await db.query('members', orderBy: 'name ASC');
  }

  Future<void> addMember(String name, String department) async {
    final db = await database;
    await db.insert(
      'members',
      {
        'name': name,
        'department': department,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> updateMember(int id, String name, String department) async {
    final db = await database;
    await db.update(
      'members',
      {
        'name': name,
        'department': department,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteMember(int id) async {
    final db = await database;
    await db.delete('members', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getVisitors() async {
    final db = await database;
    return await db.query('visitors', orderBy: 'timestamp DESC');
  }

  Future<void> deleteVisitor(int id) async {
    final db = await database;
    await db.delete('visitors', where: 'id = ?', whereArgs: [id]);
  }

  Future<String?> getActiveSessionId() async {
    final db = await database;
    final result = await db.query('sessions', where: 'endTime IS NULL', limit: 1);
    return result.isNotEmpty ? result.first['id'] as String : null;
  }

  Future<List<Map<String, dynamic>>> getSessionHistory() async {
    final db = await database;
    final sessions = await db.query('sessions', orderBy: 'startTime DESC');
    
    List<Map<String, dynamic>> enrichedSessions = [];
    for (var session in sessions) {
      final String sessionId = session['id'] as String;
      final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM attendance WHERE sessionId = ?', [sessionId])) ?? 0;
      final membersCount = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM attendance WHERE sessionId = ? AND isFirstVisit = 0', [sessionId])) ?? 0;
      final visitorsCount = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM attendance WHERE sessionId = ? AND isFirstVisit = 1', [sessionId])) ?? 0;
      
      enrichedSessions.add({
        ...session,
        'totalHeadcount': count,
        'membersCount': membersCount,
        'visitorsCount': visitorsCount,
      });
    }
    return enrichedSessions;
  }

  Future<List<Map<String, dynamic>>> getAttendanceForSession(String sessionId) async {
    final db = await database;
    return await db.query('attendance', where: 'sessionId = ?', whereArgs: [sessionId], orderBy: 'timestamp DESC');
  }

  /// Returns every session a [memberName] attended in a given [year] and [month].
  /// Each row includes session info merged with the attendance timestamp.
  Future<List<Map<String, dynamic>>> getMemberMonthlyAttendance(
    String memberName,
    int year,
    int month,
  ) async {
    final db = await database;
    // Build YYYY-MM prefix for SQLite strftime comparison
    final monthStr = month.toString().padLeft(2, '0');
    final rows = await db.rawQuery('''
      SELECT
        a.id          AS attendanceId,
        a.timestamp   AS timestamp,
        a.department  AS department,
        a.isFirstVisit AS isFirstVisit,
        s.id          AS sessionId,
        s.sessionName AS sessionName,
        s.startTime   AS startTime
      FROM attendance a
      INNER JOIN sessions s ON s.id = a.sessionId
      WHERE LOWER(TRIM(a.memberName)) = LOWER(TRIM(?))
        AND strftime('%Y', a.timestamp) = ?
        AND strftime('%m', a.timestamp) = ?
      ORDER BY a.timestamp DESC
    ''', [memberName.trim(), year.toString(), monthStr]);
    return rows;
  }

  /// Returns all unique member names that appear in the attendance table.
  Future<List<String>> getAllAttendedMemberNames() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT memberName FROM attendance WHERE isFirstVisit = 0 ORDER BY memberName ASC',
    );
    return rows.map((r) => r['memberName'] as String).toList();
  }


  Future<String?> exportSessionToCsv(String sessionId) async {
    try {
      final db = await database;
      final attendance = await getAttendanceForSession(sessionId);
      final sessionData = await db.query('sessions', where: 'id = ?', whereArgs: [sessionId]);
      
      if (sessionData.isEmpty) return null;
      
      final dt = DateTime.parse(sessionData.first['startTime'] as String).toLocal();
      final sessionName = sessionData.first['sessionName'] as String? ?? 'Service';
      // Strip invalid characters from filename
      final safeSessionName = sessionName.replaceAll(RegExp(r'[^\w\s\-]'), '').replaceAll(' ', '_');
      final dateString = "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
      
      final visitorMap = <String, Map<String, dynamic>>{};
      final visitors = await getVisitors();
      for (var v in visitors) {
        final vName = (v['name'] as String? ?? '').trim().toLowerCase();
        if (vName.isNotEmpty) {
          visitorMap[vName] = v;
        }
      }

      List<List<dynamic>> rows = [];
      rows.add(["Member Name", "Department / Ministry", "Attendee Type", "Check-in Time", "Service Date", "Phone Number", "Address"]);
      
      for (var record in attendance) {
        final checkInDt = DateTime.parse(record['timestamp'] as String).toLocal();
        final timeStr = "${checkInDt.hour}:${checkInDt.minute.toString().padLeft(2, '0')}";
        final dateStr = "${checkInDt.year}-${checkInDt.month.toString().padLeft(2, '0')}-${checkInDt.day.toString().padLeft(2, '0')}";
        
        final memberName = (record['memberName'] as String? ?? '');
        final isFirstVisit = record['isFirstVisit'] == 1;
        
        String phone = "";
        String address = "";
        final vData = visitorMap[memberName.trim().toLowerCase()];
        if (vData != null) {
          phone = vData['phone'] as String? ?? '';
          address = (vData['address'] ?? vData['email']) as String? ?? '';
        }

        rows.add([
          memberName,
          record['department'] ?? 'Congregation',
          isFirstVisit ? "First Visit" : "Church Member",
          timeStr,
          dateStr,
          phone,
          address
        ]);
      }
      
      String escapeStr(String item) {
        if (item.contains(',') || item.contains('"') || item.contains('\n')) {
          return '"${item.replaceAll('"', '""')}"';
        }
        return item;
      }
      
      String csv = '\uFEFF${rows.map((row) => row.map((e) => escapeStr(e.toString())).join(',')).join('\n')}';
      
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/VPNLBC_Attendance_${safeSessionName}_$dateString.csv');
      await file.writeAsString(csv);
      
      return file.path;
    } catch (e) {
      log("Error exporting CSV: $e");
      return null;
    }
  }

  Future<String?> exportMembersDirectoryToCsv() async {
    try {
      final members = await getMembers();
      final visitors = await getVisitors();
      
      List<List<dynamic>> rows = [];
      rows.add(["Member Name", "Department / Category", "Attendee Type", "Phone Number", "Address", "Registration Date"]);
      
      for (var member in members) {
        rows.add([
          member['name'] ?? '',
          member['department'] ?? 'Congregation',
          "Church Member",
          "",
          "",
          ""
        ]);
      }

      for (var visitor in visitors) {
        String dateStr = "";
        if (visitor['timestamp'] != null && (visitor['timestamp'] as String).isNotEmpty) {
          final dt = DateTime.parse(visitor['timestamp'] as String).toLocal();
          dateStr = "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
        }
        rows.add([
          visitor['name'] ?? '',
          "General Congregation",
          "First-Time Visitor",
          visitor['phone'] ?? '',
          (visitor['address'] ?? visitor['email']) ?? '',
          dateStr
        ]);
      }
      
      String escapeStr(String item) {
        if (item.contains(',') || item.contains('"') || item.contains('\n')) {
          return '"${item.replaceAll('"', '""')}"';
        }
        return item;
      }
      
      String csv = '\uFEFF${rows.map((row) => row.map((e) => escapeStr(e.toString())).join(',')).join('\n')}';
      
      final directory = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      final dateString = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
      final file = File('${directory.path}/VPNLBC_Member_Directory_$dateString.csv');
      await file.writeAsString(csv);
      
      return file.path;
    } catch (e) {
      log("Error exporting member directory: $e");
      return null;
    }
  }


  Future<String?> exportSessionToPdf(String sessionId) async {
    try {
      final db = await database;
      final attendance = await getAttendanceForSession(sessionId);
      final sessionData = await db.query('sessions', where: 'id = ?', whereArgs: [sessionId]);
      
      if (sessionData.isEmpty) return null;
      
      final dt = DateTime.parse(sessionData.first['startTime'] as String).toLocal();
      final sessionName = sessionData.first['sessionName'] as String? ?? 'Service';
      final safeSessionName = sessionName.replaceAll(RegExp(r'[^\w\s\-]'), '').replaceAll(' ', '_');
      final dateString = "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
      final timeString = "${dt.hour}:${dt.minute.toString().padLeft(2, '0')}";

      // Load church logo
      pw.MemoryImage? logoImage;
      try {
        final byteData = await rootBundle.load('assets/images/church_logo.png');
        logoImage = pw.MemoryImage(byteData.buffer.asUint8List());
      } catch (e) {
        log("Failed to load logo asset for PDF: $e");
      }

      // Count members vs visitors
      final totalCount = attendance.length;
      final membersCount = attendance.where((a) => a['isFirstVisit'] == 0).length;
      final visitorsCount = attendance.where((a) => a['isFirstVisit'] == 1).length;

      final pdf = pw.Document();

      final brandGreen = PdfColor.fromHex('#0E6334');
      final brandGold = PdfColor.fromHex('#D4AF37');
      final zebraLight = PdfColor.fromHex('#F5F9F6');

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          header: (pw.Context context) {
            return pw.Column(
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    if (logoImage != null)
                      pw.Container(
                        width: 65,
                        height: 65,
                        child: pw.Image(logoImage),
                      ),
                    pw.SizedBox(width: 14),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            "VICTORY PRAISE NEW LIFE BIBLE CHURCH",
                            style: pw.TextStyle(
                              fontSize: 16,
                              fontWeight: pw.FontWeight.bold,
                              color: brandGreen,
                            ),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            "Agency for Holistic Evangelism and Development",
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: PdfColors.grey,
                            ),
                          ),
                          pw.SizedBox(height: 4),
                          pw.Text(
                            "OFFICIAL ATTENDANCE REPORT",
                            style: pw.TextStyle(
                              fontSize: 12,
                              fontWeight: pw.FontWeight.bold,
                              color: brandGold,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Divider(color: brandGold, thickness: 1.5),
                pw.SizedBox(height: 10),
              ],
            );
          },
          footer: (pw.Context context) {
            return pw.Column(
              children: [
                pw.Divider(color: PdfColors.grey200, thickness: 0.8),
                pw.SizedBox(height: 12),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      "Victory Praise New Life Bible Church © ${DateTime.now().year}",
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500),
                    ),
                    pw.Text(
                      "Page ${context.pageNumber} of ${context.pagesCount}",
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500),
                    ),
                  ],
                ),
              ],
            );
          },
          build: (pw.Context context) {
            return [
              // Summary box
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: zebraLight,
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                  border: pw.Border.all(color: brandGreen, width: 1),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text("SERVICE SESSION", style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                        pw.SizedBox(height: 2),
                        pw.Text(sessionName, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: brandGreen)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text("DATE & TIME", style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                        pw.SizedBox(height: 2),
                        pw.Text("$dateString @ $timeString", style: const pw.TextStyle(fontSize: 10, color: PdfColors.black)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text("HEADCOUNT SUMMARY", style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          "Total: $totalCount (Members: $membersCount | Visitors: $visitorsCount)",
                          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: brandGreen),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 20),

              // Attendance Table
              pw.TableHelper.fromTextArray(
                context: context,
                border: pw.TableBorder.symmetric(inside: pw.BorderSide(color: PdfColors.grey200, width: 0.5)),
                headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10),
                cellStyle: const pw.TextStyle(fontSize: 9, color: PdfColors.black),
                cellAlignment: pw.Alignment.centerLeft,
                cellDecoration: (int colIndex, dynamic data, int rowIndex) {
                  if (rowIndex == 0) {
                    return pw.BoxDecoration(color: brandGreen);
                  }
                  return pw.BoxDecoration(
                    color: rowIndex % 2 == 0 ? PdfColors.white : zebraLight,
                  );
                },
                columnWidths: {
                  0: const pw.FlexColumnWidth(3), // Name
                  1: const pw.FlexColumnWidth(2), // Department
                  2: const pw.FlexColumnWidth(1.5), // Type
                  3: const pw.FlexColumnWidth(1.2), // Check-in Time
                },
                data: <List<String>>[
                  <String>['Name', 'Department', 'Type', 'Check-in Time'],
                  ...attendance.map((record) {
                    final checkInDt = DateTime.parse(record['timestamp'] as String).toLocal();
                    final timeStr = "${checkInDt.hour}:${checkInDt.minute.toString().padLeft(2, '0')}";
                    return [
                      record['memberName'].toString(),
                      (record['department'] ?? 'Congregation').toString(),
                      record['isFirstVisit'] == 1 ? "First Visit" : "Church Member",
                      timeStr
                    ];
                  })
                ],
              ),
              pw.SizedBox(height: 40),

              // Sign-off / Signature lines
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.SizedBox(height: 30),
                      pw.Container(width: 180, height: 1, color: PdfColors.grey600),
                      pw.SizedBox(height: 4),
                      pw.Text("Prepared By (Secretary / Admin)", style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.SizedBox(height: 30),
                        pw.Container(width: 180, height: 1, color: PdfColors.grey600),
                        pw.SizedBox(height: 4),
                        pw.Text("Approved By (Pastor / Elder)", style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                      ],
                    ),
                  ],
                ),
              ];
          },
        ),
      );

      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/VPNLBC_Attendance_${safeSessionName}_$dateString.pdf');
      await file.writeAsBytes(await pdf.save());
      
      return file.path;
    } catch (e) {
      log("Error exporting PDF: $e");
      return null;
    }
  }

  Future<String?> backupDatabase() async {
    try {
      final dbPath = await getDatabasesPath();
      final path = join(dbPath, 'vpnlbc_attendance.db');
      final originalFile = File(path);
      
      if (!await originalFile.exists()) return null;
      
      final directory = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      final dateString = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}_${now.hour}${now.minute.toString().padLeft(2, '0')}";
      
      final backupPath = '${directory.path}/VPNLBC_Database_Backup_$dateString.db';
      await originalFile.copy(backupPath);
      
      final db = await database;
      final allAttendance = await db.rawQuery('''
        SELECT a.memberName, a.department, a.isFirstVisit, a.timestamp, s.sessionName, s.startTime
        FROM attendance a
        LEFT JOIN sessions s ON a.sessionId = s.id
        ORDER BY a.timestamp DESC
      ''');
      
      List<List<dynamic>> rows = [];
      rows.add(["Session Name", "Service Date", "Member Name", "Department", "Type", "Check-in Time"]);
      
      for (var record in allAttendance) {
        String dateStr = "";
        String timeStr = "";
        if (record['timestamp'] != null) {
          final checkInDt = DateTime.parse(record['timestamp'] as String).toLocal();
          timeStr = "${checkInDt.hour}:${checkInDt.minute.toString().padLeft(2, '0')}";
          dateStr = "${checkInDt.year}-${checkInDt.month.toString().padLeft(2, '0')}-${checkInDt.day.toString().padLeft(2, '0')}";
        }
        
        rows.add([
          record['sessionName'] ?? 'Service',
          dateStr,
          record['memberName'] ?? '',
          record['department'] ?? 'Congregation',
          record['isFirstVisit'] == 1 ? "First Visit" : "Church Member",
          timeStr
        ]);
      }
      
      String escapeStr(String item) {
        if (item.contains(',') || item.contains('"') || item.contains('\n')) {
          return '"${item.replaceAll('"', '""')}"';
        }
        return item;
      }
      
      String csv = rows.map((row) => row.map((e) => escapeStr(e.toString())).join(',')).join('\n');
      final csvPath = '${directory.path}/VPNLBC_All_History_Backup_$dateString.csv';
      await File(csvPath).writeAsString(csv);

      return backupPath;
    } catch (e) {
      log("Error backing up DB: $e");
      return null;
    }
  }

  Future<bool> restoreDatabase(String sourcePath) async {
    try {
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) return false;

      if (_db != null && _db!.isOpen) {
        await _db!.close();
        _db = null;
      }

      final dbPath = await getDatabasesPath();
      final targetPath = join(dbPath, 'vpnlbc_attendance.db');

      await sourceFile.copy(targetPath);

      _db = await _initDatabase();
      return true;
    } catch (e) {
      log("Error restoring DB: $e");
      return false;
    }
  }

  // --- Sync Related Methods ---

  Future<List<Map<String, dynamic>>> getUnsyncedSessions() async {
    final db = await database;
    return await db.query('sessions', where: 'synced = 0');
  }

  Future<List<Map<String, dynamic>>> getUnsyncedAttendance() async {
    final db = await database;
    return await db.query('attendance', where: 'synced = 0');
  }

  Future<List<Map<String, dynamic>>> getUnsyncedMembers() async {
    final db = await database;
    return await db.query('members', where: 'synced = 0');
  }

  Future<List<Map<String, dynamic>>> getUnsyncedVisitors() async {
    final db = await database;
    return await db.query('visitors', where: 'synced = 0');
  }

  Future<void> markSessionsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.update(
      'sessions',
      {'synced': 1},
      where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids,
    );
  }

  Future<void> markAttendanceSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.update(
      'attendance',
      {'synced': 1},
      where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids,
    );
  }

  Future<void> markMembersSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.update(
      'members',
      {'synced': 1},
      where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids,
    );
  }

  Future<void> markVisitorsSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.update(
      'visitors',
      {'synced': 1},
      where: 'id IN (${List.filled(ids.length, '?').join(', ')})',
      whereArgs: ids,
    );
  }

  Future<void> upsertSyncedMembers(List<Map<String, dynamic>> membersList) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var member in membersList) {
        await txn.insert(
          'members',
          {
            'name': member['name'],
            'department': member['department'] ?? 'Congregation',
            'synced': 1,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<List<Map<String, dynamic>>> getDepartmentEngagement() async {
    final db = await database;
    return await db.rawQuery('SELECT department, COUNT(*) as count FROM attendance GROUP BY department ORDER BY count DESC');
  }

  /// Clears all local records and inserts downloaded restore records from central API
  Future<bool> clearAndRestoreDatabase(
    List<Map<String, dynamic>> sessions,
    List<Map<String, dynamic>> attendance,
    List<Map<String, dynamic>> members,
    List<Map<String, dynamic>> visitors,
  ) async {
    try {
      final db = await database;
      await db.transaction((txn) async {
        // Clear all tables
        await txn.delete('attendance');
        await txn.delete('sessions');
        await txn.delete('members');
        await txn.delete('visitors');

        // Insert sessions
        for (var session in sessions) {
          await txn.insert('sessions', {
            'id': session['id'],
            'sessionName': session['sessionName'],
            'startTime': session['startTime'],
            'endTime': session['endTime'],
            'synced': 1,
          });
        }

        // Insert members
        for (var member in members) {
          await txn.insert('members', {
            'name': member['name'],
            'department': member['department'] ?? 'Congregation',
            'synced': 1,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }

        // Insert visitors
        for (var visitor in visitors) {
          await txn.insert('visitors', {
            'name': visitor['name'],
            'phone': visitor['phone'] ?? '',
            'email': (visitor['address'] ?? visitor['email']) ?? '',
            'timestamp': visitor['timestamp'],
            'synced': 1,
          });
        }

        // Insert attendance
        for (var att in attendance) {
          await txn.insert('attendance', {
            'sessionId': att['sessionId'],
            'memberName': att['memberName'],
            'department': att['department'] ?? 'Congregation',
            'isFirstVisit': att['isFirstVisit'] == 1 || att['isFirstVisit'] == true ? 1 : 0,
            'timestamp': att['timestamp'],
            'synced': 1,
          });
        }
      });
      return true;
    } catch (e) {
      log('Error during database restore: $e');
      return false;
    }
  }
}
