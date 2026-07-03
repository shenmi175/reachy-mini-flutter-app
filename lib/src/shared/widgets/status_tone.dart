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
