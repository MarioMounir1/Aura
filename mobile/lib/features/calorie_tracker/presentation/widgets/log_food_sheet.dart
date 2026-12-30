// lib/features/calorie_tracker/presentation/widgets/log_food_sheet.dart
// Aura — "Log Food" sheet, following Apple's HIG for sheets:
// a grabber, a title with a Close button, swipe to dismiss, and one short
// task (pick how to log). Options are an inset grouped list, like iOS Settings.

import '../../../../core/widgets/press_scale.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

class LogFoodOption {
  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final VoidCallback onSelected;
  const LogFoodOption({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onSelected,
  });
}

/// Shows the sheet. Each option closes the sheet first, then runs, so only one
/// sheet is ever on screen (HIG: "Display only one sheet at a time").
Future<void> showLogFoodSheet(
  BuildContext context, {
  required String title,
  required List<LogFoodOption> featured,
  List<LogFoodOption> more = const [],
}) {
  final t = context.auraTheme;
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: t.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
    builder: (ctx) => _LogFoodSheet(title: title, featured: featured, more: more),
  );
}

class _LogFoodSheet extends StatelessWidget {
  final String title;
  final List<LogFoodOption> featured;
  final List<LogFoodOption> more;
  const _LogFoodSheet({required this.title, required this.featured, required this.more});

  void _run(BuildContext context, LogFoodOption o) {
    Navigator.of(context).pop();
    o.onSelected();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.xl + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: AppType.title.copyWith(color: t.textPrimary, fontWeight: FontWeight.w700)),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: t.surface,
                  foregroundColor: t.textSecondary,
                  minimumSize: const Size(44, 44),
                ),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          _Group(options: featured, onTap: (o) => _run(context, o)),
          if (more.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xl),
            Padding(
              padding: const EdgeInsets.only(left: AppSpace.lg, bottom: AppSpace.sm),
              child: Text('MORE WAYS TO LOG', style: AppType.label.copyWith(color: t.textSecondary, fontSize: 13)),
            ),
            _Group(options: more, onTap: (o) => _run(context, o)),
          ],
        ],
      ),
    );
  }
}

/// An inset grouped list: rounded card, rows separated by inset hairlines.
class _Group extends StatelessWidget {
  final List<LogFoodOption> options;
  final void Function(LogFoodOption) onTap;
  const _Group({required this.options, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 0.5, indent: 68, color: t.border),
            _Row(option: options[i], onTap: () => onTap(options[i])),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final LogFoodOption option;
  final VoidCallback onTap;
  const _Row({required this.option, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return PressScale(
        scale: 0.98,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: option.tint, borderRadius: BorderRadius.circular(9)),
                    child: Icon(option.icon, color: context.auraTheme.onPrimary, size: 20),
                  ),
                  const SizedBox(width: AppSpace.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(option.title, style: AppType.body.copyWith(color: t.textPrimary)),
                        Text(option.subtitle, style: AppType.caption.copyWith(color: t.textSecondary)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: t.textMuted),
                ],
              ),
            ),
          ),
        ));
  }
}
