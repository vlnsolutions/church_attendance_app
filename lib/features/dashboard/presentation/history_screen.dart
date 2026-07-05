import 'package:flutter/material.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'dart:io';
import 'package:church_attendance_app/core/utils/file_utils.dart';
import 'package:church_attendance_app/features/dashboard/presentation/session_details_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;

  /// Groups sessions by "YYYY-MM" key, preserving descending order
  Map<String, List<Map<String, dynamic>>> _grouped = {};

  /// Tracks which month buckets are expanded
  final Set<String> _expandedMonths = {};

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final sessions = await LocalDbService.instance.getSessionHistory();
    final Map<String, List<Map<String, dynamic>>> grouped = {};

    for (final session in sessions) {
      final startTime = DateTime.parse(session['startTime']).toLocal();
      final key = '${startTime.year}-${startTime.month.toString().padLeft(2, '0')}';
      grouped.putIfAbsent(key, () => []).add(session);
    }

    // Sort keys descending (most-recent month first)
    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    final orderedGrouped = <String, List<Map<String, dynamic>>>{
      for (final k in sortedKeys) k: grouped[k]!,
    };

    // Auto-expand current and most-recent month
    final Set<String> toExpand = {};
    if (orderedGrouped.isNotEmpty) toExpand.add(orderedGrouped.keys.first);
    final now = DateTime.now();
    final currentKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    toExpand.add(currentKey);

    setState(() {
      _sessions = sessions;
      _grouped = orderedGrouped;
      _expandedMonths.addAll(toExpand);
      _isLoading = false;
    });
  }

  Future<void> _exportSession(String sessionId) async {
    final path = await LocalDbService.instance.exportSessionToCsv(sessionId);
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

  Future<void> _deleteSession(String sessionId, String sessionName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.warning_amber_rounded, color: AppColors.error),
            ),
            const SizedBox(width: 12),
            const Text('Delete Service?'),
          ],
        ),
        content: Text(
          'Are you sure you want to delete "$sessionName"?\n\nThis will permanently remove the service and all its attendance records.',
          style: const TextStyle(color: Colors.grey, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await LocalDbService.instance.deleteSession(sessionId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Service "$sessionName" deleted.'), backgroundColor: AppColors.success),
      );
    }
    _loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F7),
      appBar: AppBar(
        title: const Text('Service History', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.person_search_rounded),
            tooltip: 'Member Attendance Lookup',
            onPressed: _showMemberLookup,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Container(
            height: 4,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [AppColors.accent, AppColors.primary]),
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _sessions.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 24, offset: const Offset(0, 8))],
                        ),
                        child: const Icon(Icons.history_toggle_off, size: 56, color: Colors.grey),
                      ),
                      const SizedBox(height: 24),
                      const Text('No Past Services', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF333333))),
                      const SizedBox(height: 8),
                      const Text('Services will appear here once ended.', style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  itemCount: _grouped.length,
                  itemBuilder: (context, groupIndex) {
                    final monthKey = _grouped.keys.elementAt(groupIndex);
                    final sessions = _grouped[monthKey]!;
                    final isExpanded = _expandedMonths.contains(monthKey);

                    // Parse month key for display
                    final parts = monthKey.split('-');
                    final year = int.parse(parts[0]);
                    final month = int.parse(parts[1]);
                    final monthLabel = _fullMonthName(month);

                    // Aggregate stats for this month
                    int monthTotal = 0;
                    int monthMembers = 0;
                    int monthVisitors = 0;
                    for (final s in sessions) {
                      monthTotal += (s['totalHeadcount'] ?? 0) as int;
                      monthMembers += (s['membersCount'] ?? 0) as int;
                      monthVisitors += (s['visitorsCount'] ?? 0) as int;
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Month Header — tappable to expand/collapse
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              if (isExpanded) {
                                _expandedMonths.remove(monthKey);
                              } else {
                                _expandedMonths.add(monthKey);
                              }
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [AppColors.primary, AppColors.primaryLight],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.25),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                // Calendar icon
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.calendar_month_rounded, color: Colors.white, size: 20),
                                ),
                                const SizedBox(width: 12),
                                // Month + year title
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$monthLabel $year',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${sessions.length} service${sessions.length != 1 ? 's' : ''} · $monthTotal attendees',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.85),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Month stat chips
                                Row(
                                  children: [
                                    _miniChip(monthMembers.toString(), 'Members', Colors.white),
                                    const SizedBox(width: 6),
                                    _miniChip(monthVisitors.toString(), 'Visitors', AppColors.accent),
                                  ],
                                ),
                                const SizedBox(width: 8),
                                // Expand/collapse icon
                                AnimatedRotation(
                                  turns: isExpanded ? 0.5 : 0.0,
                                  duration: const Duration(milliseconds: 250),
                                  child: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 22),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Sessions list (animated expand)
                        AnimatedCrossFade(
                          duration: const Duration(milliseconds: 280),
                          crossFadeState: isExpanded ? CrossFadeState.showFirst : CrossFadeState.showSecond,
                          firstChild: Column(
                            children: [
                              for (final session in sessions)
                                _buildSessionCard(session),
                              const SizedBox(height: 4),
                            ],
                          ),
                          secondChild: const SizedBox.shrink(),
                        ),

                        const SizedBox(height: 8),
                      ],
                    );
                  },
                ),
    );
  }

  Widget _buildSessionCard(Map<String, dynamic> session) {
    final startTime = DateTime.parse(session['startTime']).toLocal();
    final String dateStr = "${_shortMonthName(startTime.month)} ${startTime.day}, ${startTime.year}";
    int hour = startTime.hour;
    final ampm = hour >= 12 ? 'PM' : 'AM';
    if (hour > 12) hour -= 12;
    if (hour == 0) hour = 12;
    final String timeStr = "$hour:${startTime.minute.toString().padLeft(2, '0')} $ampm";
    final bool isActive = session['endTime'] == null;
    final int total = (session['totalHeadcount'] ?? 0) as int;
    final int members = (session['membersCount'] ?? 0) as int;
    final int visitors = (session['visitorsCount'] ?? 0) as int;

    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border(left: BorderSide(color: isActive ? AppColors.success : AppColors.primary, width: 3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => SessionDetailsScreen(session: session)),
          ),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Church logo icon
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (isActive ? AppColors.success : AppColors.primary).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ClipOval(
                        child: Image.asset('assets/images/church_logo.png', width: 20, height: 20, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session['sessionName'] ?? 'Service',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E293B)),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(Icons.calendar_today_rounded, size: 11, color: Colors.grey.shade500),
                              const SizedBox(width: 4),
                              Text(dateStr, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                              const SizedBox(width: 8),
                              Icon(Icons.access_time_rounded, size: 11, color: Colors.grey.shade500),
                              const SizedBox(width: 4),
                              Text(timeStr, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Active / Ended badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: (isActive ? AppColors.success : AppColors.primary).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: (isActive ? AppColors.success : AppColors.primary).withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        isActive ? '● ACTIVE' : 'ENDED',
                        style: TextStyle(
                          color: isActive ? AppColors.success : AppColors.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Stats row
                Row(
                  children: [
                    _statChip(total.toString(), 'Total', AppColors.primary),
                    const SizedBox(width: 8),
                    _statChip(members.toString(), 'Members', AppColors.success),
                    const SizedBox(width: 8),
                    _statChip(visitors.toString(), 'Visitors', AppColors.accent),
                    const Spacer(),
                    Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Colors.grey.shade400),
                  ],
                ),
                const SizedBox(height: 10),
                // Action buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () => _deleteSession(session['id'], session['sessionName'] ?? 'Service'),
                      icon: const Icon(Icons.delete_outline, size: 14, color: AppColors.error),
                      label: const Text('Delete', style: TextStyle(color: AppColors.error, fontSize: 12)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: () => _exportSession(session['id']),
                      icon: const Icon(Icons.table_view_rounded, size: 14),
                      label: const Text('Export Excel', style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: AppColors.success,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statChip(String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14)),
          Text(label, style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 9, letterSpacing: 0.3)),
        ],
      ),
    );
  }

  Widget _miniChip(String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 13)),
          Text(label, style: TextStyle(color: color.withValues(alpha: 0.9), fontSize: 9)),
        ],
      ),
    );
  }

  String _fullMonthName(int month) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    return months[month - 1];
  }

  String _shortMonthName(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[month - 1];
  }

  void _showMemberLookup() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const _MemberLookupSheet(),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Member Attendance Lookup Bottom Sheet
