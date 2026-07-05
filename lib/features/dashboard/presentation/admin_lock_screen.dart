import 'package:flutter/material.dart';
import 'package:church_attendance_app/core/constants/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AdminLockScreen extends StatefulWidget {
  final bool isSetupMode;
  final String? correctPin;
  final ValueChanged<String> onSuccess;

  const AdminLockScreen({
    super.key,
    this.isSetupMode = false,
    this.correctPin,
    required this.onSuccess,
  });

  @override
  State<AdminLockScreen> createState() => _AdminLockScreenState();
}

class _AdminLockScreenState extends State<AdminLockScreen> {
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  
  bool _obscureText = true;
  bool _obscureConfirmText = true;
  String _statusText = '';
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _statusText = widget.isSetupMode 
        ? 'Create Admin Password' 
        : 'Enter Admin Password';
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _validateAndSubmit() async {
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (password.isEmpty) {
      setState(() {
        _hasError = true;
        _statusText = 'Password cannot be empty.';
      });
      return;
    }

    if (widget.isSetupMode) {
      if (password != confirmPassword) {
        setState(() {
          _hasError = true;
          _statusText = 'Passwords do not match. Try again.';
        });
        return;
      }
      // Success setup
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('security_admin_pin', password);
      widget.onSuccess(password);
    } else {
      if (password == widget.correctPin) {
        widget.onSuccess(password);
      } else {
        setState(() {
          _passwordController.clear();
          _hasError = true;
          _statusText = 'Incorrect Password. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Scaffold(
      backgroundColor: isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Logo
                    Container(
                      width: 90,
                      height: 90,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.1),
                            blurRadius: 16,
                            offset: const Offset(0, 8),
                          ),
                        ],
                        border: Border.all(color: AppColors.accent, width: 1.5),
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/images/church_logo.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Header text
                    const Text(
                      'VICTORY PRAISE',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                        letterSpacing: 1.5,
                      ),
                    ),
                    Text(
                      'New Life Bible Church',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 36),

                    // Status Text
                    Text(
                      _statusText,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _hasError 
                            ? AppColors.error 
                            : (isDark ? Colors.white : AppColors.primary),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Password Field(s)
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscureText,
                      style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                      decoration: InputDecoration(
                        labelText: widget.isSetupMode ? 'New Password' : 'Password',
                        labelStyle: TextStyle(color: isDark ? Colors.white60 : Colors.grey.shade600),
                        border: const OutlineInputBorder(),
                        focusedBorder: const OutlineInputBorder(
                          borderSide: BorderSide(color: AppColors.primary, width: 2),
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureText ? Icons.visibility_off : Icons.visibility,
                            color: isDark ? Colors.white60 : Colors.grey,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscureText = !_obscureText;
                            });
                          },
                        ),
                      ),
                      onSubmitted: (_) => _validateAndSubmit(),
                    ),
                    
                    if (widget.isSetupMode) ...[
                      const SizedBox(height: 16),
                      TextField(
                        controller: _confirmPasswordController,
                        obscureText: _obscureConfirmText,
                        style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                        decoration: InputDecoration(
                          labelText: 'Confirm Password',
                          labelStyle: TextStyle(color: isDark ? Colors.white60 : Colors.grey.shade600),
                          border: const OutlineInputBorder(),
                          focusedBorder: const OutlineInputBorder(
                            borderSide: BorderSide(color: AppColors.primary, width: 2),
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirmText ? Icons.visibility_off : Icons.visibility,
                              color: isDark ? Colors.white60 : Colors.grey,
                            ),
                            onPressed: () {
                              setState(() {
                                _obscureConfirmText = !_obscureConfirmText;
                              });
                            },
                          ),
                        ),
                        onSubmitted: (_) => _validateAndSubmit(),
                      ),
                    ],

                    const SizedBox(height: 28),

                    // Action Buttons
                    Row(
                      children: [
                        if (widget.isSetupMode)
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                side: BorderSide(color: isDark ? Colors.white30 : Colors.grey.shade300),
                              ),
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                'Cancel',
                                style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
                              ),
                            ),
                          ),
                        if (widget.isSetupMode) const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            onPressed: _validateAndSubmit,
                            child: Text(
                              widget.isSetupMode ? 'Save Password' : 'Unlock Dashboard',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
