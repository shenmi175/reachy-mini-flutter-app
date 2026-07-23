import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/endpoints/endpoint_catalog.dart';
import 'package:reachy_mini_flutter/src/services/http/url_builder.dart';

void main() {
  test('builds endpoint URLs with trimmed base URLs and normalized paths', () {
    final config = defaultAppConfig.copyWith(
      edgeBaseUrl: 'http://127.0.0.1:8050///',
    );

    expect(
      agentHttpUri(config, 'api/v2/health').toString(),
      'http://127.0.0.1:8050/api/v1/robot/agent/api/v2/health',
    );
    expect(
      buildEndpointUri(config, endpointById('daemon.status')).toString(),
      'http://127.0.0.1:8050/api/v1/robot/daemon/api/daemon/status',
    );
  });

  test('builds agent WebSocket URLs through Edge', () {
    final config = defaultAppConfig.copyWith(
      edgeBaseUrl: 'https://edge.local:8050/base/',
    );

    expect(
      agentWebSocketUri(
        config,
        AgentEndpoints.wsLive,
        queryParameters: {'topics': 'health,motors'},
      ).toString(),
      'wss://edge.local:8050/base/api/v1/robot/agent/ws/v2/live?topics=health%2Cmotors',
    );
  });

  test('builds encoded operation status paths', () {
    expect(
      AgentEndpoints.operationStatus('op/id 1'),
      '/api/v2/operations/op%2Fid%201',
    );
  });

  test('extracts host from valid URLs only', () {
    expect(robotHostFromUrl(defaultAppConfig.edgeBaseUrl), '127.0.0.1');
    expect(robotHostFromUrl('not a url'), '');
  });
}
