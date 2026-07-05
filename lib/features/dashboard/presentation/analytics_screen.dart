import 'package:flutter/material.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'package:sqflite/sqflite.dart';
import 'dart:math' as math;

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  bool _isLoading = true;
  int _totalCheckIns = 0;
  int _totalMembers = 0;
  int _totalVisitors = 0;
  double _avgHeadcount = 0.0;

  List<Map<String, dynamic>> _sessionHistory = [];
  List<Map<String, dynamic>> _deptEngagement = [];

  @override
  void initState() {
    super.initState();
    _loadAnalyticsData();
  }

  Future<void> _loadAnalyticsData() async {
    try {
      final db = await LocalDbService.instance.database;

      // 1. Fetch total check-ins
      final totalCheckInsRes = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM attendance'),
      ) ?? 0;

      // 2. Fetch total members
      final totalMembersRes = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM members'),
      ) ?? 0;

      // 3. Fetch total visitors
      final totalVisitorsRes = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM visitors'),
      ) ?? 0;

      // 4. Fetch session history
      final history = await LocalDbService.instance.getSessionHistory();
      
      // Calculate average headcount
      double average = 0.0;
      if (history.isNotEmpty) {
        final totalSum = history.map((s) => s['totalHeadcount'] as int).reduce((a, b) => a + b);
        average = totalSum / history.length;
      }

      // 5. Fetch department engagement distribution
      final deptDistribution = await LocalDbService.instance.getDepartmentEngagement();

      setState(() {
        _totalCheckIns = totalCheckInsRes;
        _totalMembers = totalMembersRes;
        _totalVisitors = totalVisitorsRes;
        _avgHeadcount = average;
        _sessionHistory = history.reversed.toList(); // Chronological order
        _deptEngagement = deptDistribution;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Failed to load analytics data: $e');
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Scaffold(
      backgroundColor: isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      appBar: AppBar(
        title: const Text('Visual Analytics & Trends'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // --- KPI Section ---
                  LayoutBuilder(builder: (context, constraints) {
                    final cardWidth = (constraints.maxWidth - 48) / (constraints.maxWidth > 800 ? 4 : 2);
                    return Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _buildKpiCard('Total Check-ins', _totalCheckIns.toString(), Icons.check_circle_rounded, AppColors.primary, cardWidth, isDark),
                        _buildKpiCard('Registered Members', _totalMembers.toString(), Icons.people_rounded, AppColors.success, cardWidth, isDark),
                        _buildKpiCard('First-time Visitors', _totalVisitors.toString(), Icons.volunteer_activism_rounded, AppColors.warning, cardWidth, isDark),
                        _buildKpiCard('Avg. Headcount', _avgHeadcount.toStringAsFixed(1), Icons.insert_chart_outlined_rounded, AppColors.accent, cardWidth, isDark),
                      ],
                    );
                  }),
                  const SizedBox(height: 24),

                  // --- Charts Row ---
                  LayoutBuilder(builder: (context, constraints) {
                    final isWide = constraints.maxWidth > 900;
                    final trendChart = _buildTrendChartCard(isDark);
                    final deptChart = _buildDeptBreakdownCard(isDark);

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: trendChart),
                          const SizedBox(width: 20),
                          Expanded(flex: 2, child: deptChart),
                        ],
                      );
                    } else {
                      return Column(
                        children: [
                          trendChart,
                          const SizedBox(height: 20),
                          deptChart,
                        ],
                      );
                    }
                  }),
                ],
              ),
            ),
    );
  }

  Widget _buildKpiCard(String label, String value, IconData icon, Color color, double width, bool isDark) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildTrendChartCard(bool isDark) {
    // Take last 8 sessions for cleaner display
    final displayedHistory = _sessionHistory.length > 8
        ? _sessionHistory.sublist(_sessionHistory.length - 8)
        : _sessionHistory;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Attendance Trends',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Headcount comparison of recent services',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 36),
          displayedHistory.isEmpty
              ? const SizedBox(
                  height: 260,
                  child: Center(
                    child: Text('No historical session records found to display.', style: TextStyle(color: Colors.grey)),
                  ),
                )
              : SizedBox(
                  height: 260,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: BarChartPainter(
                      data: displayedHistory,
                      isDark: isDark,
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildDeptBreakdownCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Department Engagement',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Check-in distribution by ministry/department',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 28),
          _deptEngagement.isEmpty
              ? const SizedBox(
                  height: 200,
                  child: Center(
                    child: Text('No department listings checked in yet.', style: TextStyle(color: Colors.grey)),
                  ),
                )
              : Column(
                  children: [
                    SizedBox(
                      height: 180,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: DonutChartPainter(
                          data: _deptEngagement,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // Legend list
                    ..._deptEngagement.take(4).map((item) {
                      final name = item['department'] ?? 'Congregation';
                      final count = item['count'] as int;
                      final total = _deptEngagement.map((d) => d['count'] as int).reduce((a, b) => a + b);
                      final percentage = total > 0 ? (count / total) * 100 : 0.0;
                      final idx = _deptEngagement.indexOf(item);
                      final color = _getPaletteColor(idx);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: isDark ? Colors.white70 : Colors.black87,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '$count (${percentage.toStringAsFixed(1)}%)',
                              style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
        ],
      ),
    );
  }

  static Color _getPaletteColor(int index) {
    const colors = [
      AppColors.primary,
      AppColors.success,
      AppColors.warning,
      AppColors.info,
      Colors.indigo,
      Colors.teal,
      Colors.purple,
    ];
    return colors[index % colors.length];
  }
}

// --- Custom Bar Chart Painter ---
class BarChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> data;
  final bool isDark;

  BarChartPainter({required this.data, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final paintBar = Paint()..style = PaintingStyle.fill;
    final paintGrid = Paint()
      ..color = isDark ? Colors.white10 : Colors.grey.shade200
      ..strokeWidth = 1.0;

    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    final maxVal = data.map((d) => d['totalHeadcount'] as int).reduce((a, b) => a > b ? a : b);
    final ceiling = maxVal == 0 ? 10.0 : ((maxVal / 10).ceil() * 10).toDouble();

    // Draw grid horizontal lines
    final gridCount = 4;
    for (int i = 0; i <= gridCount; i++) {
      final y = size.height - (i * (size.height - 40) / gridCount) - 20;
      canvas.drawLine(Offset(30, y), Offset(size.width, y), paintGrid);

      // Y-axis values
      final gridVal = (ceiling * i / gridCount).round();
      textPainter.text = TextSpan(
        text: gridVal.toString(),
        style: const TextStyle(color: Colors.grey, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(0, y - textPainter.height / 2));
    }

    final chartWidth = size.width - 40;
    final barSpacing = chartWidth / data.length;
    final barWidth = barSpacing * 0.45;

    for (int i = 0; i < data.length; i++) {
      final item = data[i];
      final count = (item['totalHeadcount'] as int).toDouble();
      final sessionName = item['sessionName'] as String? ?? 'Service';
      
      // Simplify labels (Divine Service -> Divine, Bible Studies -> Bible)
      String cleanLabel = sessionName.split(' (').first;
      cleanLabel = cleanLabel.split(' ').first;

      final x = 35 + (i * barSpacing) + (barSpacing - barWidth) / 2;
      final yHeight = count > 0 ? (count / ceiling) * (size.height - 40) : 0.0;
      final y = size.height - yHeight - 20;

      // Draw Bar with Gradient
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, y, barWidth, yHeight),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );

      final grad = LinearGradient(
        colors: [AppColors.primary, AppColors.primaryLight],
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
      );
      paintBar.shader = grad.createShader(Rect.fromLTWH(x, y, barWidth, yHeight));
      canvas.drawRRect(rect, paintBar);

      // Top value text
      textPainter.text = TextSpan(
        text: count.round().toString(),
        style: TextStyle(
          color: isDark ? Colors.white70 : AppColors.primary,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(x + barWidth / 2 - textPainter.width / 2, y - textPainter.height - 4),
      );

      // Bottom label text
      textPainter.text = TextSpan(
        text: cleanLabel,
        style: const TextStyle(color: Colors.grey, fontSize: 9),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(x + barWidth / 2 - textPainter.width / 2, size.height - 15),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// --- Custom Donut Chart Painter ---
class DonutChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> data;

  DonutChartPainter({required this.data});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    final total = data.map((d) => d['count'] as int).reduce((a, b) => a + b);
    if (total == 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final strokeWidth = radius * 0.35;

    final paintArc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    double startAngle = -math.pi / 2;

    for (int i = 0; i < data.length; i++) {
      final item = data[i];
      final count = item['count'] as int;
      final sweepAngle = (count / total) * 2 * math.pi;

      paintArc.color = _AnalyticsScreenState._getPaletteColor(i);
      
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - strokeWidth / 2),
        startAngle,
        sweepAngle,
        false,
        paintArc,
      );

      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
