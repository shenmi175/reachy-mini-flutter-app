import 'package:flutter/material.dart';

import '../theme/console_theme.dart';
import 'status_indicator.dart';
import 'status_tone.dart';

export 'status_tone.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.value,
    required this.tone,
    this.icon,
    this.busy = false,
    this.expanded = false,
  });

  final IconData? icon;
  final bool busy;
  final String label;
  final String value;
  final StatusTone tone;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final colors = context.consoleColors;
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
          StatusIndicator(tone: tone, icon: icon, busy: busy, size: 18),
          const SizedBox(width: 8),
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
