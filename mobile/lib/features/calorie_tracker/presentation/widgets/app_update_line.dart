import 'package:flutter/material.dart';

import '../../../../core/services/app_updates.dart';
import '../../../../core/theme/app_colors.dart';

/// The small line under Me that says which fix the app runs. Holding it down
/// switches this phone to the test updates or back; see HOTFIX.md.
class AppUpdateLine extends StatefulWidget {
  final AppUpdates? updates;
  const AppUpdateLine({super.key, this.updates});

  @override
  State<AppUpdateLine> createState() => _AppUpdateLineState();
}

class _AppUpdateLineState extends State<AppUpdateLine> {
  late final AppUpdates _updates = widget.updates ?? AppUpdates.instance;
  String _text = 'Aura';

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final tester = await _updates.isTester();
      final (:current, :next) = await _updates.patches();
      if (!mounted) return;
      setState(() => _text = [
            'Aura',
            if (current != null) 'update $current',
            if (current != next) 'close and reopen to finish updating',
            if (tester) 'test updates',
          ].join(' · '));
    } catch (e) {
      debugPrint('Update state not read: $e');
    }
  }

  Future<void> _choose() async {
    final tester = await _updates.isTester();
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tester ? 'Stop test updates?' : 'Get test updates?'),
        content: Text(tester
            ? 'This phone goes back to the updates everyone gets.'
            : 'Test updates come before everyone else gets them, and may not work well.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tester ? 'Stop' : 'Get them'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _updates.setTester(!tester);
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _read,
        onLongPress: _choose,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            _text,
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 12, color: context.auraTheme.textSecondary),
          ),
        ),
      ),
    );
  }
}
