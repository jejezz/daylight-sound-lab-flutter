import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// 재생 속도 단계 (메뉴와 [ / ] 키).
const kSpeedSteps = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

/// "1×", "0.75×", "1.5×".
String formatSpeed(double speed) {
  final s = speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$s×';
}

/// 재생 속도 단추: 누르면 [kSpeedSteps] 메뉴가 열린다. 1×가 아니면 주색으로 보인다.
class SpeedMenu extends StatelessWidget {
  const SpeedMenu({super.key, required this.speed, required this.onChanged});

  final double speed;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final changed = speed != 1;
    final color = changed ? scheme.primary : scheme.onSurfaceVariant;
    return PopupMenuButton<double>(
      key: const ValueKey('speedMenu'),
      tooltip: l10n.playerSpeedTip,
      initialValue: speed,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final s in kSpeedSteps)
          PopupMenuItem(
            key: ValueKey('speed_$s'),
            value: s,
            child: Text(
              s == 1 ? l10n.playerSpeedNormal(formatSpeed(s)) : formatSpeed(s),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIcons.speed, size: 20, color: color),
            const SizedBox(width: AppSpacing.xs),
            Text(
              formatSpeed(speed),
              key: const ValueKey('speedLabel'),
              style: TextStyle(
                color: color,
                fontWeight: changed ? FontWeight.w600 : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
