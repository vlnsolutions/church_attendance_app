import 'dart:io';
import 'package:flutter/material.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'package:church_attendance_app/core/utils/file_utils.dart';

class SessionDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> session;

  const SessionDetailsScreen({super.key, required this.session});

  @override
  State<SessionDetailsScreen> createState() => _SessionDetailsScreenState();
}

class _SessionDetailsScreenState extends State<SessionDetailsScreen> {
  List<Map<String, dynamic>> _attendees = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAttendance();
  }

  Future<void> _loadAttendance() async {
    final attendees = await LocalDbService.instance.getAttendanceForSession(widget.session['id']);
    if (mounted) {
      setState(() {
        _attendees = attendees;
        _isLoading = false;
      });
    }
  }

  Future<void> _exportToExcel() async {
    final path = await LocalDbService.instance.exportSessionToCsv(widget.session['id']);
    if (!mounted) return;

    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported Excel Sheet to: $path'),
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
        const SnackBar(content: Text('Failed to export Excel Sheet.'), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionName = widget.session['sessionName'] ?? 'Service';
    final startTime = DateTime.parse(widget.session['startTime']).toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dateStr = "${months[startTime.month - 1]} ${startTime.day}, ${startTime.year}";
    final total = widget.session['totalHeadcount'] ?? 0;
    final members = widget.session['membersCount'] ?? 0;
    final visitors = widget.session['visitorsCount'] ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F7),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 200,
            pinned: true,
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                icon: const Icon(Icons.table_view_rounded),
                tooltip: 'Export to Excel Sheet',
                onPressed: _exportToExcel,
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                sessionName,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primaryDark, AppColors.primaryLight],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 40),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: ClipOval(
                        child: Image.asset('assets/images/church_logo.png', width: 40, height: 40, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(dateStr, style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13)),
                  ],
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Stats Cards Row
                  Row(
                    children: [
                      Expanded(child: _statCard(total.toString(), 'Total', AppColors.primary, Icons.people_outline_rounded)),
                      const SizedBox(width: 12),
                      Expanded(child: _statCard(members.toString(), 'Members', AppColors.success, Icons.verified_user_outlined)),
                      const SizedBox(width: 12),
                      Expanded(child: _statCard(visitors.toString(), 'Visitors', AppColors.accent, Icons.person_add_outlined)),
                    ],
                  ),
                  const SizedBox(height: 28),

                  // Attendees Header
                  Row(
                    children: [
                      Container(
                        width: 4, height: 20,
                        decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
                      ),
                      const SizedBox(width: 10),
                      const Text('Attendees', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text('$total', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),

          // Attendee List
          _isLoading
              ? const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
              : _attendees.isEmpty
                  ? const SliverFillRemaining(
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.people_outline, size: 48, color: Colors.grey),
                            SizedBox(height: 12),
                            Text('No attendance records found.', style: TextStyle(color: Colors.grey)),
                          ],
                        ),
                      ),
                    )
                  : SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final attendee = _attendees[index];
                            final isFirstVisit = attendee['isFirstVisit'] == 1;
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

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                leading: CircleAvatar(
                                  radius: 22,
                                  backgroundColor: isFirstVisit ? AppColors.accent : AppColors.primary,
                                  child: Text(
                                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                                  ),
                                ),
                                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: [
                                      if (isFirstVisit)
                                        Container(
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
                                        Text(dept, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                                      Text(
                                        ' · $timeFormatted',
                                        style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                                      ),
                                    ],
                                  ),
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
                            );
                          },
                          childCount: _attendees.length,
                        ),
                      ),
                    ),
        ],
      ),
    );
  }

  Widget _statCard(String value, String label, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.1),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade500, letterSpacing: 0.3)),
        ],
      ),
    );
  }
}
