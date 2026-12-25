// lib/features/premium/presentation/creator_code_field.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/error/error_handler.dart';
import '../../../core/theme/app_colors.dart';

/// "Have a creator code?", which opens into a field with an Apply button.
class CreatorCodeField extends StatefulWidget {
  const CreatorCodeField({super.key, required this.onApply});

  /// Checks the code. Returns what to tell the user when it cannot be used, or
  /// null when the discount is on and this field is no longer needed.
  final Future<String?> Function(String code) onApply;

  @override
  State<CreatorCodeField> createState() => _CreatorCodeFieldState();
}

class _CreatorCodeFieldState extends State<CreatorCodeField> {
  final _controller = TextEditingController();
  bool _isOpen = false;
  bool _isChecking = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final code = _controller.text.trim();
    if (code.isEmpty || _isChecking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isChecking = true;
      _error = null;
    });
    String? error;
    try {
      error = await widget.onApply(code);
    } catch (e) {
      error = AppErrorHandler.getUserMessage(
          e, 'Could not check the code. Please try again.');
    }
    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    if (!_isOpen) {
      return TextButton(
        onPressed: () => setState(() => _isOpen = true),
        child: Text(
          'Have a creator code? Save on yearly',
          style: GoogleFonts.inter(
            color: theme.primary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color),
        );
    return TextField(
      controller: _controller,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.done,
      maxLength: 20,
      onSubmitted: (_) => _apply(),
      // The sheet scrolls the field clear of the keyboard, with room to spare.
      scrollPadding: const EdgeInsets.all(80),
      style: GoogleFonts.inter(color: theme.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        labelText: 'Creator code',
        labelStyle: GoogleFonts.inter(color: theme.textSecondary),
        counterText: '',
        errorText: _error,
        errorMaxLines: 3,
        filled: true,
        fillColor: theme.card,
        border: border(theme.border),
        enabledBorder: border(theme.border),
        focusedBorder: border(theme.primary),
        suffixIcon: _isChecking
            ? Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: theme.primary),
                ),
              )
            : TextButton(
                onPressed: _apply,
                child: Text(
                  'Apply',
                  style: GoogleFonts.inter(
                      color: theme.primary, fontWeight: FontWeight.w800),
                ),
              ),
      ),
    );
  }
}
