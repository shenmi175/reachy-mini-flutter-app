import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/app/route_registry.dart';
import 'package:reachy_mini_flutter/src/features/monitoring/live_topic_selection.dart';
import 'package:reachy_mini_flutter/src/services/monitoring/live_models.dart';

void main() {
  test('encodes live topics in stable enum order', () {
    expect(
      encodeLiveTopics({LiveTopic.moves, LiveTopic.robot, LiveTopic.system}),
      'robot,system,moves',
    );
  });

  test('parses string live envelope with topic and payload', () {
    final envelope = parseLiveEventEnvelope(
      '{"topic":"robot","type":"update","payload":{"state":"running"}}',
    );

    expect(envelope, isNotNull);
    expect(envelope!.topic, LiveTopic.robot);
    expect(envelope.type, 'update');
    expect(envelope.payload, {'state': 'running'});
  });

  test('parses channel/event and unwraps data snapshot', () {
    final envelope = parseLiveEventEnvelope({
      'channel': 'system',
      'event': 'snapshot',
      'timestamp': '2026-06-26T10:00:00Z',
      'data': {
        'snapshot': {
          'system': {'cpu': 0.2},
        },
      },
    });

    expect(envelope, isNotNull);
    expect(envelope!.topic, LiveTopic.system);
    expect(envelope.type, 'snapshot');
    expect(envelope.timestamp, DateTime.parse('2026-06-26T10:00:00Z'));
    expect(envelope.payload, {
      'system': {'cpu': 0.2},
    });
  });

  test('invalid live payloads are ignored', () {
    expect(parseLiveEventEnvelope('not json'), isNull);
    expect(parseLiveEventEnvelope(['robot']), isNull);
  });

  test('selects topics by active route', () {
    expect(topicsForRoute(DesktopRouteId.overview), {
      LiveTopic.robot,
      LiveTopic.media,
      LiveTopic.moves,
    });
    expect(topicsForRoute(DesktopRouteId.motors), {
      LiveTopic.robot,
    });
    expect(topicsForRoute(DesktopRouteId.media), {
      LiveTopic.robot,
      LiveTopic.media,
      LiveTopic.bluetooth,
      LiveTopic.audio,
    });
  });
}
