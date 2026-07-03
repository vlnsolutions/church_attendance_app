import 'package:go_router/go_router.dart';
import 'package:church_attendance_app/features/dashboard/presentation/admin_dashboard_screen.dart';

class AppRouter {
  static final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: 'dashboard',
        builder: (context, state) => const AdminDashboardScreen(),
      ),
    ],
  );
}
