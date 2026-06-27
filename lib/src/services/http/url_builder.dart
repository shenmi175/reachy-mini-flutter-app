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
    EndpointSource.daemon => daemonHttpUri(config, spec.path),
    EndpointSource.testbench => testbenchHttpUri(config, spec.path),
  };
}

Uri agentHttpUri(AppConfig config, String path) {
  return buildServiceUri(config.agentBaseUrl, path);
}

Uri daemonHttpUri(AppConfig config, String path) {
  return buildServiceUri(config.daemonBaseUrl, path);
}

Uri testbenchHttpUri(AppConfig config, String path) {
  return buildServiceUri(config.testbenchBaseUrl, path);
}

Uri buildServiceUri(String baseUrl, String path) {
  return Uri.parse('${trimBaseUrl(baseUrl)}${normalizeEndpointPath(path)}');
}

Uri agentWebSocketUri(
  AppConfig config,
  String path, {
  Map<String, String>? queryParameters,
}) {
  final base = Uri.parse(trimBaseUrl(config.agentBaseUrl));
  final basePath = base.path.replaceAll(RegExp(r'/+$'), '');
  final wsPath = '$basePath${normalizeEndpointPath(path)}';
  return base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws',
    path: wsPath,
    queryParameters: queryParameters == null || queryParameters.isEmpty
        ? null
        : queryParameters,
  );
}
