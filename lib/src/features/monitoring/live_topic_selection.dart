import '../../app/route_registry.dart';
import '../../services/monitoring/live_models.dart';

Set<LiveTopic> topicsForRoute(DesktopRouteId route) {
  final topics = <LiveTopic>{LiveTopic.robot, LiveTopic.system};
  switch (route) {
    case DesktopRouteId.overview:
      topics.addAll({LiveTopic.media, LiveTopic.moves});
    case DesktopRouteId.trends:
      topics.addAll({LiveTopic.stats, LiveTopic.processes});
    case DesktopRouteId.motors:
      break;
    case DesktopRouteId.moves:
      topics.addAll({LiveTopic.moves, LiveTopic.look});
    case DesktopRouteId.media:
      topics.addAll({LiveTopic.media, LiveTopic.camera, LiveTopic.audio});
    case DesktopRouteId.apps:
      topics.add(LiveTopic.apps);
    case DesktopRouteId.diagnostics:
      topics.add(LiveTopic.events);
    case DesktopRouteId.files:
    case DesktopRouteId.nas:
    case DesktopRouteId.settings:
      break;
  }
  return topics;
}
