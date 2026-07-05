import 'dart:io';
import 'package:flutter/material.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:church_attendance_app/core/services/local_db_service.dart';
import 'package:church_attendance_app/core/services/sync_service.dart';
import 'package:church_attendance_app/core/utils/file_utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:csv/csv.dart';
import 'package:url_launcher/url_launcher.dart';

class MemberListScreen extends StatefulWidget {
  const MemberListScreen({super.key});

  @override
  State<MemberListScreen> createState() => _MemberListScreenState();
}

class _MemberListScreenState extends State<MemberListScreen> {
  bool _showVisitors = false;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _visitors = [];
  List<Map<String, dynamic>> _filteredList = [];
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
    _searchController.addListener(_filterResults);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final members = await LocalDbService.instance.getMembers();
    final visitors = await LocalDbService.instance.getVisitors();
    setState(() {
      _members = members;
      _visitors = visitors;
      _isLoading = false;
      _filterResults();
    });
  }

  void _filterResults() {
    final query = _searchController.text.toLowerCase();
    final sourceList = _showVisitors ? _visitors : _members;
    
    setState(() {
      _filteredList = sourceList.where((item) {
        final name = (item['name'] as String? ?? '').toLowerCase();
        final extra = _showVisitors 
            ? (item['phone'] as String? ?? '').toLowerCase() 
            : (item['department'] as String? ?? '').toLowerCase();
        return name.contains(query) || extra.contains(query);
      }).toList();
    });
  }

  Future<void> _exportDirectoryToExcel() async {
    final path = await LocalDbService.instance.exportMembersDirectoryToCsv();
    if (!mounted) return;

    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported Directory to Excel Sheet: $path'),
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
        const SnackBar(content: Text('Failed to export directory.'), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _importFromCsv() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        dialogTitle: 'Select CSV File containing Members',
      );

      if (result == null || result.files.single.path == null) return;
      final file = File(result.files.single.path!);
      final csvString = await file.readAsString();
      
      final rows = csv.decode(csvString);

      if (rows.isEmpty) {
        throw Exception('The CSV file is empty.');
      }

      // Check if header exists and identify column indexes
      final firstRow = rows.first.map((e) => e.toString().toLowerCase().trim()).toList();
      int nameIdx = firstRow.indexOf('name');
      int deptIdx = firstRow.indexOf('department');

      // Fallbacks if columns are not named exactly 'name' or 'department'
      if (nameIdx == -1) {
        nameIdx = firstRow.indexWhere((col) => col.contains('name') || col.contains('member'));
        if (nameIdx == -1) nameIdx = 0;
      }
      if (deptIdx == -1) {
        deptIdx = firstRow.indexWhere((col) => col.contains('dept') || col.contains('ministry') || col.contains('category'));
      }

      int importCount = 0;
      bool hasHeader = firstRow.contains('name') || firstRow.contains('department') || firstRow.contains('member name') || firstRow.contains('ministry');
      int startRow = hasHeader ? 1 : 0;

      for (int i = startRow; i < rows.length; i++) {
        final row = rows[i];
        if (row.length <= nameIdx) continue;
        final name = row[nameIdx].toString().trim();
        if (name.isEmpty) continue;

        String department = 'Congregation';
        if (deptIdx != -1 && row.length > deptIdx) {
          final deptVal = row[deptIdx].toString().trim();
          if (deptVal.isNotEmpty) {
            department = deptVal;
          }
        }

        await LocalDbService.instance.addMember(name, department);
        importCount++;
      }

      await _loadData();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully imported $importCount members!'),
            backgroundColor: AppColors.success,
          ),
        );
      }

      SyncService.instance.performSync();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to import CSV: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        title: Text(_showVisitors ? 'First-Time Visitors' : 'Member Directory'),
        actions: [
          if (!_showVisitors)
            IconButton(
              icon: const Icon(Icons.publish_rounded),
              onPressed: _importFromCsv,
              tooltip: 'Import Directory from CSV',
            ),
          IconButton(
            icon: const Icon(Icons.table_view_rounded),
            onPressed: _exportDirectoryToExcel,
            tooltip: 'Export Directory to Excel',
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: _showAddMemberDialog,
            tooltip: 'Add Member',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
            tooltip: 'Refresh list',
          ),
        ],
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: _showVisitors ? 'Search visitors by name or phone...' : 'Search members by name or department...',
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => _searchController.clear(),
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          
          // Table Header Bar
          if (!_isLoading && _filteredList.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: _showVisitors ? AppColors.accent.withValues(alpha: 0.1) : AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _showVisitors ? AppColors.accent.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 55,
                    child: Text('ID', style: TextStyle(fontWeight: FontWeight.bold, color: _showVisitors ? AppColors.accent : AppColors.primary, fontSize: 12)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: Text(_showVisitors ? 'VISITOR NAME' : 'MEMBER NAME', style: TextStyle(fontWeight: FontWeight.bold, color: _showVisitors ? AppColors.accent : AppColors.primary, fontSize: 12)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Text(_showVisitors ? 'CONTACT INFO' : 'DEPARTMENT', style: TextStyle(fontWeight: FontWeight.bold, color: _showVisitors ? AppColors.accent : AppColors.primary, fontSize: 12)),
                  ),
                  SizedBox(
                    width: 75,
                    child: Text('ACTIONS', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, color: _showVisitors ? AppColors.accent : AppColors.primary, fontSize: 12)),
                  ),
                ],
              ),
            ),
          
          // List View
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredList.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _showVisitors ? Icons.people_outline : Icons.badge_outlined,
                              size: 64,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _showVisitors ? 'No visitors found' : 'No members found',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _searchController.text.isNotEmpty
                                  ? 'Try refining your search query'
                                  : (_showVisitors ? 'New visitors will appear here once registered.' : 'Checked-in members will be auto-saved here.'),
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _filteredList.length,
                        itemBuilder: (context, index) {
                          final item = _filteredList[index];
                          
                          if (_showVisitors) {
                            return _buildVisitorTile(item, index);
                          } else {
                            return _buildMemberTile(item, index);
                          }
                        },
                      ),
          ),
          
          // Footer Toggle Button Area
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: () {
                    setState(() {
                      _showVisitors = !_showVisitors;
                      _searchController.clear();
                      _filterResults();
                    });
                  },
                  icon: Icon(_showVisitors ? Icons.contacts : Icons.people),
                  label: Text(
                    _showVisitors ? 'View Members' : 'View Visitors',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _showVisitors ? AppColors.primary : AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberTile(Map<String, dynamic> member, int index) {
    final id = member['id'] as int;
    final name = member['name'] as String? ?? 'Unknown Member';
    final dept = member['department'] as String? ?? 'General Congregation';
    final formattedId = "#${id.toString().padLeft(3, '0')}";
    final isEven = index % 2 == 0;
    
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isEven ? Colors.white : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => _handleMemberTap(name, dept),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                // Column 1: Member ID
                SizedBox(
                  width: 55,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      formattedId,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                
                // Column 2: Member Name
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: AppColors.primary.withValues(alpha: 0.15),
                        foregroundColor: AppColors.primary,
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF1E293B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                
                // Column 3: Department
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Icon(Icons.business_center_outlined, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          dept,
                          style: TextStyle(color: Colors.grey.shade700, fontSize: 12, fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                
                // Column 4: Actions
                SizedBox(
                  width: 75,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, color: AppColors.primary, size: 18),
                        onPressed: () => _showEditMemberDialog(member),
                        tooltip: 'Edit Member',
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        splashRadius: 18,
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 18),
                        onPressed: () => _confirmDelete(id, name, false),
                        tooltip: 'Remove Member',
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        splashRadius: 18,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Handle tapping a member to check in
  void _handleMemberTap(String name, String department) async {
    final sessionId = await LocalDbService.instance.getActiveSessionId();
    if (!mounted) return;
    if (sessionId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active service session.')),
      );
      return;
    }

    final alreadyCheckedIn = await LocalDbService.instance.hasUserCheckedIn(sessionId, name);
    if (!mounted) return;
    if (alreadyCheckedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('YOU HAVE ALREADY CHECK IN'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Check In Member'),
        content: Text('Mark $name as checked in for this service?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Check In'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed == true) {
      await LocalDbService.instance.addAttendance(
        sessionId,
        name,
        department,
        false,
        DateTime.now().toIso8601String(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name checked in.')),
      );
    }
  }

  Widget _buildVisitorTile(Map<String, dynamic> visitor, int index) {
    final id = visitor['id'] as int;
    final name = visitor['name'] as String? ?? 'Unknown Visitor';
    final phone = visitor['phone'] as String? ?? '';
    final address = (visitor['address'] ?? visitor['email']) as String? ?? '';
    final formattedId = "#${id.toString().padLeft(3, '0')}";
    final isEven = index % 2 == 0;
    
    final contactStr = phone.isNotEmpty ? phone : (address.isNotEmpty ? address : 'No Contact');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isEven ? Colors.white : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            // Column 1: ID
            SizedBox(
              width: 55,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  formattedId,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.accent),
                ),
              ),
            ),
            const SizedBox(width: 8),
            
            // Column 2: Name
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: AppColors.accent.withValues(alpha: 0.15),
                    foregroundColor: AppColors.accent,
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF1E293B)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            
            // Column 3: Contact Info
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  Icon(phone.isNotEmpty ? Icons.phone_outlined : Icons.location_on_outlined, size: 14, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      contactStr,
                      style: TextStyle(color: Colors.grey.shade700, fontSize: 12, fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            
            // Column 4: Actions
            SizedBox(
              width: 85,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (phone.isNotEmpty) ...[
                    IconButton(
                      icon: const Icon(Icons.chat_bubble_outline_rounded, color: AppColors.primary, size: 18),
                      onPressed: () => _showWelcomeMessageDialog(name, phone),
                      tooltip: 'Send Welcome Message',
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      splashRadius: 18,
                    ),
                    const SizedBox(width: 4),
                  ],
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 18),
                    onPressed: () => _confirmDelete(id, name, true),
                    tooltip: 'Remove Visitor',
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    splashRadius: 18,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showWelcomeMessageDialog(String name, String phone) async {
    final message = "Hello $name, thank you for worshipping with us today at Victory Praise New Life Bible Church! We are so glad you came. God bless you!";
    final encodedMessage = Uri.encodeComponent(message);

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.chat_bubble_outline_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Send Welcome Message'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Send a welcome message to $name ($phone):'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Text(
                message,
                style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton.icon(
            icon: const Icon(Icons.sms_rounded, color: Colors.blue),
            label: const Text('SMS'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context);
              final uri = Uri.parse("sms:$phone?body=$encodedMessage");
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri);
              } else {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Could not launch SMS app.')),
                );
              }
            },
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.chat_rounded, color: Colors.white),
            label: const Text('WhatsApp'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context);
              final uri = Uri.parse("https://wa.me/$phone?text=$encodedMessage");
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri);
              } else {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Could not launch WhatsApp.')),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  static const List<DropdownMenuItem<String>> _deptMenuItems = [
    DropdownMenuItem(value: 'Congregation', child: Text('General Congregation')),
    DropdownMenuItem(value: 'Choir', child: Text('Choir Department')),
    DropdownMenuItem(value: 'Youth', child: Text('Youth Department')),
    DropdownMenuItem(value: 'Men', child: Text('Men\'s Ministry')),
    DropdownMenuItem(value: 'Womens', child: Text('Women\'s Ministry')),
    DropdownMenuItem(value: 'Young Adult', child: Text('Young Adult Ministry')),
    DropdownMenuItem(value: 'Media', child: Text('Media / Technical Team')),
    DropdownMenuItem(value: 'Sunday School', child: Text('Sunday School Teachers')),
    DropdownMenuItem(value: 'Children', child: Text('Children Ministry')),
    DropdownMenuItem(value: 'Protocol', child: Text('Protocol / Security')),
  ];

  Future<void> _showAddMemberDialog() async {
    final nameController = TextEditingController();
    String selectedDept = 'Congregation';
    
    await showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add New Member'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name',
                  hintText: 'e.g. Jane Doe',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedDept,
                decoration: const InputDecoration(
                  labelText: 'Department',
                  border: OutlineInputBorder(),
                ),
                items: _deptMenuItems,
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() => selectedDept = val);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isNotEmpty) {
                  await LocalDbService.instance.addMember(name, selectedDept);
                  if (context.mounted) Navigator.pop(context);
                  _loadData();
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditMemberDialog(Map<String, dynamic> member) async {
    final id = member['id'] as int;
    final currentName = member['name'] as String? ?? '';
    final currentDept = member['department'] as String? ?? 'Congregation';

    final nameController = TextEditingController(text: currentName);
    final validDepts = ['Congregation', 'Choir', 'Youth', 'Men', 'Womens', 'Young Adult', 'Media', 'Sunday School', 'Children', 'Protocol'];
    String selectedDept = validDepts.contains(currentDept) ? currentDept : 'Congregation';

    await showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit Member Profile'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name',
                  hintText: 'e.g. Jane Doe',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedDept,
                decoration: const InputDecoration(
                  labelText: 'Department',
                  border: OutlineInputBorder(),
                ),
                items: _deptMenuItems,
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() => selectedDept = val);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isNotEmpty) {
                  await LocalDbService.instance.updateMember(id, name, selectedDept);
                  if (context.mounted) Navigator.pop(context);
                  _loadData();
                }
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(int id, String name, bool isVisitor) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isVisitor ? 'Delete Visitor Record?' : 'Remove Member?'),
        content: Text('Are you sure you want to remove "$name" from the directory?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (isVisitor) {
        await LocalDbService.instance.deleteVisitor(id);
      } else {
        await LocalDbService.instance.deleteMember(id);
      }
      _loadData();
    }
  }
}
