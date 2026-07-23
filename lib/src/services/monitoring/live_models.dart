import 'dart:convert';

enum LiveTopic {
  robot('robot'),
  look('look'),
  system('system'),
  stats('stats'),
  processes('processes'),
  media('media'),
  camera('camera'),
  moves('moves'),
  apps('apps'),
  bluetooth('bluetooth'),
  audio('audio'),
  events('events'),
  visionMetadata('vision-metadata');

  const LiveTopic(this.value);

  final String value;

  static LiveTopic? fromValue(Object? value) {
    if (value == null) return null;
    final normalized = value.toString().trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final topic in LiveTopic.values) {
      if (topic.value == normalized || topic.name.toLowerCase() == normalized) {
        return topic;
      }
    }
    return null;
  }
}

enum LiveConnectionStatus {
  idle,
  connecting,
  live,
  fallback,
  offline,
  error,
  timedOut,
}

class LiveConnectionState {
  const LiveConnectionState({
    required this.status,
    this.topics = const <LiveTopic>{},
    this.connectedAt,
    this.lastMessageAt,
    this.errorDetail,
    this.reconnectAttempts = 0,
  });

  factory LiveConnectionState.idle() {
    return const LiveConnectionState(status: LiveConnectionStatus.idle);
  }

  final LiveConnectionStatus status;
  final Set<LiveTopic> topics;
  final DateTime? connectedAt;
  final DateTime? lastMessageAt;
  final String? errorDetail;
  final int reconnectAttempts;

  bool get isLive => status == LiveConnectionStatus.live;

  LiveConnectionState copyWith({
    LiveConnectionStatus? status,
    Set<LiveTopic>? topics,
    DateTime? connectedAt,
    DateTime? lastMessageAt,
    String? errorDetail,
    int? reconnectAttempts,
    bool clearError = false,
  }) {
    return LiveConnectionState(
      status: status ?? this.status,
      topics: topics ?? this.topics,
      connectedAt: connectedAt ?? this.connectedAt,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      errorDetail: clearError ? null : errorDetail ?? this.errorDetail,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
    );
  }
}

class LiveEventEnvelope {
  const LiveEventEnvelope({
    required this.raw,
    this.topic,
    this.type,
    this.payload,
    this.timestamp,
  });

  final Object? raw;
  final LiveTopic? topic;
  final String? type;
  final Object? payload;
  final DateTime? timestamp;
}

LiveEventEnvelope? parseLiveEventEnvelope(Object? value) {
  final raw = _decodeIfNeeded(value);
  final record = _record(raw);
  if (record == null) return null;

  final topic = LiveTopic.fromValue(record['topic'] ?? record['channel']);
  final type = _stringValue(record['type'] ?? record['event']);
  final timestamp = _readTimestamp(record);
  final payload = _payloadFrom(record);

  return LiveEventEnvelope(
    raw: raw,
    topic: topic,
    type: type,
    payload: payload,
    timestamp: timestamp,
  );
}

String encodeLiveTopics(Iterable<LiveTopic> topics) {
  final topicSet = topics.toSet();
  return LiveTopic.values
      .where(topicSet.contains)
      .map((topic) => topic.value)
      .join(',');
}

Object? _decodeIfNeeded(Object? value) {
  if (value is! String) return value;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  try {
    return jsonDecode(trimmed);
  } on FormatException {
    return null;
  }
}

Object? _payloadFrom(Map<String, Object?> record) {
  final firstLayer = record.containsKey('payload')
      ? record['payload']
      : record.containsKey('data')
      ? record['data']
      : record.containsKey('snapshot')
      ? record['snapshot']
      : record;
  final nested = _record(firstLayer);
  if (nested == null) return firstLayer;
  if (nested.containsKey('snapshot')) return nested['snapshot'];
  if (nested.containsKey('payload') && nested.length == 1) {
    return nested['payload'];
  }
  if (nested.containsKey('data') && nested.length == 1) return nested['data'];
  return firstLayer;
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _stringValue(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _readTimestamp(Map<String, Object?> record) {
  final value = record['timestamp'] ?? record['time'] ?? record['ts'];
  if (value is int) return _dateFromNumber(value);
  if (value is double && value.isFinite) return _dateFromNumber(value.round());
  if (value is String) return DateTime.tryParse(value);
  return null;
}

DateTime _dateFromNumber(int value) {
  final milliseconds = value < 100000000000 ? value * 1000 : value;
  return DateTime.fromMillisecondsSinceEpoch(milliseconds);
}
