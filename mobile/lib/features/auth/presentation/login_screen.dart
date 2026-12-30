// lib/features/auth/presentation/login_screen.dart
// Aura — Redesigned Sign In Screen (Google Material 3 Standard & Responsive Layout)

import '../../../core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/error/error_handler.dart';
import 'bloc/auth_bloc.dart';
import 'bloc/auth_event.dart';
import 'bloc/auth_state.dart';
import 'register_screen.dart';
import 'widgets/auth_components.dart';
import 'widgets/forgot_password_sheet.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    context.read<AuthBloc>().add(
          LoginSubmitted(
            email: _emailController.text.trim(),
            password: _passwordController.text.trim(),
          ),
        );
  }

  void _toggleObscure() {
    setState(() => _obscurePassword = !_obscurePassword);
  }

  void _handleGoogleSignIn() {
    FocusScope.of(context).unfocus();
    context.read<AuthBloc>().add(const GoogleSignInSubmitted());
  }

  void _handleAppleSignIn() {
    FocusScope.of(context).unfocus();
    context.read<AuthBloc>().add(AppleSignInSubmitted());
  }

  void _showForgotPasswordSheet() {
    ForgotPasswordSheet.show(
      context,
      initialEmail: _emailController.text.trim(),
      onResetSuccess: (email) {
        if (!mounted) return;
        setState(() {
          _emailController.text = email;
          _passwordController.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Password reset successfully! Please sign in with your new password.',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: Colors.white),
            ),
            backgroundColor: context.auraTheme.surface,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            margin: const EdgeInsets.all(16),
          ),
        );
      },
    );
  }

  void _navigateToRegister() {
    // New phones start on the sign-up screen, with this one on top of it.
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, anim, __) => const RegisterScreen(),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.04, 0),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
        transitionDuration: const Duration(milliseconds: 260),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: context.auraTheme.background,
        body: AuraAuthBackground(
          child: BlocConsumer<AuthBloc, AuthState>(
            listenWhen: (_, cur) => cur is AuthFailure || cur is Authenticated,
            listener: (context, state) {
              if (state is AuthFailure) {
                AppErrorHandler.showErrorSnackBar(
                  context,
                  state.message,
                  fallback: 'Sign-In Error',
                );
              } else if (state is Authenticated) {
                Navigator.of(context).popUntil((route) => route.isFirst);
              }
            },
            builder: (context, state) {
              final isLoading = state is AuthLoading;

              return SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AuraAuthTokens.maxContentWidth,
                    ),
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // ── Top Header: Brand Logo & Switch link ──
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const AuraBrandHeader(
                                  showWordmark: true,
                                  iconSize: 40,
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'New here? ',
                                      style: GoogleFonts.inter(
                                        textStyle: textTheme.bodySmall?.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: context.auraTheme.textSecondary,
                                        ),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: context.auraTheme.textSecondary,
                                      ),
                                    ),
                                    InkWell(
                                      onTap: isLoading ? null : _navigateToRegister,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Create account',
                                              style: GoogleFonts.inter(
                                                textStyle: textTheme.labelMedium?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  color: context.auraTheme.textPrimary,
                                                  decoration: TextDecoration.underline,
                                                ),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: context.auraTheme.textPrimary,
                                                decoration: TextDecoration.underline,
                                                decorationColor: context.auraTheme.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.arrow_forward_rounded,
                                              size: 14,
                                              color: context.auraTheme.textPrimary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 28),

                            // ── Main Editorial Serif Headline ────────────────
                            Text(
                              'Good to have you\nback.',
                              style: GoogleFonts.inter(
                                textStyle: textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.8,
                                  height: 1.15,
                                  color: context.auraTheme.textPrimary,
                                ),
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                                height: 1.15,
                                color: context.auraTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),

                            // ── Subtitle ─────────────────────────────────────
                            Text(
                              'Pick up where you left off. A calmer way to care for your nutrition and wellness.',
                              style: GoogleFonts.inter(
                                textStyle: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w400,
                                  color: context.auraTheme.textSecondary,
                                  height: 1.45,
                                ),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w400,
                                color: context.auraTheme.textSecondary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 26),

                            // ── Main Form Card Container ─────────────────────
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                              decoration: BoxDecoration(
                                color: context.auraTheme.card,
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: context.auraTheme.border,
                                  width: 1.1,
                                ),
                                boxShadow: const [
                                BoxShadow(
                                    color: AuraAuthTokens.cardShadow,
                                    blurRadius: 24,
                                    offset: Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // ── Email Input ─────────────────────────────
                                  AuraInputField(
                                    label: 'Email address',
                                    hintText: 'you@example.com',
                                    prefixIcon: Icons.mail_outline_rounded,
                                    controller: _emailController,
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    validator: (v) {
                                      if (v == null || v.trim().isEmpty) {
                                        return 'Email is required';
                                      }
                                      if (!v.contains('@')) {
                                        return 'Please enter a valid email';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 18),

                                  // ── Password Input ──────────────────────────
                                  AuraInputField(
                                    label: 'Password',
                                    hintText: 'Enter your password',
                                    prefixIcon: Icons.lock_outline_rounded,
                                    controller: _passwordController,
                                    keyboardType: TextInputType.visiblePassword,
                                    obscureText: _obscurePassword,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _submit(),
                                    trailingLabelWidget: InkWell(
                                      onTap: _showForgotPasswordSheet,
                                      borderRadius: BorderRadius.circular(4),
                                      child: Text(
                                        'Forgot password?',
                                        textAlign: TextAlign.right,
                                        style: GoogleFonts.inter(
                                          textStyle: textTheme.labelSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: context.auraTheme.primary,
                                            height: 1.1,
                                          ),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: context.auraTheme.primary,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                    suffixIcon: IconButton(
                                      splashRadius: 18,
                                      onPressed: _toggleObscure,
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        color: context.auraTheme.textMuted,
                                        size: 19,
                                      ),
                                    ),
                                    validator: (v) {
                                      if (v == null || v.trim().isEmpty) {
                                        return 'Password is required';
                                      }
                                      if (v.trim().length < 6) {
                                        return 'Password must be at least 6 characters';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 22),

                                  // ── Sign in CTA Button ──────────────────────
                                  AuraPrimaryButton(
                                    label: 'Sign in',
                                    isLoading: isLoading,
                                    onPressed: _submit,
                                  ),
                                  const SizedBox(height: 20),

                                  // ── OR Divider ──────────────────────────────
                                  const AuraDividerWithText(text: 'OR CONTINUE WITH'),
                                  const SizedBox(height: 18),

                                  // ── Google Sign-In ──────────────────────────
                                  AuraGoogleButton(
                                    isLoading: isLoading,
                                    onPressed: _handleGoogleSignIn,
                                  ),

                                  // ── Apple Sign-In (iOS) ──────────────────────
                                  AuraAppleButton(
                                    isLoading: isLoading,
                                    onPressed: _handleAppleSignIn,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 28),

                            // ── Trust & Privacy Footer ───────────────────────
                            Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: context.auraTheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Your data stays private and yours',
                                    style: GoogleFonts.inter(
                                      textStyle: textTheme.bodySmall?.copyWith(
                                        color: context.auraTheme.textMuted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: context.auraTheme.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: context.auraTheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
