import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:developer';

class ApiService {
  final Dio _dio;
  static const String keyApiBaseUrl = 'sync_api_base_url';
  static const String keyApiToken = 'sync_api_auth_token';
  static const String defaultBaseUrl = 'https://api.vpnlbc.example.com/v1';

  ApiService() : _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  )) {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final prefs = await SharedPreferences.getInstance();
        final baseUrl = prefs.getString(keyApiBaseUrl) ?? defaultBaseUrl;
        final token = prefs.getString(keyApiToken);

        options.baseUrl = baseUrl;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        return handler.next(options);
      },
      onResponse: (response, handler) {
        return handler.next(response);
      },
      onError: (DioException e, handler) {
        log('API Error [${e.response?.statusCode}]: ${e.message}');
        return handler.next(e);
      },
    ));
  }

  Dio get client => _dio;

  /// Syncs session logs to the remote server.
  Future<bool> syncSessions(List<Map<String, dynamic>> sessions) async {
    if (sessions.isEmpty) return true;
    try {
      final response = await _dio.post('/sessions/sync', data: {'sessions': sessions});
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      log('Failed to sync sessions: $e');
      return false;
    }
  }

  /// Syncs attendance records to the remote server.
  Future<bool> syncAttendance(List<Map<String, dynamic>> attendanceLogs) async {
    if (attendanceLogs.isEmpty) return true;
    try {
      final response = await _dio.post('/attendance/sync', data: {'attendance': attendanceLogs});
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      log('Failed to sync attendance: $e');
      return false;
    }
  }

  /// Syncs visitor records to the remote server.
  Future<bool> syncVisitors(List<Map<String, dynamic>> visitors) async {
    if (visitors.isEmpty) return true;
    try {
      final response = await _dio.post('/visitors/sync', data: {'visitors': visitors});
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      log('Failed to sync visitors: $e');
      return false;
    }
  }

  /// Bidirectional sync for member directory.
  /// Sends local new members, receives complete updated list of members from server.
  Future<List<Map<String, dynamic>>?> syncMembers(List<Map<String, dynamic>> localMembers) async {
    try {
      final response = await _dio.post('/members/sync', data: {'members': localMembers});
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        if (data is Map && data['members'] is List) {
          return List<Map<String, dynamic>>.from(data['members']);
        } else if (data is List) {
          return List<Map<String, dynamic>>.from(data);
        }
      }
      return null;
    } catch (e) {
      log('Failed to sync members: $e');
      return null;
    }
  }

  /// Downloads all historical church database records from the central server.
  /// Returns a map containing lists of sessions, attendance, members, and visitors.
  Future<Map<String, List<Map<String, dynamic>>>?> downloadAllData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final baseUrl = prefs.getString(keyApiBaseUrl) ?? defaultBaseUrl;
      final isMockMode = baseUrl.contains('example.com');

      if (isMockMode) {
        // Return simulated restore data
        await Future.delayed(const Duration(seconds: 2));
        final String mockSessionId = 'mock-restored-session-id';
        return {
          'sessions': [
            {
              'id': mockSessionId,
              'sessionName': 'Sunday Divine Service (Restored)',
              'startTime': DateTime.now().subtract(const Duration(days: 5)).toIso8601String(),
              'endTime': DateTime.now().subtract(const Duration(days: 5, hours: 2)).toIso8601String(),
              'synced': 1,
            }
          ],
          'attendance': [
            {
              'sessionId': mockSessionId,
              'memberName': 'Sister Hannah Brown',
              'department': 'Choir',
              'isFirstVisit': 0,
              'timestamp': DateTime.now().subtract(const Duration(days: 5, hours: 1)).toIso8601String(),
              'synced': 1,
            },
            {
              'sessionId': mockSessionId,
              'memberName': 'Brother Caleb Stone',
              'department': 'Protocol',
              'isFirstVisit': 1,
              'timestamp': DateTime.now().subtract(const Duration(days: 5, hours: 1)).toIso8601String(),
              'synced': 1,
            }
          ],
          'members': [
            {'name': 'Pastor Joshua Smith', 'department': 'Ministry', 'synced': 1},
            {'name': 'Sister Hannah Brown', 'department': 'Choir', 'synced': 1},
            {'name': 'Brother David Clark', 'department': 'Youth', 'synced': 1},
          ],
          'visitors': [
            {
              'name': 'Brother Caleb Stone',
              'phone': '+1 987 654 321',
              'email': 'caleb.stone@example.com',
              'timestamp': DateTime.now().subtract(const Duration(days: 5, hours: 1)).toIso8601String(),
              'synced': 1,
            }
          ]
        };
      }

      final response = await _dio.get('/restore/all');
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        if (data is Map) {
          return {
            'sessions': List<Map<String, dynamic>>.from(data['sessions'] ?? []),
            'attendance': List<Map<String, dynamic>>.from(data['attendance'] ?? []),
            'members': List<Map<String, dynamic>>.from(data['members'] ?? []),
            'visitors': List<Map<String, dynamic>>.from(data['visitors'] ?? []),
          };
        }
      }
      return null;
    } catch (e) {
      log('Failed to download restore data: $e');
      return null;
    }
  }
}
