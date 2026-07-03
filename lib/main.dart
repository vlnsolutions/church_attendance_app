import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:church_attendance_app/core/routes/app_router.dart';
import 'package:church_attendance_app/core/theme/app_theme.dart';
import 'package:church_attendance_app/core/services/web_server_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Start the local web server to host the check-in portal
  await LocalWebServerService.startServer();

  runApp(
    const ProviderScope(
      child: ChurchAttendanceApp(),
    ),
  );
}

class ChurchAttendanceApp extends StatelessWidget {
  const ChurchAttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'VPNLBC Attendance',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      routerConfig: AppRouter.router,
    );
  }
}
