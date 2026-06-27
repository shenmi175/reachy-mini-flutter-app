import 'package:flutter/material.dart';

class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.selected,
    required this.values,
    required this.labelBuilder,
    required this.onChanged,
  });

  final T selected;
  final List<T> values;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<T>(
      segments: [
        for (final value in values)
          ButtonSegment<T>(value: value, label: Text(labelBuilder(value))),
      ],
      selected: {selected},
      onSelectionChanged: (next) {
        if (next.isNotEmpty) {
          onChanged(next.first);
        }
      },
    );
  }
}