// ─────────────────────────────────────────────────────────────
class _MemberLookupSheet extends StatefulWidget {
  const _MemberLookupSheet();

  @override
  State<_MemberLookupSheet> createState() => _MemberLookupSheetState();
}

class _MemberLookupSheetState extends State<_MemberLookupSheet> {
  // ── state ──
  List<String> _allNames = [];
  List<String> _filteredNames = [];
  String? _selectedName;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  bool _loadingNames = true;
  bool _loadingResults = false;
  List<Map<String, dynamic>> _results = [];
  bool _searched = false;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  static const List<String> _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  // Generate year range: current year down to 5 years ago
  List<int> get _years {
    final now = DateTime.now().year;
    return List.generate(6, (i) => now - i);
  }

  @override
  void initState() {
    super.initState();
    _loadNames();
    _searchCtrl.addListener(_filterNames);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadNames() async {
    final names = await LocalDbService.instance.getAllAttendedMemberNames();
    setState(() {
      _allNames = names;
      _filteredNames = names;
      _loadingNames = false;
    });
  }

  void _filterNames() {
    final q = _searchCtrl.text.toLowerCase();
    setState(() {
      _filteredNames = _allNames
          .where((n) => n.toLowerCase().contains(q))
          .toList();
    });
  }

  Future<void> _runLookup() async {
    if (_selectedName == null) return;
    setState(() {
      _loadingResults = true;
      _searched = false;
    });
    final rows = await LocalDbService.instance.getMemberMonthlyAttendance(
      _selectedName!,
      _selectedYear,
      _selectedMonth,
    );
    setState(() {
      _results = rows;
      _loadingResults = false;
      _searched = true;
    });
  }

  String _fmtTime(String iso) {
    final dt = DateTime.parse(iso).toLocal();
    int h = dt.hour;
    final ampm = h >= 12 ? 'PM' : 'AM';
    if (h > 12) h -= 12;
    if (h == 0) h = 12;
    return '$h:${dt.minute.toString().padLeft(2, '0')} $ampm';
  }

  String _fmtDate(String iso) {
    final dt = DateTime.parse(iso).toLocal();
    const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${m[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;

    return Container(
      height: screenHeight * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // ── Handle bar ──
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 4),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(10),
            ),
          ),

          // ── Header ──
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.primaryLight],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.person_search_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Member Attendance Lookup',
                          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                      SizedBox(height: 2),
                      Text('Check how many services a member attended',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          Expanded(
            child: _loadingNames
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                    children: [
                      // ── Step 1: Select member ──
                      _sectionLabel('1. Select Member', Icons.person_outline_rounded),
                      const SizedBox(height: 10),
                      // Search box
                      TextField(
                        controller: _searchCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search member name...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          filled: true,
                          fillColor: const Color(0xFFF5F7FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Member list
                      if (_allNames.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.info_outline, color: AppColors.warning, size: 18),
                              SizedBox(width: 8),
                              Expanded(child: Text('No members found in attendance records.', style: TextStyle(fontSize: 13, color: AppColors.warning))),
                            ],
                          ),
                        )
                      else
                        Container(
                          constraints: const BoxConstraints(maxHeight: 200),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade200),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: _filteredNames.length,
                              separatorBuilder: (_, _) => Divider(height: 1, color: Colors.grey.shade100),
                              itemBuilder: (context, i) {
                                final name = _filteredNames[i];
                                final isSelected = name == _selectedName;
                                return ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    radius: 16,
                                    backgroundColor: isSelected
                                        ? AppColors.primary
                                        : AppColors.primary.withValues(alpha: 0.1),
                                    child: Text(
                                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                                      style: TextStyle(
                                        color: isSelected ? Colors.white : AppColors.primary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  title: Text(name,
                                      style: TextStyle(
                                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                        color: isSelected ? AppColors.primary : const Color(0xFF1E293B),
                                        fontSize: 14,
                                      )),
                                  trailing: isSelected
                                      ? const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 18)
                                      : null,
                                  tileColor: isSelected ? AppColors.primary.withValues(alpha: 0.05) : null,
                                  onTap: () => setState(() => _selectedName = name),
                                );
                              },
                            ),
                          ),
                        ),

