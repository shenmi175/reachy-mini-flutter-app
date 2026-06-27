import 'package:flutter/material.dart';

enum DesktopRouteGroup { monitor, control, resources, system }

enum DesktopRouteId {
  overview,
  trends,
  diagnostics,
  motors,
  moves,
  media,
  files,
  apps,
  nas,
  settings,
}

class DesktopRouteDefinition {
  const DesktopRouteDefinition({
    required this.id,
    required this.group,
    required this.zhLabel,
    required this.enLabel,
    required this.icon,
  });

  final DesktopRouteId id;
  final DesktopRouteGroup group;
  final String zhLabel;
  final String enLabel;
  final IconData icon;

  String get value => id.name;
}

const desktopRoutes = <DesktopRouteDefinition>[
  DesktopRouteDefinition(
    id: DesktopRouteId.overview,
    group: DesktopRouteGroup.monitor,
    zhLabel: '总览',
    enLabel: 'Overview',
    icon: Icons.speed_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.trends,
    group: DesktopRouteGroup.monitor,
    zhLabel: '趋势',
    enLabel: 'Trends',
    icon: Icons.show_chart_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.diagnostics,
    group: DesktopRouteGroup.monitor,
    zhLabel: '诊断',
    enLabel: 'Diagnostics',
    icon: Icons.fact_check_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.motors,
    group: DesktopRouteGroup.control,
    zhLabel: '电机',
    enLabel: 'Motors',
    icon: Icons.shield_outlined,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.moves,
    group: DesktopRouteGroup.control,
    zhLabel: '动作',
    enLabel: 'Moves',
    icon: Icons.play_arrow_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.media,
    group: DesktopRouteGroup.control,
    zhLabel: '媒体',
    enLabel: 'Media',
    icon: Icons.photo_camera_outlined,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.files,
    group: DesktopRouteGroup.resources,
    zhLabel: '文件',
    enLabel: 'Files',
    icon: Icons.folder_open_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.apps,
    group: DesktopRouteGroup.resources,
    zhLabel: 'App',
    enLabel: 'App',
    icon: Icons.apps_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.nas,
    group: DesktopRouteGroup.resources,
    zhLabel: 'NAS',
    enLabel: 'NAS',
    icon: Icons.storage_rounded,
  ),
  DesktopRouteDefinition(
    id: DesktopRouteId.settings,
    group: DesktopRouteGroup.system,
    zhLabel: '设置',
    enLabel: 'Settings',
    icon: Icons.settings_rounded,
  ),
];

DesktopRouteDefinition desktopRouteById(DesktopRouteId id) {
  return desktopRoutes.firstWhere((route) => route.id == id);
}
