import 'package:flutter/material.dart';

import '../theme/console_theme.dart';
import 'status_tone.dart';

class StatusIndicator extends StatelessWidget {
  const StatusIndicator({
    super.key,
    required this.tone,
    this.busy = false,
    this.icon,
    this.size = 18,
  });

  final bool busy;
  final IconData? icon;
  final double size;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final toneColor = tone.color(context.consoleColors);
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: busy
            ? SizedBox.square(
                dimension: size,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(toneColor),
                ),
              )
            : _StaticStatusIndicator(color: toneColor, icon: icon, size: size),
      ),
    );
  }
}

class _StaticStatusIndicator extends StatelessWidget {
  const _StaticStatusIndicator({
    required this.color,
    required this.size,
    this.icon,
  });

  final Color color;
  final IconData? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (icon != null) {
      return Icon(icon, size: size, color: color);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: SizedBox.square(dimension: size * 0.44),
          ),
        ),
      ),
    );
  }
}
