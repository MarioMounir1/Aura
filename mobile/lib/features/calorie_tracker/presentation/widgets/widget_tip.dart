// lib/features/calorie_tracker/presentation/widgets/widget_tip.dart
// Aura — tells people the home screen widget exists and how to add it.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

bool _isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// Android can add the widget for the user; iPhone only allows doing it by hand.
Future<void> addAuraWidget(BuildContext context) async {
  if (Platform.isAndroid) {
    try {
      if (await HomeWidget.isRequestPinWidgetSupported() ?? false) {
        await HomeWidget.requestPinWidget(
          qualifiedAndroidName: 'com.mario.aura.AuraMediumWidget',
        );
        return;
      }
    } catch (_) {
      // Launcher refused; fall through to the written steps.
    }
  }
  if (!context.mounted) return;

  final ar = _isArabic(context);
  final steps = Platform.isIOS
      ? (ar
          ? [
              'اضغط مطولًا على مكان فارغ في الشاشة الرئيسية',
              'اضغط «تعديل» ثم «إضافة أداة»',
              'ابحث عن Aura',
              'اختر الحجم ثم اضغط «إضافة أداة»',
            ]
          : [
              'Touch and hold an empty spot on your Home Screen',
              'Tap Edit, then Add Widget',
              'Search for Aura',
              'Pick a size and tap Add Widget',
            ])
      : (ar
          ? [
              'اضغط مطولًا على مكان فارغ في الشاشة الرئيسية',
              'اضغط «الأدوات»',
              'ابحث عن Aura',
              'اسحب الأداة إلى الشاشة الرئيسية',
            ]
          : [
              'Touch and hold an empty spot on your home screen',
              'Tap Widgets',
              'Find Aura',
              'Drag the widget onto your home screen',
            ]);

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: context.auraTheme.card,
    builder: (ctx) {
      final t = ctx.auraTheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ar ? 'أضف أداة Aura' : 'Add the Aura widget',
                  style: AppType.bodyStrong
                      .copyWith(color: t.textPrimary, fontSize: 18)),
              const SizedBox(height: AppSpace.md),
              for (final (i, step) in steps.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: t.primary.withValues(alpha: 0.15),
                    child: Text('${i + 1}',
                        style: AppType.caption.copyWith(color: t.primary)),
                  ),
                  title: Text(step,
                      style: AppType.caption.copyWith(color: t.textPrimary)),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Card on Today. Stays until the user taps it or dismisses it.
class WidgetTipCard extends StatefulWidget {
  const WidgetTipCard({super.key});

  @override
  State<WidgetTipCard> createState() => _WidgetTipCardState();
}

class _WidgetTipCardState extends State<WidgetTipCard> {
  static const _key = 'widget_tip_done';
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) ?? false) return;
      // Nothing to suggest to someone who already added it.
      if ((await HomeWidget.getInstalledWidgets()).isNotEmpty) return;
      if (mounted) setState(() => _show = true);
    } catch (_) {}
  }

  Future<void> _done() async {
    setState(() => _show = false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final t = context.auraTheme;
    final ar = _isArabic(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Material(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () async {
            await addAuraWidget(context);
            if (mounted) await _done();
          },
          leading: Icon(Icons.widgets_rounded, color: t.primary),
          title: Text(
            ar ? 'سعراتك على الشاشة الرئيسية' : 'See your calories without opening Aura',
            style: AppType.bodyStrong.copyWith(color: t.textPrimary),
          ),
          subtitle: Text(
            ar ? 'أضف أداة Aura' : 'Add the Aura widget to your home screen',
            style: AppType.caption.copyWith(color: t.textSecondary),
          ),
          trailing: IconButton(
            icon: Icon(Icons.close_rounded, color: t.textSecondary),
            tooltip: ar ? 'إخفاء' : 'Dismiss',
            onPressed: _done,
          ),
        ),
      ),
    );
  }
}

/// Settings row, always available after the Today card is gone.
class WidgetSettingsTile extends StatelessWidget {
  const WidgetSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    final ar = _isArabic(context);
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => addAuraWidget(context),
        leading: Icon(Icons.widgets_rounded, color: t.primary),
        title: Text(ar ? 'أداة الشاشة الرئيسية' : 'Home screen widget',
            style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
        subtitle: Text(
          ar ? 'السعرات والماكروز بنظرة واحدة' : 'Calories and macros at a glance',
          style: AppType.caption.copyWith(color: t.textSecondary),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: t.textSecondary),
      ),
    );
  }
}
