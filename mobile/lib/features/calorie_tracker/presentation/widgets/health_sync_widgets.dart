// lib/features/calorie_tracker/presentation/widgets/health_sync_widgets.dart
// Aura — the Connect Health switch for Settings and the steps line for Today.

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../data/services/health_sync_service.dart';

/// Settings switch. Turning it on asks for read access, then imports weight.
class HealthSyncTile extends StatefulWidget {
  final HealthSyncService? service;
  const HealthSyncTile({super.key, this.service});

  @override
  State<HealthSyncTile> createState() => _HealthSyncTileState();
}

class _HealthSyncTileState extends State<HealthSyncTile> {
  late final HealthSyncService _service = widget.service ?? HealthSyncService();
  bool _on = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _service.isEnabled().then((v) {
      if (mounted) setState(() => _on = v);
    });
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggle(bool want) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!want) {
        await _service.disconnect();
        if (mounted) setState(() => _on = false);
        return;
      }
      switch (await _service.connect()) {
        case HealthConnectResult.unavailable:
          _say('Install or update Health Connect to turn this on.');
        case HealthConnectResult.denied:
          _say('Health access was not granted.');
        case HealthConnectResult.connected:
          if (mounted) setState(() => _on = true);
          final added = await _service.syncWeight();
          _say(added > 0
              ? 'Imported $added weigh-in${added == 1 ? '' : 's'} from Health.'
              : 'Connected. No new weigh-ins found.');
      }
    } catch (_) {
      _say('Could not reach Health. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Container(
      decoration:
          BoxDecoration(color: t.card, borderRadius: BorderRadius.circular(20)),
      child: SwitchListTile(
        value: _on,
        onChanged: _busy ? null : _toggle,
        secondary: Icon(Icons.favorite_rounded, color: t.primary),
        title: Text('Health sync',
            style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
        subtitle: Text(
          'Reads weight, steps and active calories. Aura never writes to Health.',
          style: AppType.caption.copyWith(color: t.textSecondary),
        ),
      ),
    );
  }
}

/// One quiet line under the plan chip on Today. Empty unless Health sync is on
/// and there is something to show.
class HealthTodayLine extends StatefulWidget {
  final HealthSyncService? service;
  const HealthTodayLine({super.key, this.service});

  @override
  State<HealthTodayLine> createState() => _HealthTodayLineState();
}

class _HealthTodayLineState extends State<HealthTodayLine> {
  String? _line;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final service = widget.service ?? HealthSyncService();
      if (!await service.isEnabled()) return;
      // Keep weight fresh too; the server skips what it already has.
      service.syncWeight().ignore();
      final line = (await service.today()).summaryLine;
      if (mounted && line != null) setState(() => _line = line);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    if (line == null) return const SizedBox.shrink();
    final t = context.auraTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Center(
        child:
            Text(line, style: AppType.caption.copyWith(color: t.textSecondary)),
      ),
    );
  }
}
