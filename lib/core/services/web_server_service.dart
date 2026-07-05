import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';

class LocalWebServerService {
  static HttpServer? _server;
  static String? _localIp;
  static const int _defaultPort = 8080;
  static int _actualPort = _defaultPort;

  // Stream to broadcast live check-ins to the Flutter UI
  static final StreamController<Map<String, dynamic>> checkInStream = StreamController<Map<String, dynamic>>.broadcast();

  // Expose URL via ValueNotifier so UI can update
  static final ValueNotifier<String?> serverUrlNotifier = ValueNotifier<String?>(null);

  static String? get serverUrl => serverUrlNotifier.value;

  static Future<void> startServer() async {
    if (_server != null) return; // Already running

    // Kill any orphaned SSH tunnels from previous debug runs
    try {
      if (Platform.isWindows) {
        await Process.run('powershell', [
          '-Command',
          'Get-CimInstance Win32_Process -Filter "Name = \'ssh.exe\' AND (CommandLine LIKE \'%localhost.run%\' OR CommandLine LIKE \'%pinggy.io%\')" | Remove-CimInstance'
        ]);
      } else if (Platform.isMacOS || Platform.isLinux) {
        await Process.run('pkill', ['-f', 'localhost.run']);
        await Process.run('pkill', ['-f', 'pinggy.io']);
      }
      log('Cleaned up existing SSH tunnel processes.');
    } catch (e) {
      log('Error cleaning up existing SSH processes: $e');
    }

    final info = NetworkInfo();
    _localIp = await info.getWifiIP();
    
    // Fallback if network_info_plus fails (e.g. on Windows sometimes)
    if (_localIp == null) {
      for (var interface in await NetworkInterface.list()) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            _localIp = addr.address;
            break;
          }
        }
      }
    }
    
    _localIp ??= '127.0.0.1'; // Absolute fallback
    
    final router = Router();

    // Serve HTML check-in page
    router.get('/checkin/<sessionId>', (Request request, String sessionId) async {
      final db = await LocalDbService.instance.database;
      final sessionData = await db.query('sessions', where: 'id = ?', whereArgs: [sessionId]);
      
      if (sessionData.isEmpty || sessionData.first['endTime'] != null) {
        final sessionName = sessionData.isNotEmpty ? sessionData.first['sessionName'] as String : 'Service';
        return Response.ok(
          _getExpiredHtml(sessionName),
          headers: {
            'content-type': 'text/html; charset=utf-8',
            'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        );
      }

      final sessionName = sessionData.first['sessionName'] as String;
      return Response.ok(
        _getCheckInHtml(sessionId, sessionName),
        headers: {
          'content-type': 'text/html; charset=utf-8',
          'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
          'Pragma': 'no-cache',
          'Expires': '0',
        },
      );
    });

    // Serve logo
    router.get('/assets/logo', (Request request) async {
      try {
        final byteData = await rootBundle.load('assets/images/church_logo.png');
        final buffer = byteData.buffer;
        return Response.ok(
          buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes),
          headers: {'content-type': 'image/png'},
        );
      } catch (e) {
        return Response.notFound('Logo not found');
      }
    });

    // API to fetch members
    router.get('/api/members', (Request request) async {
      try {
        final members = await LocalDbService.instance.getMembers();
        return Response.ok(
          jsonEncode(members),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
            'Pragma': 'no-cache',
            'Expires': '0',
          },
        );
      } catch (e) {
        log('Error fetching members: $e');
        return Response.internalServerError(body: jsonEncode({'error': e.toString()}));
      }
    });

    // API to submit check-in
    router.post('/api/checkin', (Request request) async {
      final payload = await request.readAsString();
      final data = jsonDecode(payload);
      final String sessionId = data['sessionId'] ?? '';
      final String memberName = data['memberName'] ?? '';
      
      // Check if session has ended or is invalid
      final db = await LocalDbService.instance.database;
      final sessionData = await db.query('sessions', where: 'id = ?', whereArgs: [sessionId]);
      if (sessionData.isEmpty || sessionData.first['endTime'] != null) {
        log('Check-in rejected: Session has ended or does not exist for ID: $sessionId');
        return Response(
          410, // 410 Gone / Expired
          body: jsonEncode({'error': 'THIS SERVICE SESSION HAS ENDED. QR CODE EXPIRED.'}),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
          },
        );
      }
      
      final alreadyCheckedIn = await LocalDbService.instance.hasUserCheckedIn(sessionId, memberName);
      if (alreadyCheckedIn) {
        log('Duplicate check-in blocked for: $memberName');
        return Response(
          409,
          body: jsonEncode({'error': 'YOU HAVE ALREADY CHECK IN'}),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
          },
        );
      }

      data['timestamp'] = DateTime.now().toIso8601String();
      
      // Broadcast to UI
      checkInStream.add(data);
      // Save to SQLite
      await LocalDbService.instance.addAttendance(
        sessionId,
        memberName,
        data['department'] ?? 'Congregation',
        data['isFirstVisit'] ?? false,
        data['timestamp'],
        phone: data['phone'],
        address: data['address'] ?? data['email'],
      );
      
      log('Check-in received: $data');
      return Response.ok(jsonEncode({'success': true}));
    });

    final handler = Pipeline().addMiddleware(logRequests()).addHandler(router.call);

    // Try starting on port 8080, fallback up to 8090 if port is taken
    int portToTry = _defaultPort;
    bool started = false;
    while (!started && portToTry < _defaultPort + 10) {
      try {
        _server = await io.serve(handler, InternetAddress.anyIPv4, portToTry);
        _actualPort = portToTry;
        started = true;
        log('Local web server running on port $_actualPort');
      } catch (e) {
        log('Port $portToTry in use, trying next port...');
        portToTry++;
      }
    }

    if (!started) {
      log('Failed to start local web server. No available ports.');
      return;
    }

    serverUrlNotifier.value = 'http://$_localIp:$_actualPort';

    // Start SSH tunnel to expose server publicly
    _startTunnel();
  }

  static Process? _tunnelProcess;

  static Future<void> stopServer() async {
    _tunnelShouldRun = false;
    _tunnelProcess?.kill();
    _tunnelProcess = null;
    await _server?.close(force: true);
    _server = null;
    serverUrlNotifier.value = null;
  }

  static Future<void> restartServer() async {
    await stopServer();
    await startServer();
  }

  /// Starts a reverse SSH tunnel via localhost.run to expose the local
  /// web server on the public internet. When the public URL is detected,
  /// [serverUrlNotifier] is updated so the QR code automatically uses it.
  /// Auto-reconnects if the tunnel drops. Falls back to local IP if unavailable.
  static bool _tunnelShouldRun = false;

  static Future<void> _startTunnel() async {
    _tunnelShouldRun = true;
    _connectTunnel();
  }

  static Future<void> _ensureSshKeysExist() async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) return;
    try {
      final homeDir = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (homeDir == null) return;
      
      final sshDir = Directory('$homeDir/.ssh');
      if (!await sshDir.exists()) {
        await sshDir.create(recursive: true);
      }
      
      final rsaKey = File('${sshDir.path}/id_rsa');
      final edKey = File('${sshDir.path}/id_ed25519');
      
      if (!await rsaKey.exists() && !await edKey.exists()) {
        log('No SSH keys found. Auto-generating SSH keys...');
        final result = await Process.run('ssh-keygen', [
          '-t', 'ed25519',
          '-N', '',
          '-f', '${sshDir.path}/id_ed25519',
        ]);
        log('ssh-keygen exited. Output: ${result.stdout}, Error: ${result.stderr}');
      }
    } catch (e) {
      log('Error ensuring SSH keys exist: $e');
    }
  }

  static Future<void> _connectTunnel() async {
    if (!_tunnelShouldRun || _server == null) return;
    await _ensureSshKeysExist();

    final homeDir = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    String? keyPath;
    if (homeDir != null) {
      final sshDir = Directory('$homeDir/.ssh');
      final edKey = File('${sshDir.path}/id_ed25519');
      final rsaKey = File('${sshDir.path}/id_rsa');
      if (await edKey.exists()) {
        keyPath = edKey.path;
      } else if (await rsaKey.exists()) {
        keyPath = rsaKey.path;
      }
    }

    try {
      final List<String> sshArgs = [
        '-o', 'StrictHostKeyChecking=no',
        '-o', 'ServerAliveInterval=15',
        '-o', 'ServerAliveCountMax=3',
        '-o', 'ExitOnForwardFailure=yes',
        '-p', '443',
      ];

      if (keyPath != null) {
        sshArgs.addAll(['-i', keyPath]);
        log('Using SSH identity file: $keyPath');
      } else {
        log('No specific SSH identity file found, using default SSH agent.');
      }

      sshArgs.addAll([
        '-R', '80:127.0.0.1:$_actualPort',
        'free.pinggy.io',
      ]);

      log('Starting SSH tunnel with args: $sshArgs');
      _tunnelProcess = await Process.start('ssh', sshArgs);

      void handleOutput(String data) {
        log('SSH Tunnel Output: $data');
        // Match both xhqbu.free.pinggy.net and layru.run.pinggy-free.link domains
        final regex = RegExp(r'https://[a-zA-Z0-9.-]+\.(?:pinggy-free\.link|pinggy\.net)');
        final match = regex.firstMatch(data);
        if (match != null) {
          final publicUrl = match.group(0)!;
          serverUrlNotifier.value = publicUrl;
          log('Public tunnel URL active: $publicUrl');
        }
      }

      _tunnelProcess!.stdout.transform(utf8.decoder).listen(handleOutput);
      _tunnelProcess!.stderr.transform(utf8.decoder).listen(handleOutput);

      _tunnelProcess!.exitCode.then((code) {
        log('SSH tunnel exited with code: $code');
        // Fall back to local IP
        if (_server != null && _localIp != null) {
          serverUrlNotifier.value = 'http://$_localIp:$_actualPort';
        }
        // Auto-reconnect after 5 seconds if server is still running
        if (_tunnelShouldRun && _server != null) {
          log('Reconnecting tunnel in 5 seconds...');
          Future.delayed(const Duration(seconds: 5), _connectTunnel);
        }
      });
    } catch (e) {
      debugPrint('Tunnel unavailable (expected on mobile): $e');
    }
  }

  static String _getCheckInHtml(String sessionId, String sessionName) {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>VPNLBC Check-in</title>
    <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">
    <style>
        *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
        body {
            font-family: 'Inter', sans-serif;
            min-height: 100vh;
            background: linear-gradient(135deg, #0F3A7A 0%, #1a5fb4 50%, #0F3A7A 100%);
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 20px;
        }
        .wrapper { width: 100%; max-width: 440px; }
        .logo-area { text-align: center; margin-bottom: 24px; }
        .logo-icon {
            width: 80px; height: 80px;
            background: rgba(255,255,255,1);
            border-radius: 50%;
            display: inline-flex;
            align-items: center; justify-content: center;
            box-shadow: 0 8px 16px rgba(0,0,0,0.2);
            margin-bottom: 12px;
            overflow: hidden;
            border: 2px solid #D4AF37;
        }
        .logo-icon img {
            width: 100%;
            height: 100%;
            object-fit: cover;
        }
        .session-badge {
            display: inline-block;
            background: rgba(255,255,255,0.15);
            border: 1px solid rgba(255,255,255,0.3);
            border-radius: 50px; padding: 4px 16px;
            color: rgba(255,255,255,0.9);
            font-size: 13px; font-weight: 500;
            backdrop-filter: blur(10px);
        }
        .card {
            background: rgba(255,255,255,0.98);
            border-radius: 24px; padding: 36px 32px;
            box-shadow: 0 32px 64px rgba(0,0,0,0.25), 0 0 0 1px rgba(255,255,255,0.15);
        }
        .card-title { font-size: 22px; font-weight: 700; color: #0F3A7A; margin-bottom: 4px; }
        .card-sub { color: #888; font-size: 14px; margin-bottom: 28px; }
        .label { font-size: 12px; font-weight: 600; color: #555; letter-spacing: 0.5px; text-transform: uppercase; margin-bottom: 8px; }
        .toggle-group {
            display: flex; gap: 8px;
            background: #f1f3f5; border-radius: 12px; padding: 4px; margin-bottom: 22px;
        }
        .toggle-btn {
            flex: 1; padding: 10px; border: none; border-radius: 10px;
            font-size: 13px; font-weight: 600; cursor: pointer;
            transition: all 0.2s ease; background: transparent; color: #888;
        }
        .toggle-btn.active {
            background: #0F3A7A; color: white;
            box-shadow: 0 4px 12px rgba(15,58,122,0.35);
        }
        .form-group { margin-bottom: 20px; }
        input[type="text"], input[type="tel"], input[type="email"], select {
            width: 100%; padding: 16px 18px;
            border: 2px solid #eee; border-radius: 14px;
            font-size: 16px; font-family: 'Inter', sans-serif; color: #333;
            background: #fafafa;
            transition: border-color 0.2s ease, box-shadow 0.2s ease;
            appearance: none; -webkit-appearance: none;
        }
        input[type="text"]:focus, input[type="tel"]:focus, input[type="email"]:focus, select:focus {
            outline: none; border-color: #0F3A7A; background: white;
            box-shadow: 0 0 0 4px rgba(15,58,122,0.1);
        }
        select {
            background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 24 24'%3E%3Cpath fill='%23888' d='M7 10l5 5 5-5z'/%3E%3C/svg%3E");
            background-repeat: no-repeat; background-position: right 14px center; padding-right: 40px;
        }
        .submit-btn {
            width: 100%; padding: 16px;
            background: linear-gradient(135deg, #0F3A7A, #1a5fb4);
            color: white; border: none; border-radius: 12px;
            font-size: 16px; font-weight: 700; font-family: 'Inter', sans-serif;
            cursor: pointer; letter-spacing: 0.3px;
            transition: all 0.2s ease;
            box-shadow: 0 6px 20px rgba(15,58,122,0.4);
        }
        .submit-btn:hover { transform: translateY(-2px); box-shadow: 0 10px 28px rgba(15,58,122,0.45); }
        .submit-btn:active { transform: translateY(0); }
        .submit-btn.loading { opacity: 0.8; cursor: not-allowed; pointer-events: none; }
        #successCard { display: none; text-align: center; }
        .check-circle {
            width: 80px; height: 80px;
            background: linear-gradient(135deg, #43a047, #2e7d32);
            border-radius: 50%;
            display: flex; align-items: center; justify-content: center;
            margin: 0 auto 20px; font-size: 36px;
            box-shadow: 0 8px 24px rgba(67,160,71,0.4);
            animation: popIn 0.5s cubic-bezier(0.175, 0.885, 0.32, 1.275) forwards;
        }
        @keyframes popIn { 0% { transform: scale(0); opacity: 0; } 100% { transform: scale(1); opacity: 1; } }
        .success-title { font-size: 20px; font-weight: 700; color: #0F3A7A; margin-bottom: 8px; }
        .success-sub { font-size: 13px; color: #999; line-height: 1.6; }
        .success-name { font-size: 17px; font-weight: 700; color: #333; margin: 12px 0 4px; }
        @keyframes fadeSlideIn { from { opacity: 0; transform: translateY(20px); } to { opacity: 1; transform: translateY(0); } }
        #formCard { animation: fadeSlideIn 0.4s ease forwards; }
        .input-with-icon { position: relative; display: flex; align-items: center; }
        .input-with-icon input { width: 100%; padding-right: 44px; }
        .input-icon-btn {
            position: absolute; right: 8px; background: transparent; border: none;
            color: #0F3A7A; cursor: pointer; padding: 6px; display: flex;
            align-items: center; justify-content: center; border-radius: 8px;
            transition: background 0.2s;
        }
        .input-icon-btn:hover { background: rgba(15, 58, 122, 0.08); }
        .search-results {
            position: absolute; top: 100%; left: 0; right: 0; z-index: 1000;
            background: #fff; border: 1px solid #e0e0e0; border-radius: 12px;
            margin-top: 4px; box-shadow: 0 8px 24px rgba(0,0,0,0.12);
            max-height: 220px; overflow-y: auto; display: none;
        }
        .search-item {
            padding: 12px 16px; font-size: 15px; color: #333; cursor: pointer;
            border-bottom: 1px solid #f5f5f5; display: flex; justify-content: space-between;
            align-items: center; transition: background 0.15s; text-align: left;
        }
        .search-item:last-child { border-bottom: none; }
        .search-item:hover { background: #f8f9fa; color: #0F3A7A; }
        .search-item .dept-tag {
            font-size: 12px; background: #eef3f9; color: #0F3A7A;
            padding: 4px 8px; border-radius: 100px; font-weight: 500;
        }
        .search-item.no-match { color: #d32f2f; font-weight: 500; justify-content: center; text-align: center; }
        .search-item.no-match:hover { background: #fdecea; }
    </style>
</head>
<body>
    <div class="wrapper">
        <div class="logo-area">
            <div class="logo-icon"><img src="/assets/logo" alt="Church Logo"></div>
            <br>
            <span class="session-badge">$sessionName</span>
        </div>
        <div class="card" id="formCard">
            <h1 class="card-title">Welcome Back</h1>
            <p class="card-sub">Record your attendance for today's service.</p>
            <div class="label">I AM A</div>
            <div class="toggle-group">
                <button id="btnMember" class="toggle-btn active" onclick="setMode(false)">Church Member</button>
                <button id="btnVisitor" class="toggle-btn" onclick="setMode(true)">First Visit</button>
            </div>
            <div class="form-group" id="deptGroup">
                <div class="label">Department</div>
                <select id="departmentSelect">
                    <option value="Congregation">General Congregation</option>
                    <option value="Choir">Choir Department</option>
                    <option value="Youth">Youth Department</option>
                    <option value="Men">Men's Ministry</option>
                    <option value="Womens">Women's Ministry</option>
                    <option value="Young Adult">Young Adult Ministry</option>
                    <option value="Media">Media / Technical Team</option>
                    <option value="Sunday School">Sunday School Teachers</option>
                    <option value="Children">Children Ministry</option>
                    <option value="Protocol">Protocol / Security</option>
                </select>
            </div>
            <div class="form-group" id="nameGroup">
                <div class="label" id="nameLabel" style="margin-bottom: 8px;">Search Name</div>
                <div class="input-with-icon">
                    <input type="text" id="nameInput" placeholder="Type your name to search..." autocomplete="off" oninput="onNameInput()" onfocus="onNameInput()">
                    <button type="button" class="input-icon-btn" id="toggleModeBtn" onclick="toggleManualMode()" title="Toggle Directory Search / Manual Entry">
                        <svg id="searchModeIcon" xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                            <path d="M4 6h16M4 12h16M4 18h16"/>
                        </svg>
                    </button>
                    <div id="searchResults" class="search-results"></div>
                </div>
            </div>
            <div id="visitorFields" style="display: none;">
                <div class="form-group">
                    <div class="label">Phone Number</div>
                    <input type="tel" id="phoneInput" placeholder="e.g. +1 234 567 890" autocomplete="tel">
                </div>
                <div class="form-group">
                    <div class="label">Address</div>
                    <input type="text" id="addressInput" placeholder="e.g. 123 Main Street" autocomplete="street-address">
                </div>
            </div>
            <div id="errorBanner" style="display: none; background: #fdecea; color: #d32f2f; padding: 14px; border-radius: 12px; font-weight: 700; font-size: 15px; margin-bottom: 16px; text-align: center; border: 1.5px solid #f5c2c7;"></div>
            <button class="submit-btn" id="submitBtn" onclick="submitCheckin()">Check In Now</button>
        </div>
        <div class="card" id="successCard">
            <div class="check-circle">&#10003;</div>
            <p class="success-title">You're Checked In!</p>
            <p class="success-name" id="successName"></p>
            <p class="success-sub" id="successMessage">Welcome to $sessionName</p>
            <br>
            <p class="success-sub">God bless you as you worship with us today.</p>
        </div>
    </div>
    <script>
        const sessionId = "$sessionId";
        let isFirstVisit = false;
        let membersList = [];
        let isManualMode = false;

        window.onload = () => {
            const cachedName = localStorage.getItem('vpnlbc_name');
            const cachedIsFirstVisit = localStorage.getItem('vpnlbc_isFirstVisit') === 'true';
            const cachedDept = localStorage.getItem('vpnlbc_dept');
            if (cachedName) { document.getElementById('nameInput').value = cachedName; }
            if (cachedDept) { document.getElementById('departmentSelect').value = cachedDept; }
            
            fetch('/api/members')
                .then(res => res.json())
                .then(data => {
                    membersList = data || [];
                    if (cachedName && !membersList.some(m => m.name === cachedName)) {
                        isManualMode = true;
                    }
                    setMode(cachedIsFirstVisit);
                })
                .catch(err => {
                    console.error("Failed to load members:", err);
                    setMode(cachedIsFirstVisit);
                });
                
            document.addEventListener('click', (e) => {
                const container = document.querySelector('.input-with-icon');
                if (container && !container.contains(e.target)) {
                    const resultsEl = document.getElementById('searchResults');
                    if (resultsEl) resultsEl.style.display = 'none';
                }
            });
        };

        function updateNameUI() {
            const labelEl = document.getElementById('nameLabel');
            const inputEl = document.getElementById('nameInput');
            const toggleBtn = document.getElementById('toggleModeBtn');
            const iconEl = document.getElementById('searchModeIcon');
            const resultsEl = document.getElementById('searchResults');
            
            if (isFirstVisit || membersList.length === 0) {
                labelEl.textContent = 'Full Name';
                inputEl.placeholder = 'e.g. Jane Doe';
                toggleBtn.style.display = 'none';
                if (resultsEl) resultsEl.style.display = 'none';
            } else {
                toggleBtn.style.display = 'flex';
                if (isManualMode) {
                    labelEl.textContent = 'Full Name';
                    inputEl.placeholder = 'Type your full name manually...';
                    iconEl.innerHTML = '<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>';
                    toggleBtn.title = 'Switch to Directory Search';
                    if (resultsEl) resultsEl.style.display = 'none';
                } else {
                    labelEl.textContent = 'Search Name';
                    inputEl.placeholder = 'Type your name to search...';
                    iconEl.innerHTML = '<path d="M4 6h16M4 12h16M4 18h16"/>';
                    toggleBtn.title = 'Switch to Manual Entry';
                }
            }
        }

        function toggleManualMode(force) {
            if (typeof force === 'boolean') {
                isManualMode = force;
            } else {
                isManualMode = !isManualMode;
            }
            updateNameUI();
            setTimeout(() => document.getElementById('nameInput').focus(), 50);
        }

        function onNameInput() {
            const errEl = document.getElementById('errorBanner');
            if (errEl) errEl.style.display = 'none';
            const resultsEl = document.getElementById('searchResults');
            if (isFirstVisit || isManualMode || membersList.length === 0) {
                if (resultsEl) resultsEl.style.display = 'none';
                return;
            }
            const query = document.getElementById('nameInput').value.trim().toLowerCase();
            
            if (query.length === 0) {
                if (resultsEl) resultsEl.style.display = 'none';
                return;
            }
            
            const matches = membersList.filter(m => m.name.toLowerCase().includes(query));
            resultsEl.innerHTML = '';
            
            if (matches.length > 0) {
                matches.forEach(m => {
                    const item = document.createElement('div');
                    item.className = 'search-item';
                    const dept = m.department || m.dept || 'Congregation';
                    item.innerHTML = '<span>' + m.name + '</span><span class="dept-tag">' + dept + '</span>';
                    item.onclick = (e) => {
                        e.stopPropagation();
                        selectMember(m.name, dept);
                    };
                    resultsEl.appendChild(item);
                });
            } else {
                const noMatch = document.createElement('div');
                noMatch.className = 'search-item no-match';
                noMatch.innerHTML = '➕ Name not found? Click to enter manually...';
                noMatch.onclick = (e) => {
                    e.stopPropagation();
                    toggleManualMode(true);
                };
                resultsEl.appendChild(noMatch);
            }
            resultsEl.style.display = 'block';
        }
        
        function selectMember(name, dept) {
            document.getElementById('nameInput').value = name;
            if (dept && !isFirstVisit) {
                document.getElementById('departmentSelect').value = dept;
            }
            const resultsEl = document.getElementById('searchResults');
            if (resultsEl) resultsEl.style.display = 'none';
        }

        function setMode(firstVisit) {
            isFirstVisit = firstVisit;
            document.getElementById('btnMember').className = firstVisit ? 'toggle-btn' : 'toggle-btn active';
            document.getElementById('btnVisitor').className = firstVisit ? 'toggle-btn active' : 'toggle-btn';
            document.getElementById('deptGroup').style.display = firstVisit ? 'none' : 'block';
            document.getElementById('visitorFields').style.display = firstVisit ? 'block' : 'none';
            updateNameUI();
        }

        function submitCheckin() {
            const errEl = document.getElementById('errorBanner');
            if (errEl) errEl.style.display = 'none';
            const nameEl = document.getElementById('nameInput');
            const name = nameEl.value.trim();
            if (!name) {
                nameEl.style.borderColor = '#e53935';
                setTimeout(() => { nameEl.style.borderColor = '#eee'; }, 2000);
                return;
            }
            
            const dept = isFirstVisit ? 'First Visit' : document.getElementById('departmentSelect').value;
            const phone = isFirstVisit ? document.getElementById('phoneInput').value.trim() : '';
            const address = isFirstVisit ? document.getElementById('addressInput').value.trim() : '';
            
            if (isFirstVisit && !phone) {
                document.getElementById('phoneInput').style.borderColor = '#e53935';
                setTimeout(() => { document.getElementById('phoneInput').style.borderColor = '#eee'; }, 2000);
                return;
            }

            localStorage.setItem('vpnlbc_name', name);
            localStorage.setItem('vpnlbc_isFirstVisit', isFirstVisit);
            localStorage.setItem('vpnlbc_dept', dept);
            
            const btn = document.getElementById('submitBtn');
            btn.classList.add('loading');
            btn.textContent = 'Checking in...';
            
            const payload = { sessionId, memberName: name, isFirstVisit, department: dept, phone, address, email: address };
            fetch('/api/checkin', {
                method: 'POST',
                body: JSON.stringify(payload),
                headers: { 'Content-Type': 'application/json' }
            }).then(res => res.json()).then(data => {
                if (data.error) {
                    btn.classList.remove('loading');
                    btn.textContent = 'Check In Now';
                    if (errEl) {
                        errEl.textContent = '⚠️ ' + data.error;
                        errEl.style.display = 'block';
                    }
                    alert(data.error);
                    return;
                }
                document.getElementById('formCard').style.display = 'none';
                document.getElementById('successName').textContent = name;
                document.getElementById('successMessage').textContent = 'Welcome to $sessionName — your attendance has been recorded.';
                document.getElementById('successCard').style.display = 'block';
            }).catch(() => {
                btn.classList.remove('loading');
                btn.textContent = 'Check In Now';
                alert('Network error. Please try again.');
            });
        }
    </script>
</body>
</html>''';
  }

  static String _getExpiredHtml(String sessionName) {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Session Expired</title>
    <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet">
    <style>
        *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
        body {
            font-family: 'Inter', sans-serif;
            min-height: 100vh;
            background: linear-gradient(135deg, #0F3A7A 0%, #1a5fb4 50%, #0F3A7A 100%);
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 20px;
        }
        .wrapper { width: 100%; max-width: 440px; }
        .logo-area { text-align: center; margin-bottom: 24px; }
        .logo-icon {
            width: 80px; height: 80px;
            background: rgba(255,255,255,1);
            border-radius: 50%;
            display: inline-flex;
            align-items: center; justify-content: center;
            box-shadow: 0 8px 16px rgba(0,0,0,0.2);
            margin-bottom: 12px;
            overflow: hidden;
            border: 2px solid #D4AF37;
        }
        .logo-icon img {
            width: 100%;
            height: 100%;
            object-fit: cover;
        }
        .card {
            background: rgba(255,255,255,0.98);
            border-radius: 24px; padding: 40px 32px;
            box-shadow: 0 32px 64px rgba(0,0,0,0.25), 0 0 0 1px rgba(255,255,255,0.15);
            text-align: center;
            animation: popIn 0.4s cubic-bezier(0.175, 0.885, 0.32, 1.275) forwards;
        }
        @keyframes popIn { 0% { transform: scale(0.9); opacity: 0; } 100% { transform: scale(1); opacity: 1; } }
        .expired-icon {
            width: 80px; height: 80px;
            background: linear-gradient(135deg, #f44336, #d32f2f);
            border-radius: 50%;
            display: flex; align-items: center; justify-content: center;
            margin: 0 auto 24px; font-size: 36px;
            box-shadow: 0 8px 24px rgba(244,67,54,0.4);
            color: white;
        }
        .card-title { font-size: 24px; font-weight: 700; color: #0F3A7A; margin-bottom: 12px; }
        .card-sub { color: #555; font-size: 15px; line-height: 1.6; margin-bottom: 28px; }
        .session-name { font-weight: 700; color: #0F3A7A; }
        .info-badge {
            display: inline-block;
            background: #ffebee;
            color: #c62828;
            font-size: 12px;
            font-weight: 700;
            padding: 8px 20px;
            border-radius: 50px;
            text-transform: uppercase;
            letter-spacing: 0.8px;
            border: 1px solid #ffcdd2;
        }
    </style>
</head>
<body>
    <div class="wrapper">
        <div class="logo-area">
            <div class="logo-icon">
                <img src="/assets/logo" alt="Church Logo">
            </div>
        </div>
        <div class="card">
            <div class="expired-icon">✕</div>
            <h2 class="card-title">Session Expired</h2>
            <p class="card-sub">This service session (<span class="session-name">$sessionName</span>) has already been ended by the administrator. This QR code/check-in link is no longer active.</p>
            <div class="info-badge">Access Expired</div>
        </div>
    </div>
</body>
</html>''';
  }
}
