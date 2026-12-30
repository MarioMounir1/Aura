// lib/features/calorie_tracker/presentation/food_search_screen.dart
// The Teneen — Food Database Search and Log Screen

import '../../../core/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/app_localizations.dart';
import 'bloc/food_search_bloc.dart';
import 'bloc/food_search_event.dart';
import 'bloc/food_search_state.dart';
import 'bloc/dashboard_bloc.dart';
import 'bloc/dashboard_event.dart';

class FoodSearchScreen extends StatefulWidget {
  const FoodSearchScreen({super.key});

  @override
  State<FoodSearchScreen> createState() => _FoodSearchScreenState();
}

class _FoodSearchScreenState extends State<FoodSearchScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    context.read<FoodSearchBloc>().add(SearchFoodsEvent(query: val));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return Scaffold(
      backgroundColor: context.auraTheme.background,
      appBar: AppBar(
        title: Text(l10n.foodSearchTitle),
        centerTitle: false,
      ),
      body: BlocListener<FoodSearchBloc, FoodSearchState>(
        listener: (context, state) {
          if (state is FoodLogSuccess) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.foodLoggedSuccess),
                backgroundColor: context.auraTheme.primary,
              ),
            );
            // Refresh dashboard data so main ring updates immediately
            context.read<DashboardBloc>().add(const RefreshDashboard());
          } else if (state is FoodSearchFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.message),
                backgroundColor: context.auraTheme.error,
              ),
            );
          }
        },
        child: Column(
          children: [
            // ── Search Input Box ────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: TextFormField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: l10n.foodSearchHint,
                  hintStyle: TextStyle(color: context.auraTheme.textSecondary),
                  // iOS-style search field: filled, rounded, no underline.
                  filled: true,
                  fillColor: context.auraTheme.surfaceVariant,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  enabledBorder:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  prefixIcon: Icon(Icons.search_rounded, color: context.auraTheme.textSecondary),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.clear_rounded, color: context.auraTheme.textSecondary),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                ),
                style: TextStyle(color: context.auraTheme.textPrimary, fontSize: 17),
                textInputAction: TextInputAction.search,
              ),
            ),

            // ── Category List & Results ─────────────────────────────
            Expanded(
              child: BlocBuilder<FoodSearchBloc, FoodSearchState>(
                builder: (context, state) {
                  if (state is FoodSearchInitial) {
                    context.read<FoodSearchBloc>().add(LoadFoodCategories());
                    return Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(minHeight: 3, color: context.auraTheme.primary),
                    );
                  }

                  if (state is FoodSearchLoading && _searchController.text.isEmpty) {
                    return Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(minHeight: 3, color: context.auraTheme.primary),
                    );
                  }

                  if (state is FoodSearchLoaded) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Categories horizontal list
                        SizedBox(
                          height: 48,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: state.categories.length,
                            itemBuilder: (context, index) {
                              final cat = state.categories[index];
                              final String categoryCode = cat['category'];
                              final label = cat['label'] as Map<String, dynamic>;
                              final String categoryName = isArabic ? label['ar'] : label['en'];
                              final count = cat['count'];

                              final isSelected = state.activeCategory == categoryCode;

                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('$categoryName ($count)'),
                                  selected: isSelected,
                                  onSelected: (selected) {
                                    context.read<FoodSearchBloc>().add(
                                          SelectCategoryEvent(
                                            category: categoryCode,
                                            query: _searchController.text,
                                          ),
                                        );
                                  },
                                  selectedColor: context.auraTheme.primary.withOpacity(0.15),
                                  checkmarkColor: context.auraTheme.primary,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    color: isSelected ? context.auraTheme.primary : context.auraTheme.textSecondary,
                                  ),
                                  backgroundColor: context.auraTheme.surface,
                                  side: BorderSide(
                                    color: isSelected ? context.auraTheme.primary : context.auraTheme.border,
                                    width: isSelected ? 1.5 : 1.0,
                                  ),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Search Results list
                        Expanded(
                          child: state.items.isEmpty
                              ? _buildEmptyState(state.activeQuery, l10n)
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  itemCount: state.items.length,
                                  itemBuilder: (context, index) {
                                    final item = state.items[index] as Map<String, dynamic>;
                                    final String nameEn = item['nameEn'] as String? ?? '';
                                    final String nameAr = item['nameAr'] as String? ?? '';
                                    final String name = isArabic
                                        ? (nameAr.isNotEmpty ? nameAr : nameEn)
                                        : (nameEn.isNotEmpty ? nameEn : nameAr);
                                    final double cal = (item['calories'] as num?)?.toDouble() ?? 0.0;
                                    final double size = (item['servingSize'] as num?)?.toDouble() ?? 100.0;
                                    final String unit = item['servingUnit'] as String? ?? 'g';
                                    final bool isVerified = item['isVerified'] == true;
                                    final String dataSource = item['dataSource'] as String? ??
                                        (isVerified ? 'verified' : (item['source'] as String? ?? 'external'));
                                    final num protein = item['protein'] as num? ?? 0;
                                    final num carbs = item['carbs'] as num? ?? 0;
                                    final num fats = item['fats'] as num? ?? 0;

                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 12),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: context.auraTheme.border),
                                        color: context.auraTheme.surface,
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: ListTile(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                          title: Text(
                                            name.isNotEmpty ? name : 'Unknown Item',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold, color: context.auraTheme.textPrimary),
                                          ),
                                          subtitle: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              const SizedBox(height: 4),
                                              Text(
                                                l10n.foodServingSize(size, unit),
                                                style: TextStyle(fontSize: 12, color: context.auraTheme.textSecondary),
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                children: [
                                                  _buildMacroLabel('P: ${protein}g', context.auraTheme.protein),
                                                  const SizedBox(width: 8),
                                                  _buildMacroLabel('C: ${carbs}g', context.auraTheme.carbs),
                                                  const SizedBox(width: 8),
                                                  _buildMacroLabel('F: ${fats}g', context.auraTheme.fats),
                                                ],
                                              ),
                                            ],
                                          ),
                                          trailing: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                l10n.foodCaloriesPer(cal),
                                                style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 16,
                                                    color: context.auraTheme.textPrimary),
                                              ),
                                              const SizedBox(height: 4),
                                              Icon(Icons.add_circle_outline_rounded, color: context.auraTheme.primary),
                                            ],
                                          ),
                                          onTap: () => _showLogDialog(context, item, name, l10n),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  }

                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String query, AppLocalizations l10n) {
    if (query.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_rounded, size: 64, color: context.auraTheme.border),
            const SizedBox(height: 16),
            Text(
              l10n.foodSearchHint,
              style: TextStyle(color: context.auraTheme.textSecondary),
            ),
          ],
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off_rounded, size: 64, color: context.auraTheme.border),
          const SizedBox(height: 16),
          Text(
            l10n.foodSearchNoResults(query),
            textAlign: TextAlign.center,
            style: TextStyle(color: context.auraTheme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildMacroLabel(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: color.withOpacity(0.12),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  void _showLogDialog(BuildContext context, Map<String, dynamic> item, String name, AppLocalizations l10n) {
    double servings = 1.0;
    // Opened from "Log Breakfast", it starts on breakfast.
    String mealType =
        ModalRoute.of(context)?.settings.arguments as String? ?? 'lunch';

    showModalBottomSheet(
      context: context,
      backgroundColor: context.auraTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (stateContext, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.auraTheme.textPrimary),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.foodSelectServings,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.auraTheme.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(Icons.remove_circle_outline_rounded, color: context.auraTheme.primary, size: 28),
                            onPressed: () {
                              if (servings > 0.1) {
                                setModalState(() => servings = (servings - 0.1).clamp(0.1, 50.0));
                              }
                            },
                          ),
                          Text(
                            servings.toStringAsFixed(1),
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold, color: context.auraTheme.textPrimary),
                          ),
                          IconButton(
                            icon: Icon(Icons.add_circle_outline_rounded, color: context.auraTheme.primary, size: 28),
                            onPressed: () {
                              setModalState(() => servings = (servings + 0.1).clamp(0.1, 50.0));
                            },
                          ),
                        ],
                      ),
                      Text(
                        l10n.foodCaloriesPer(double.parse(
                            (((item['calories'] as num?)?.toDouble() ?? 0.0) * servings).toStringAsFixed(1))),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: context.auraTheme.primary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: ['breakfast', 'lunch', 'dinner', 'snack'].map((type) {
                      final isActive = mealType == type;

                      // Localized labels
                      String label = type;
                      if (type == 'breakfast')
                        label = l10n.mealTypeBreakfast;
                      else if (type == 'lunch')
                        label = l10n.mealTypeLunch;
                      else if (type == 'dinner')
                        label = l10n.mealTypeDinner;
                      else if (type == 'snack') label = l10n.mealTypeSnack;

                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: PressScale(
                              scale: 0.97,
                              child: OutlinedButton(
                                onPressed: () => setModalState(() => mealType = type),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor:
                                      isActive ? context.auraTheme.primary.withOpacity(0.08) : Colors.transparent,
                                  side: BorderSide(
                                      color: isActive ? context.auraTheme.primary : context.auraTheme.border),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                                    color: isActive ? context.auraTheme.primary : context.auraTheme.textSecondary,
                                  ),
                                ),
                              )),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    child: PressScale(
                        scale: 0.97,
                        child: ElevatedButton(
                          onPressed: () {
                            context.read<FoodSearchBloc>().add(
                                  LogFoodItemEvent(
                                    foodItemId: item['id'] as String? ?? '',
                                    servings: servings,
                                    mealType: mealType,
                                    foodItemData: item,
                                  ),
                                );
                            Navigator.pop(sheetContext);
                          },
                          child: Text(l10n.foodLogButton),
                        )),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
