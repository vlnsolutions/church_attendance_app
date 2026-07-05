import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:church_attendance_app/core/services/web_server_service.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'package:church_attendance_app/core/services/sync_service.dart';
import 'package:church_attendance_app/core/services/api_service.dart';
import 'package:church_attendance_app/features/dashboard/presentation/history_screen.dart';
import 'package:church_attendance_app/features/dashboard/presentation/member_list_screen.dart';
import 'package:church_attendance_app/features/dashboard/presentation/analytics_screen.dart';
import 'package:church_attendance_app/features/dashboard/presentation/admin_lock_screen.dart';
import 'package:church_attendance_app/core/utils/file_utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  // Map of sessionId -> { 'name': String, 'attendees': List }
  final Map<String, Map<String, dynamic>> _activeSessions = {};
  String? _selectedSessionId;
  StreamSubscription? _checkInSub;
  bool _isLocked = false;
  String? _storedPin;

  @override
  void initState() {
    super.initState();
    _checkInSub = LocalWebServerService.checkInStream.stream.listen((data) {
      final sessionId = data['sessionId'] as String?;
      if (mounted && sessionId != null && _activeSessions.containsKey(sessionId)) {
        setState(() {
          (_activeSessions[sessionId]!['attendees'] as List).insert(0, data);
        });
        SyncService.instance.performSync();
      }
    });

    _checkSecurityPin();

    SyncService.instance.init().then((_) {
      SyncService.instance.performSync();
    });
  }

  Future<void> _checkSecurityPin() async {
    final prefs = await SharedPreferences.getInstance();
    final pin = prefs.getString('security_admin_pin');
    if (pin != null && pin.isNotEmpty) {
      setState(() {
        _storedPin = pin;
        _isLocked = true;
      });
    }
  }

  @override
  void dispose() {
    _checkInSub?.cancel();
    super.dispose();
  }



  static const List<Map<String, dynamic>> _sessionOptions = [
    {
      'name': 'Sunday (Divine Service)',
      'icon': Icons.church,
      'color': 0xFF0F3A7A,
      'subtitle': 'Main Sunday worship service',
    },
    {
      'name': 'Tuesday (Bible Studies)',
      'icon': Icons.menu_book,
      'color': 0xFF1565C0,
      'subtitle': 'Midweek Bible study service',
    },
    {
      'name': 'Friday (Prayer Time)',
      'icon': Icons.volunteer_activism,
      'color': 0xFF6A1B9A,
      'subtitle': 'Friday evening prayer meeting',
    },
    {
      'name': 'Other (Custom Service)',
      'icon': Icons.edit_calendar,
      'color': 0xFF2E7D32,
      'subtitle': 'Special programs & events',
    },
  ];

  Future<void> _createSession() async {
    final TextEditingController customController = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) {
          bool showCustomInput = false;
          return StatefulBuilder(
            builder: (context, setInner) => Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.qr_code, color: AppColors.primary, size: 28),
                        SizedBox(width: 10),
                        Text('Select a Service',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('Choose which service to generate a QR code for',
                        style: TextStyle(color: Colors.grey, fontSize: 13)),
                    const SizedBox(height: 20),

                    // Session Cards
                    ..._sessionOptions.map((option) {
                      final isCustom = option['name'] == 'Other (Custom Service)';
                      final alreadyActive = _activeSessions.values.any((s) => s['name'] == option['name']);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          onTap: alreadyActive
                              ? null
                              : () {
                                  if (isCustom) {
                                    setInner(() => showCustomInput = true);
                                  } else {
                                    Navigator.pop(context, option['name'] as String);
                                  }
                                },
                          borderRadius: BorderRadius.circular(14),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            decoration: BoxDecoration(
                              color: alreadyActive
                                  ? Colors.grey.shade100
                                  : Color(option['color'] as int).withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: alreadyActive
                                    ? Colors.grey.shade200
                                    : Color(option['color'] as int).withValues(alpha: 0.4),
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: alreadyActive
                                        ? Colors.grey.shade200
                                        : Color(option['color'] as int).withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: option['icon'] == Icons.church
                                      ? ClipOval(
                                          child: Image.asset(
                                            'assets/images/church_logo.png',
                                            width: 22,
                                            height: 22,
                                            fit: BoxFit.cover,
                                            color: alreadyActive ? Colors.grey : null,
                                            colorBlendMode: alreadyActive ? BlendMode.saturation : null,
                                          ),
                                        )
                                      : Icon(
                                          option['icon'] as IconData,
                                          color: alreadyActive
                                              ? Colors.grey
                                              : Color(option['color'] as int),
                                          size: 22,
                                        ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        option['name'] as String,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: alreadyActive ? Colors.grey : Colors.black87,
                                        ),
                                      ),
                                      Text(
                                        alreadyActive ? '⚡ Already active' : option['subtitle'] as String,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: alreadyActive ? Colors.orange : Colors.grey,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!alreadyActive)
                                  Icon(Icons.arrow_forward_ios,
                                      size: 14,
                                      color: Color(option['color'] as int)),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),

                    // Custom session input
                    if (showCustomInput) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customController,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Custom Service Name',
                          hintText: 'e.g., Youth Summit 2026',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.edit),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.qr_code),
                        label: const Text('Generate QR Code'),
                        onPressed: () {
                          final val = customController.text.trim();
                          Navigator.pop(context, val.isEmpty ? 'Custom Service' : val);
                        },
                      ),
                    ],

                    const SizedBox(height: 4),
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (name == null) return;

    final alreadyActive = _activeSessions.values.any((s) => s['name'] == name);
    if (alreadyActive && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$name" is already active!'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final newId = await LocalDbService.instance.createSession(name);
    setState(() {
      _activeSessions[newId] = {
        'name': name,
        'attendees': <Map<String, dynamic>>[],
      };
      _selectedSessionId = newId;
    });
    SyncService.instance.performSync();
  }

  Future<void> _endSession(String sessionId) async {
    final sessionName = _activeSessions[sessionId]?['name'] ?? 'Service';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End Service?'),
        content: Text('Are you sure you want to end "$sessionName"? The service will be saved to history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End Service'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await LocalDbService.instance.endSession(sessionId);
    setState(() {
      _activeSessions.remove(sessionId);
      if (_selectedSessionId == sessionId) {
        _selectedSessionId = _activeSessions.isNotEmpty ? _activeSessions.keys.first : null;
      }
    });
    SyncService.instance.performSync();
  }

  Future<void> _showSyncSettingsDialog() async {
    final prefs = await SharedPreferences.getInstance();
    final urlController = TextEditingController(text: prefs.getString(ApiService.keyApiBaseUrl) ?? ApiService.defaultBaseUrl);
    final tokenController = TextEditingController(text: prefs.getString(ApiService.keyApiToken) ?? '');

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_sync_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('REST API Synchronization'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Configure the connection to your central church directory database backend to upload attendance and download member listings.',
                style: TextStyle(fontSize: 13, color: Colors.grey, height: 1.4),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: urlController,
                decoration: const InputDecoration(
                  labelText: 'API Base URL',
                  hintText: 'e.g. https://api.yourchurch.org/v1',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: tokenController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Bearer Auth Token',
                  hintText: 'Optional secret JWT / token',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Note: Using the default example.com URL will simulate a successful mock sync for testing offline-first operations.',
                style: TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
              ),
              const Divider(height: 32),
              const Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 20),
                  SizedBox(width: 8),
                  Text('Admin Screen PIN Lock', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Add an extra layer of security. If enabled, opening the admin panel will require entering a 4-digit PIN.',
                style: TextStyle(fontSize: 11, color: Colors.grey, height: 1.4),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _storedPin != null ? Colors.red.shade800 : AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: Icon(_storedPin != null ? Icons.lock_open_rounded : Icons.lock_rounded),
                label: Text(_storedPin != null ? 'Disable or Change PIN Lock' : 'Setup Admin PIN Lock'),
                onPressed: () async {
                  Navigator.pop(context);
                  if (_storedPin != null) {
                    _promptAuthToChangePin();
                  } else {
                    _openPinSetupFlow();
                  }
                },
              ),
              const Divider(height: 32),
              const Row(
                children: [
                  Icon(Icons.storage_rounded, color: AppColors.primary, size: 20),
                  SizedBox(width: 8),
                  Text('Database Maintenance', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Safeguard your records. Create local SQL database backup files or restore from an existing database file.',
                style: TextStyle(fontSize: 11, color: Colors.grey, height: 1.4),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Export Backup'),
                      onPressed: () async {
                        Navigator.pop(context);
                        _exportDatabaseBackup();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.upload_rounded, size: 18),
                      label: const Text('Import Backup'),
                      onPressed: () async {
                        Navigator.pop(context);
                        _restoreDatabase();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.teal.shade800,
                    side: BorderSide(color: Colors.teal.shade300),
                  ),
                  icon: const Icon(Icons.cloud_download_rounded, size: 18),
                  label: const Text('Restore from Cloud API'),
                  onPressed: () async {
                    Navigator.pop(context);
                    _restoreFromCloudApi();
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final url = urlController.text.trim();
              final token = tokenController.text.trim();
              final navigator = Navigator.of(context);
              if (url.isNotEmpty) {
                await prefs.setString(ApiService.keyApiBaseUrl, url);
              } else {
                await prefs.remove(ApiService.keyApiBaseUrl);
              }
              if (token.isNotEmpty) {
                await prefs.setString(ApiService.keyApiToken, token);
              } else {
                await prefs.remove(ApiService.keyApiToken);
              }
              navigator.pop();
              SyncService.instance.performSync();
            },
            child: const Text('Save & Sync'),
          ),
        ],
      ),
    );
  }

  void _openPinSetupFlow() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminLockScreen(
          isSetupMode: true,
          onSuccess: (newPin) {
            setState(() {
              _storedPin = newPin;
              _isLocked = false;
            });
            Navigator.pop(context); // Close setup screen
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Admin PIN Lock successfully enabled!'),
                backgroundColor: AppColors.success,
              ),
            );
          },
        ),
      ),
    );
  }

  void _promptAuthToChangePin() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminLockScreen(
          correctPin: _storedPin,
          onSuccess: (_) {
            Navigator.pop(context); // Close unlock authentication screen
            _showPinManageOptionsDialog();
          },
        ),
      ),
    );
  }

  void _showPinManageOptionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Manage PIN Lock'),
        content: const Text('Would you like to change your PIN or completely disable the lock?'),
        actions: [
          TextButton(
            onPressed: () async {
              final navigator = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(context);
              final prefs = await SharedPreferences.getInstance();
              await prefs.remove('security_admin_pin');
              setState(() {
                _storedPin = null;
                _isLocked = false;
              });
              navigator.pop();
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Admin PIN Lock successfully disabled.'),
                  backgroundColor: AppColors.success,
                ),
              );
            },
            child: const Text('Disable PIN Lock', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _openPinSetupFlow();
            },
            child: const Text('Change PIN'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportDatabaseBackup() async {
    final path = await LocalDbService.instance.backupDatabase();
    if (!mounted) return;

    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Database backup file saved: $path'),
          backgroundColor: AppColors.success,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: Platform.isWindows || Platform.isMacOS || Platform.isLinux ? 'Open Folder' : 'Share File',
            textColor: Colors.white,
            onPressed: () {
              FileUtils.openOrShareFile(path);
            },
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to backup database.'), backgroundColor: AppColors.error),
      );
    }
  }



  Future<void> _backupDatabase() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Text('Backing up database & CSV...'),
          ],
        ),
      ),
    );

    final path = await LocalDbService.instance.backupDatabase();
    if (!mounted) return;
    Navigator.pop(context);

    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Database & All History CSV saved to Documents!'),
          backgroundColor: AppColors.success,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: Platform.isWindows || Platform.isMacOS || Platform.isLinux ? 'Open Folder' : 'Share File',
            textColor: Colors.white,
            onPressed: () {
              FileUtils.openOrShareFile(path);
            },
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to backup database.'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _restoreDatabase() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Database Backup File to Restore',
      type: FileType.any,
    );

    if (result == null || result.files.single.path == null) return;

    final filePath = result.files.single.path!;
    if (!filePath.endsWith('.db')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a valid SQLite .db backup file.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore Database?'),
        content: const Text(
          'Are you sure you want to restore from this backup file? This will replace all current attendance records and sessions with the data in the backup.',
          style: TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore Database'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Text('Restoring database...'),
          ],
        ),
      ),
    );

    final success = await LocalDbService.instance.restoreDatabase(filePath);
    if (!mounted) return;
    Navigator.pop(context);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Database restored successfully!'),
          backgroundColor: AppColors.success,
          duration: Duration(seconds: 4),
        ),
      );
      setState(() {
        _activeSessions.clear();
        _selectedSessionId = null;
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to restore database.'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _restoreFromCloudApi() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from Cloud API?'),
        content: const Text(
          'WARNING: This will completely replace your local church directory, sessions, and attendance history with records from the central server.\n\nMake sure you have configured the correct API Base URL and Auth Token.',
          style: TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Download & Restore'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Text('Downloading & restoring database...'),
          ],
        ),
      ),
    );

    final success = await SyncService.instance.restoreFromCentralDatabase();
    if (!mounted) return;
    Navigator.pop(context); // Dismiss progress dialog

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Database restored from central API successfully!'),
          backgroundColor: AppColors.success,
          duration: Duration(seconds: 4),
        ),
      );
      
      // Re-load active sessions (sessions that have null endTime)
      final db = await LocalDbService.instance.database;
      final active = await db.query('sessions', where: 'endTime IS NULL');
      
      setState(() {
        _activeSessions.clear();
        for (var s in active) {
          final id = s['id'] as String;
          _activeSessions[id] = {
            'name': s['sessionName'] as String,
            'attendees': <Map<String, dynamic>>[],
          };
        }
        
        _selectedSessionId = _activeSessions.isNotEmpty ? _activeSessions.keys.first : null;
      });
      
      // Fetch recent attendees for active sessions
      for (var sid in _activeSessions.keys) {
        final attendeesList = await LocalDbService.instance.getAttendanceForSession(sid);
        if (mounted) {
          setState(() {
            _activeSessions[sid]!['attendees'] = List<Map<String, dynamic>>.from(attendeesList);
          });
        }
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to restore database from central API.'), backgroundColor: AppColors.error),
      );
    }
  }

  Widget _buildStat(String label, String value, {bool isDark = false}) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : AppColors.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: isDark ? Colors.white70 : Colors.grey,
            fontSize: 12,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLocked && _storedPin != null) {
      return AdminLockScreen(
        correctPin: _storedPin,
        onSuccess: (pin) {
          setState(() {
            _isLocked = false;
          });
        },
      );
    }

    final selectedSession = _selectedSessionId != null ? _activeSessions[_selectedSessionId] : null;
    final List<Map<String, dynamic>> attendees = selectedSession != null
        ? List<Map<String, dynamic>>.from(selectedSession['attendees'] as List)
        : [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('VPNLBC Attendance System'),
        actions: [
          // Dynamic Sync Status Indicator
          ValueListenableBuilder<SyncStatus>(
            valueListenable: SyncService.instance.statusNotifier,
            builder: (context, status, _) {
              return ValueListenableBuilder<int>(
                valueListenable: SyncService.instance.pendingSyncCountNotifier,
                builder: (context, pendingCount, _) {
                  IconData icon;
                  Color color;
                  String tooltip;

                  switch (status) {
                    case SyncStatus.syncing:
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        child: const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                      );
                    case SyncStatus.success:
                      icon = Icons.cloud_done;
                      color = Colors.greenAccent;
                      tooltip = 'Synced Successfully';
                      break;
                    case SyncStatus.error:
                      icon = Icons.cloud_off;
                      color = Colors.redAccent;
                      tooltip = 'Sync Error (Tap to configure)';
                      break;
                    case SyncStatus.idle:
                      if (pendingCount > 0) {
                        icon = Icons.backup_rounded;
                        color = Colors.amberAccent;
                        tooltip = '$pendingCount unsynced changes. Tap to Sync.';
                      } else {
                        icon = Icons.cloud_queue;
                        color = Colors.white70;
                        tooltip = 'All changes synced';
                      }
                  }

                  return IconButton(
                    icon: Icon(icon, color: color),
                    tooltip: tooltip,
                    onPressed: () {
                      if (status != SyncStatus.syncing) {
                        SyncService.instance.performSync();
                      }
                    },
                  );
                },
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.sync_lock_rounded, color: Colors.white),
            tooltip: 'REST API Sync Settings',
            onPressed: _showSyncSettingsDialog,
          ),
          const VerticalDivider(color: Colors.white24, width: 20, indent: 12, endIndent: 12),
          TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AnalyticsScreen())),
            icon: const Icon(Icons.bar_chart_rounded, color: Colors.white),
            label: const Text('Analytics', style: TextStyle(color: Colors.white)),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
            icon: const Icon(Icons.history, color: Colors.white),
            label: const Text('View History', style: TextStyle(color: Colors.white)),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: _backupDatabase,
            icon: const Icon(Icons.backup_rounded, color: Colors.white),
            label: const Text('Backup DB', style: TextStyle(color: Colors.white)),
          ),
          TextButton.icon(
            onPressed: _restoreDatabase,
            icon: const Icon(Icons.restore_rounded, color: Colors.white),
            label: const Text('Restore DB', style: TextStyle(color: Colors.white)),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 800;

          final leftPanel = Container(
            color: Colors.white,
            padding: EdgeInsets.all(isWide ? 20 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- Active Sessions Header ---
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Active Services', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primary)),
                    ElevatedButton.icon(
                      onPressed: _createSession,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New Service'),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // --- Session Tabs ---
                if (_activeSessions.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(10)),
                    child: const Center(
                      child: Column(
                        children: [
                          Icon(Icons.event_busy, size: 40, color: Colors.grey),
                          SizedBox(height: 8),
                          Text('No active services', style: TextStyle(color: Colors.grey)),
                          Text('Tap "New Service" to get started', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        ],
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _activeSessions.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final sid = _activeSessions.keys.elementAt(index);
                        final sName = _activeSessions[sid]!['name'] as String;
                        final isSelected = sid == _selectedSessionId;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedSessionId = sid),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected ? AppColors.primary : Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: isSelected ? AppColors.primary : Colors.grey.shade200),
                            ),
                            child: Text(
                              sName,
                              style: TextStyle(
                                color: isSelected ? Colors.white : Colors.grey.shade700,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                if (selectedSession != null) ...[
                  const SizedBox(height: 16),
                  // End session button for selected
                  ElevatedButton.icon(
                    onPressed: () => _endSession(_selectedSessionId!),
                    icon: const Icon(Icons.stop, size: 16),
                    label: Text('End "${selectedSession['name']}"'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
                  ),
                  const SizedBox(height: 16),

                  // Live Stats
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryLight],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 6)),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildStat('Total', attendees.length.toString(), isDark: true),
                        _buildStat('Members', attendees.where((a) => (a['isFirstVisit'] ?? false) == false).length.toString(), isDark: true),
                        _buildStat('Visitors', attendees.where((a) => (a['isFirstVisit'] ?? false) == true).length.toString(), isDark: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        width: 4,
                        height: 18,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text('Recent Check-ins', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],

                // Live Feed
                Expanded(
                  child: selectedSession == null
                      ? const Center(child: Text('Select a service to view its attendance', style: TextStyle(color: Colors.grey)))
                      : attendees.isEmpty
                          ? const Center(child: Text('Waiting for members to scan the QR code...', style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              padding: const EdgeInsets.only(top: 8),
                              itemCount: attendees.length,
                              itemBuilder: (context, index) {
                                final attendee = attendees[index];
                                final isFirstVisit = attendee['isFirstVisit'] ?? false;
                                final name = attendee['memberName'] ?? 'Unknown';
                                final dept = attendee['department'] ?? 'Congregation';

                                String timeFormatted = '';
                                if (attendee['timestamp'] != null) {
                                  final dt = DateTime.parse(attendee['timestamp']).toLocal();
                                  int hour = dt.hour;
                                  final ampm = hour >= 12 ? 'PM' : 'AM';
                                  if (hour > 12) hour -= 12;
                                  if (hour == 0) hour = 12;
                                  timeFormatted = '$hour:${dt.minute.toString().padLeft(2, '0')} $ampm';
                                }

                                return AnimatedContainer(
                                  duration: Duration(milliseconds: 300 + (index * 50)),
                                  curve: Curves.easeOut,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    decoration: BoxDecoration(
                                      color: isFirstVisit
                                          ? AppColors.accent.withValues(alpha: 0.08)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isFirstVisit
                                            ? AppColors.accent.withValues(alpha: 0.3)
                                            : Colors.grey.shade200,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.04),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: ListTile(
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                      leading: CircleAvatar(
                                        radius: 22,
                                        backgroundColor: isFirstVisit
                                            ? AppColors.accent
                                            : AppColors.primary,
                                        child: Text(
                                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                      title: Text(
                                        name,
                                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                      ),
                                      subtitle: Row(
                                        children: [
                                          if (isFirstVisit)
                                            Container(
                                              margin: const EdgeInsets.only(right: 6, top: 2),
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppColors.accent,
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'FIRST VISIT',
                                                style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                                              ),
                                            )
                                          else
                                            Text(
                                              dept,
                                              style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                                            ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '• $timeFormatted',
                                            style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                      trailing: Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: AppColors.success.withValues(alpha: 0.1),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.check, color: AppColors.success, size: 14),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          );

          final rightPanel = Container(
            color: AppColors.backgroundLight,
            child: _activeSessions.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.qr_code_scanner, size: 80, color: Colors.grey),
                        SizedBox(height: 16),
                        Text('No Active Services', style: TextStyle(fontSize: 24, color: Colors.grey)),
                        SizedBox(height: 8),
                        Text('Tap "New Service" to generate a QR code', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(24),
                    children: _activeSessions.entries.map((entry) {
                      final sid = entry.key;
                      final sName = entry.value['name'] as String;
                      final isSelected = sid == _selectedSessionId;
                      final attendeeCount = (entry.value['attendees'] as List).length;

                      return GestureDetector(
                        onTap: () => setState(() => _selectedSessionId = sid),
                        child: ValueListenableBuilder<String?>(
                          valueListenable: LocalWebServerService.serverUrlNotifier,
                          builder: (context, serverUrl, child) {
                            final url = '${serverUrl ?? "Generating..."}/checkin/$sid';
                            return AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(bottom: 24),
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isSelected ? AppColors.primary : Colors.grey.shade100,
                              width: isSelected ? 2 : 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isSelected ? 0.1 : 0.05),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // Header Row
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          sName,
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                            color: isSelected ? AppColors.primary : Colors.black87,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: AppColors.success.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.circle, size: 8, color: AppColors.success),
                                              const SizedBox(width: 4),
                                              Text('$attendeeCount checked in • LIVE', style: const TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.bold)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: () => _endSession(sid),
                                    icon: const Icon(Icons.stop, size: 14),
                                    label: const Text('End'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.error,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              // QR Code
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  border: Border.all(color: Colors.grey.shade200),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: QrImageView(
                                  data: url,
                                  version: QrVersions.auto,
                                  size: isWide ? 280.0 : 200.0,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Point your phone camera at this QR code',
                                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                url,
                                style: const TextStyle(color: Colors.grey, fontSize: 11),
                              ),
                              const SizedBox(height: 16),
                              // Warning badge for local IP or 127.0.0.1
                              if (serverUrl == null || !serverUrl.startsWith('https://'))
                                Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.amber.shade300),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 18),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              serverUrl?.contains('127.0.0.1') == true
                                                  ? 'Loopback IP (127.0.0.1) detected. Other devices cannot connect to this.'
                                                  : 'Connecting tunnel... Devices on the same Wi-Fi can check in now.',
                                              style: TextStyle(color: Colors.amber.shade900, fontSize: 11, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              // Success badge when public tunnel is active
                              if (serverUrl != null && serverUrl.startsWith('https://'))
                                Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.green.shade300),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.public_rounded, color: Colors.green.shade800, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Public URL active! Anyone can check in from any network.',
                                          style: TextStyle(color: Colors.green.shade800, fontSize: 11, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                            ],
                          ),
                        );
                      },
                    ),
                  );
                    }).toList(),
                  ),
          );

          if (isWide) {
            return Row(
              children: [
                SizedBox(width: 380, child: leftPanel),
                Expanded(child: rightPanel),
              ],
            );
          } else {
            return Column(
              children: [
                SizedBox(height: constraints.maxHeight * 0.45, child: rightPanel),
                Expanded(child: leftPanel),
              ],
            );
          }
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MemberListScreen())),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        tooltip: 'Member List',
        child: const Icon(Icons.people),
      ),
    );
  }
}
