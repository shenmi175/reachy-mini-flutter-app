import '../../core/config/app_config.dart';
import '../endpoints/endpoint_spec.dart';

String trimBaseUrl(String value) {
  return value.trim().replaceAll(RegExp(r'/+$'), '');
}

String normalizeEndpointPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return '/';
  return trimmed.startsWith('/') ? trimmed : '/$trimmed';
}

String robotHostFromUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasAuthority) return '';
  return uri.host;
}

Uri buildEndpointUri(AppConfig config, EndpointSpec spec) {
  return switch (spec.source) {
    EndpointSource.agent => agentHttpUri(config, spec.path),
    EndpointSource.edge => edgeHttpUri(config, spec.path),
    EndpointSource.daemon => daemonHttpUri(config, spec.path),
  };
}

Uri agentHttpUri(AppConfig config, String path) {
  return buildServiceUri(
    config.edgeBaseUrl,
    '/api/v1/robot/agent${normalizeEndpointPath(path)}',
  );
}

Uri edgeHttpUri(AppConfig config, String path) {
  return buildServiceUri(config.edgeBaseUrl, path);
}

Uri daemonHttpUri(AppConfig config, String path) {
  return buildServiceUri(
    config.edgeBaseUrl,
    '/api/v1/robot/daemon${normalizeEndpointPath(path)}',
  );
}

Uri buildServiceUri(String baseUrl, String path) {
  return Uri.parse('${trimBaseUrl(baseUrl)}${normalizeEndpointPath(path)}');
}

Uri agentWebSocketUri(
  AppConfig config,
  String path, {
  Map<String, String>? queryParameters,
}) {
  final base = Uri.parse(trimBaseUrl(config.edgeBaseUrl));
  final basePath = base.path.replaceAll(RegExp(r'/+$'), '');
  final wsPath =
      '$basePath/api/v1/robot/agent${normalizeEndpointPath(path)}';
  return base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws',
    path: wsPath,
    queryParameters: queryParameters == null || queryParameters.isEmpty
        ? null
        : queryParameters,
  );
}
