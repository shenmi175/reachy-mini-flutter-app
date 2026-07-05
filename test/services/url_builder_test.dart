import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/config/app_config.dart';
import 'package:reachy_mini_flutter/src/services/endpoints/endpoint_catalog.dart';
import 'package:reachy_mini_flutter/src/services/http/url_builder.dart';

void main() {
  test('builds endpoint URLs with trimmed base URLs and normalized paths', () {
    final config = defaultAppConfig.copyWith(
      agentBaseUrl: 'http://192.168.1.108:8044///',
    );

    expect(
      agentHttpUri(config, 'api/v2/health').toString(),
      'http://192.168.1.108:8044/api/v2/health',
    );
    expect(
      buildEndpointUri(config, endpointById('daemon.status')).toString(),
      'http://192.168.1.108:8000/api/daemon/status',
    );
  });

  test('builds agent WebSocket URLs from the agent HTTP base', () {
    final config = defaultAppConfig.copyWith(
      agentBaseUrl: 'https://reachy.local:8044/base/',
    );

    expect(
      agentWebSocketUri(
        config,
        AgentEndpoints.wsLive,
        queryParameters: {'topics': 'health,motors'},
      ).toString(),
      'wss://reachy.local:8044/base/ws/v2/live?topics=health%2Cmotors',
    );
  });

  test('builds encoded operation status paths', () {
    expect(
      AgentEndpoints.operationStatus('op/id 1'),
      '/api/v2/operations/op%2Fid%201',
    );
  });

  test('extracts robot host from valid URLs only', () {
    expect(robotHostFromUrl(defaultAppConfig.agentBaseUrl), '192.168.1.108');
    expect(robotHostFromUrl('not a url'), '');
  });
}
