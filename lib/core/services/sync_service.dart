import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'package:church_attendance_app/core/services/api_service.dart';
import 'dart:developer';

enum SyncStatus { idle, syncing, success, error }

class SyncService {
  static final SyncService instance = SyncService._();
  SyncService._();

  final ApiService _apiService = ApiService();
  
  final ValueNotifier<SyncStatus> statusNotifier = ValueNotifier<SyncStatus>(SyncStatus.idle);
  final ValueNotifier<int> pendingSyncCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String?> lastSyncedNotifier = ValueNotifier<String?>(null);

  static const String keyLastSynced = 'sync_last_synced_time';

  /// Initializes the sync service by checking pending counts and restoring last synced time
  Future<void> init() async {
    await updatePendingCount();
    final prefs = await SharedPreferences.getInstance();
    lastSyncedNotifier.value = prefs.getString(keyLastSynced);
  }

  /// Calculates total pending sync records across all tables
  Future<int> updatePendingCount() async {
    try {
      final sessions = await LocalDbService.instance.getUnsyncedSessions();
      final attendance = await LocalDbService.instance.getUnsyncedAttendance();
      final members = await LocalDbService.instance.getUnsyncedMembers();
      final visitors = await LocalDbService.instance.getUnsyncedVisitors();

      final total = sessions.length + attendance.length + members.length + visitors.length;
      pendingSyncCountNotifier.value = total;
      return total;
    } catch (e) {
      log('Error updating pending sync count: $e');
      return 0;
    }
  }

  /// Performs full database sync with central REST API
  Future<void> performSync() async {
    if (statusNotifier.value == SyncStatus.syncing) return;
    
    statusNotifier.value = SyncStatus.syncing;
    log('Sync started...');

    try {
      final prefs = await SharedPreferences.getInstance();
      final baseUrl = prefs.getString(ApiService.keyApiBaseUrl) ?? ApiService.defaultBaseUrl;
      final isMockMode = baseUrl.contains('example.com');

      // 1. Sync Sessions
      final unsyncedSessions = await LocalDbService.instance.getUnsyncedSessions();
      if (unsyncedSessions.isNotEmpty) {
        log('Syncing ${unsyncedSessions.length} sessions...');
        bool ok = false;
        if (isMockMode) {
          await Future.delayed(const Duration(milliseconds: 600)); // Simulate delay
          ok = true;
        } else {
          ok = await _apiService.syncSessions(unsyncedSessions);
        }

        if (ok) {
          final ids = unsyncedSessions.map((s) => s['id'] as String).toList();
          await LocalDbService.instance.markSessionsSynced(ids);
          log('Sessions synced successfully.');
        } else {
          throw Exception('Failed to sync sessions');
        }
      }

      // 2. Sync Visitors
      final unsyncedVisitors = await LocalDbService.instance.getUnsyncedVisitors();
      if (unsyncedVisitors.isNotEmpty) {
        log('Syncing ${unsyncedVisitors.length} visitors...');
        bool ok = false;
        if (isMockMode) {
          await Future.delayed(const Duration(milliseconds: 600));
          ok = true;
        } else {
          ok = await _apiService.syncVisitors(unsyncedVisitors);
        }

        if (ok) {
          final ids = unsyncedVisitors.map((v) => v['id'] as int).toList();
          await LocalDbService.instance.markVisitorsSynced(ids);
          log('Visitors synced successfully.');
        } else {
          throw Exception('Failed to sync visitors');
        }
      }

      // 3. Sync Attendance
      final unsyncedAttendance = await LocalDbService.instance.getUnsyncedAttendance();
      if (unsyncedAttendance.isNotEmpty) {
        log('Syncing ${unsyncedAttendance.length} attendance records...');
        bool ok = false;
        if (isMockMode) {
          await Future.delayed(const Duration(milliseconds: 800));
          ok = true;
        } else {
          ok = await _apiService.syncAttendance(unsyncedAttendance);
        }

        if (ok) {
          final ids = unsyncedAttendance.map((a) => a['id'] as int).toList();
          await LocalDbService.instance.markAttendanceSynced(ids);
          log('Attendance records synced successfully.');
        } else {
          throw Exception('Failed to sync attendance');
        }
      }

      // 4. Sync Members (Bidirectional)
      final unsyncedMembers = await LocalDbService.instance.getUnsyncedMembers();
      log('Syncing member directory additions...');
      List<Map<String, dynamic>>? remoteMembers;
      if (isMockMode) {
        await Future.delayed(const Duration(milliseconds: 600));
        // Return dummy new server members for simulation
        remoteMembers = [
          {'name': 'Pastor Joshua Smith', 'department': 'Ministry'},
          {'name': 'Sister Hannah Brown', 'department': 'Choir'},
        ];
      } else {
        remoteMembers = await _apiService.syncMembers(unsyncedMembers);
      }

      if (remoteMembers != null) {
        // Mark local ones as synced
        if (unsyncedMembers.isNotEmpty) {
          final ids = unsyncedMembers.map((m) => m['id'] as int).toList();
          await LocalDbService.instance.markMembersSynced(ids);
        }
        // Save new additions from the remote directory
        await LocalDbService.instance.upsertSyncedMembers(remoteMembers);
        log('Members synced successfully.');
      } else if (unsyncedMembers.isNotEmpty) {
        throw Exception('Failed to sync member directory');
      }

      // Sync complete!
      final now = DateTime.now();
      final timeStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
      await prefs.setString(keyLastSynced, timeStr);
      lastSyncedNotifier.value = timeStr;
      
      await updatePendingCount();
      statusNotifier.value = SyncStatus.success;
      log('Sync completed successfully.');

      // Return to idle after a few seconds
      Future.delayed(const Duration(seconds: 3), () {
        if (statusNotifier.value == SyncStatus.success) {
          statusNotifier.value = SyncStatus.idle;
        }
      });
    } catch (e) {
      log('Sync failed: $e');
      statusNotifier.value = SyncStatus.error;
      await updatePendingCount();
    }
  }

  /// Downloads all church database records from central REST API and restores the local database
  Future<bool> restoreFromCentralDatabase() async {
    try {
      statusNotifier.value = SyncStatus.syncing;
      log('Starting cloud restore...');
      final data = await _apiService.downloadAllData();
      if (data == null) {
        statusNotifier.value = SyncStatus.error;
        log('Restore failed: Could not fetch data from central server.');
        return false;
      }
      
      final ok = await LocalDbService.instance.clearAndRestoreDatabase(
        data['sessions'] ?? [],
        data['attendance'] ?? [],
        data['members'] ?? [],
        data['visitors'] ?? [],
      );

      if (ok) {
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now();
        final timeStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
        await prefs.setString(keyLastSynced, timeStr);
        lastSyncedNotifier.value = timeStr;
        await updatePendingCount();
        statusNotifier.value = SyncStatus.success;
        log('Restore completed successfully. Local database rebuilt.');
        
        Future.delayed(const Duration(seconds: 3), () {
          if (statusNotifier.value == SyncStatus.success) {
            statusNotifier.value = SyncStatus.idle;
          }
        });
        return true;
      } else {
        statusNotifier.value = SyncStatus.error;
        log('Restore failed: Error importing records into local database.');
        return false;
      }
    } catch (e) {
      log('Restore failed: $e');
      statusNotifier.value = SyncStatus.error;
      return false;
    }
  }
}
