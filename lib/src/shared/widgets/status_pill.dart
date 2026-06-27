import 'package:flutter/material.dart';

import '../theme/console_theme.dart';

enum StatusTone {
  good,
  warn,
  bad,
  idle,
  info;

  Color color(ConsoleColors colors) {
    return switch (this) {
      StatusTone.good => colors.good,
      StatusTone.warn => colors.warn,
      StatusTone.bad => colors.bad,
      StatusTone.idle => colors.idle,
      StatusTone.info => colors.accent,
    };
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.value,
    required this.tone,
    this.icon,
    this.expanded = false,
  });

  final IconData? icon;
  final String label;
  final String value;
  final StatusTone tone;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
    final toneColor = tone.color(colors);
    return Container(
      constraints: expanded
          ? const BoxConstraints(minHeight: 42)
          : const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: toneColor),
            const SizedBox(width: 8),
          ] else
            DecoratedBox(
              decoration: BoxDecoration(
                color: toneColor,
                shape: BoxShape.circle,
              ),
              child: const SizedBox(width: 8, height: 8),
            ),
          if (icon == null) const SizedBox(width: 8),
          Flexible(
            child: Text(
              '$label · $value',
              maxLines: expanded ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
