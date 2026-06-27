import 'package:flutter/material.dart';

import '../../app/app_copy.dart';
import '../../app/route_registry.dart';
import '../../shared/widgets/widgets.dart';

class RoutePlaceholderPage extends StatelessWidget {
  const RoutePlaceholderPage({
    super.key,
    required this.copy,
    required this.route,
  });

  final AppCopy copy;
  final DesktopRouteDefinition route;

  @override
  Widget build(BuildContext context) {
    if (route.id == DesktopRouteId.media) {
      return _MediaPlaceholder(copy: copy, route: route);
    }
    return _GenericPlaceholder(copy: copy, route: route);
  }
}

class _MediaPlaceholder extends StatelessWidget {
  const _MediaPlaceholder({required this.copy, required this.route});

  final AppCopy copy;
  final DesktopRouteDefinition route;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmptyState(
            icon: route.icon,
            title: copy.routeLabel(route),
            description: copy.phaseNote,
          ),
          const SizedBox(height: 18),
          SegmentedTabs<String>(
            selected: 'camera',
            values: const ['camera', 'library', 'audio', 'bluetooth'],
            labelBuilder: (value) {
              return switch (value) {
                'camera' => '摄像头',
                'library' => '媒体库',
                'audio' => '音频',
                _ => '蓝牙',
              };
            },
            onChanged: (_) {},
          ),
          const SizedBox(height: 18),
          StatusPill(
            icon: Icons.videocam_off_outlined,
            label: copy.noNetworkTitle,
            value: copy.noNetworkDetail,
            tone: StatusTone.idle,
            expanded: true,
          ),
        ],
      ),
    );
  }
}

class _GenericPlaceholder extends StatelessWidget {
  const _GenericPlaceholder({required this.copy, required this.route});

  final AppCopy copy;
  final DesktopRouteDefinition route;

  @override
  Widget build(BuildContext context) {
    return AppPanel(
      child: EmptyState(
        icon: route.icon,
        title: copy.routeLabel(route),
        description: copy.phaseNote,
        action: ActionButton(
          icon: Icons.pending_actions_outlined,
          label: copy.placeholderAction,
          onPressed: null,
        ),
      ),
    );
  }
}
