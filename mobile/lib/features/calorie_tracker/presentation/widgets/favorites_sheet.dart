// lib/features/calorie_tracker/presentation/widgets/favorites_sheet.dart
// Aura — saved meals. Tap one to log it again; no AI scan is used.

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../data/services/meal_shortcuts_service.dart';

/// Shows the favorites. [onLog] runs when a favorite is tapped; the sheet
/// closes first. [onRemoved] runs after a favorite is deleted.
Future<void> showFavoritesSheet(
  BuildContext context, {
  required MealShortcutsService service,
  required void Function(FavoriteMeal) onLog,
  required void Function(FavoriteMeal) onRemoved,
}) {
  final t = context.auraTheme;
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: t.background,
    shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
    builder: (_) =>
        _FavoritesSheet(service: service, onLog: onLog, onRemoved: onRemoved),
  );
}

class _FavoritesSheet extends StatefulWidget {
  final MealShortcutsService service;
  final void Function(FavoriteMeal) onLog;
  final void Function(FavoriteMeal) onRemoved;
  const _FavoritesSheet(
      {required this.service, required this.onLog, required this.onRemoved});

  @override
  State<_FavoritesSheet> createState() => _FavoritesSheetState();
}

class _FavoritesSheetState extends State<_FavoritesSheet> {
  late Future<List<FavoriteMeal>> _future = widget.service.favorites();

  Future<void> _remove(FavoriteMeal f) async {
    try {
      await widget.service.removeFavorite(f.id);
      widget.onRemoved(f);
      if (mounted) setState(() => _future = widget.service.favorites());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not remove it. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg,
            AppSpace.xl + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Favorites',
                  style: AppType.title.copyWith(
                      color: t.textPrimary, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: AppSpace.lg),
            Flexible(
              child: FutureBuilder<List<FavoriteMeal>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(AppSpace.xl),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snap.hasError) {
                    return _Message(
                      text: 'Could not load favorites.',
                      action: TextButton(
                        onPressed: () => setState(
                            () => _future = widget.service.favorites()),
                        child: const Text('Try again'),
                      ),
                    );
                  }
                  final items = snap.data ?? const <FavoriteMeal>[];
                  if (items.isEmpty) {
                    return const _Message(
                        text:
                            'No favorites yet. Tap the star on a meal to save it here.');
                  }
                  return Material(
                    color: t.card,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    clipBehavior: Clip.antiAlias,
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, thickness: 0.5, color: t.border),
                      itemBuilder: (context, i) {
                        final f = items[i];
                        return ListTile(
                          minVerticalPadding: 10,
                          title: Text(f.mealName,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            '${f.calories.round()} kcal · ${f.protein.round()}P ${f.carbs.round()}C ${f.fats.round()}F',
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove from favorites',
                            icon: const Icon(Icons.star_rounded),
                            color: t.carbs,
                            onPressed: () => _remove(f),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onLog(f);
                          },
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Widget? action;
  const _Message({required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xl),
      child: Column(
        children: [
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: t.textSecondary)),
          if (action != null) action!,
        ],
      ),
    );
  }
}