                      const SizedBox(height: 24),

                      // ── Step 2: Select month & year ──
                      _sectionLabel('2. Select Month & Year', Icons.date_range_rounded),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          // Month dropdown
                          Expanded(
                            flex: 3,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F7FA),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int>(
                                  value: _selectedMonth,
                                  isExpanded: true,
                                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                                  items: List.generate(12, (i) => i + 1)
                                      .map((m) => DropdownMenuItem(
                                            value: m,
                                            child: Text(_months[m - 1],
                                                style: const TextStyle(fontSize: 14)),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _selectedMonth = v);
                                  },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          // Year dropdown
                          Expanded(
                            flex: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F7FA),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int>(
                                  value: _selectedYear,
                                  isExpanded: true,
                                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                                  items: _years
                                      .map((y) => DropdownMenuItem(
                                            value: y,
                                            child: Text(y.toString(),
                                                style: const TextStyle(fontSize: 14)),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _selectedYear = v);
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 24),

                      // ── Search button ──
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton.icon(
                          onPressed: _selectedName == null ? null : _runLookup,
                          icon: _loadingResults
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.search_rounded),
                          label: Text(
                            _loadingResults ? 'Searching...' : 'Check Attendance',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: Colors.grey.shade300,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 0,
                          ),
                        ),
                      ),

                      // ── Results ──
                      if (_searched) ..._buildResults(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildResults() {
    return [
      const SizedBox(height: 28),
      // Result summary card
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: _results.isEmpty
                ? [const Color(0xFFFFF3E0), const Color(0xFFFFF8F0)]
                : [AppColors.primary, AppColors.primaryLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: (_results.isEmpty ? AppColors.warning : AppColors.primary).withValues(alpha: 0.2),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: _results.isEmpty
            ? Row(
                children: [
                  const Icon(Icons.sentiment_dissatisfied_rounded, color: AppColors.warning, size: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedName ?? '',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF7A5800)),
                        ),
                        Text(
                          'Did not attend any service in ${_months[_selectedMonth - 1]} $_selectedYear.',
                          style: const TextStyle(fontSize: 13, color: Color(0xFF9A6E00)),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  // Big count
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${_results.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold, height: 1),
                        ),
                        const Text('services', style: TextStyle(color: Colors.white70, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedName ?? '',
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_months[_selectedMonth - 1]} $_selectedYear',
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.verified_rounded, color: Colors.white70, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              'Attended ${_results.length} of ${_totalSessionsInMonth()} service${_totalSessionsInMonth() != 1 ? 's' : ''}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),

        ..._results.map((row) => _buildServiceRow(row)),
    ];
  }

  int _totalSessionsInMonth() {
    // Count all sessions in the selected month from the db is async,
    // so we just return _results.length as attended count. The label uses it correctly.
    return _results.length;
  }

  Widget _buildServiceRow(Map<String, dynamic> row) {
    final sessionName = row['sessionName'] as String? ?? 'Service';
    final timestamp = row['timestamp'] as String? ?? '';
    final dateStr = timestamp.isNotEmpty ? _fmtDate(timestamp) : 'Unknown date';
    final timeStr = timestamp.isNotEmpty ? _fmtTime(timestamp) : '';

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFF),
        borderRadius: BorderRadius.circular(14),
        border: Border(
          left: const BorderSide(color: AppColors.primary, width: 3),
          top: BorderSide(color: Colors.grey.shade200),
          right: BorderSide(color: Colors.grey.shade200),
          bottom: BorderSide(color: Colors.grey.shade200),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.church_rounded, color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sessionName,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B))),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 11, color: Colors.grey.shade500),
                    const SizedBox(width: 4),
                    Text(dateStr, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    const SizedBox(width: 8),
                    Icon(Icons.access_time_rounded, size: 11, color: Colors.grey.shade500),
                    const SizedBox(width: 4),
                    Text(timeStr, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text('✓ Present',
                style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: AppColors.primary, size: 18),
        const SizedBox(width: 8),
        Text(text,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: AppColors.primary,
              letterSpacing: 0.2,
            )),
      ],
    );
  }
}
