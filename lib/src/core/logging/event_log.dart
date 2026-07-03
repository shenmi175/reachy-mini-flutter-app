import 'dart:convert';

enum EventLogLevel { info, warn, error }

enum EventLogDomain { app, machine }

class EventLogEntry {
  const EventLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.message,
    this.domain = EventLogDomain.app,
    this.source,
    this.category,
    this.requestId,
    this.commandId,
    this.state,
    this.parameters = const <String, Object?>{},
    this.tags = const [],
    this.details = const <String, Object?>{},
  });

  final int id;
  final DateTime timestamp;
  final EventLogLevel level;
  final String message;
  final EventLogDomain domain;
  final String? source;
  final String? category;
  final String? requestId;
  final String? commandId;
  final String? state;
  final Map<String, Object?> parameters;
  final List<String> tags;
  final Map<String, Object?> details;
}

class EventLogStats {
  const EventLogStats({
    required this.total,
    required this.info,
    required this.warn,
    required this.error,
  });

  final int total;
  final int info;
  final int warn;
  final int error;
}

class EventLogController {
  EventLogController({this.maxEntries = 500});

  final int maxEntries;
  final List<EventLogEntry> _entries = [];
  int _nextId = 1;

  List<EventLogEntry> get entries => List.unmodifiable(_entries);

  EventLogStats get stats {
    var info = 0;
    var warn = 0;
    var error = 0;
    for (final entry in _entries) {
      switch (entry.level) {
        case EventLogLevel.info:
          info += 1;
        case EventLogLevel.warn:
          warn += 1;
        case EventLogLevel.error:
          error += 1;
      }
    }
    return EventLogStats(
      total: _entries.length,
      info: info,
      warn: warn,
      error: error,
    );
  }

  EventLogEntry add(
    EventLogLevel level,
    String message, {
    EventLogDomain domain = EventLogDomain.app,
    DateTime? timestamp,
    String? source,
    String? category,
    String? requestId,
    String? commandId,
    String? state,
    Map<String, Object?> parameters = const <String, Object?>{},
    List<String> tags = const [],
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    final entry = EventLogEntry(
      id: _nextId++,
      timestamp: timestamp ?? DateTime.now(),
      level: level,
      message: message,
      domain: domain,
      source: source,
      category: category,
      requestId: requestId,
      commandId: commandId,
      state: state,
      parameters: Map.unmodifiable(_normalizeDetails(parameters)),
      tags: List.unmodifiable(tags),
      details: Map.unmodifiable(_normalizeDetails(details)),
    );
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    return entry;
  }

  EventLogEntry info(
    String message, {
    EventLogDomain domain = EventLogDomain.app,
    DateTime? timestamp,
    String? source,
    String? category,
    String? requestId,
    String? commandId,
    String? state,
    Map<String, Object?> parameters = const <String, Object?>{},
    List<String> tags = const [],
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    return add(
      EventLogLevel.info,
      message,
      domain: domain,
      timestamp: timestamp,
      source: source,
      category: category,
      requestId: requestId,
      commandId: commandId,
      state: state,
      parameters: parameters,
      tags: tags,
      details: details,
    );
  }

  EventLogEntry warn(
    String message, {
    EventLogDomain domain = EventLogDomain.app,
    DateTime? timestamp,
    String? source,
    String? category,
    String? requestId,
    String? commandId,
    String? state,
    Map<String, Object?> parameters = const <String, Object?>{},
    List<String> tags = const [],
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    return add(
      EventLogLevel.warn,
      message,
      domain: domain,
      timestamp: timestamp,
      source: source,
      category: category,
      requestId: requestId,
      commandId: commandId,
      state: state,
      parameters: parameters,
      tags: tags,
      details: details,
    );
  }

  EventLogEntry error(
    String message, {
    EventLogDomain domain = EventLogDomain.app,
    DateTime? timestamp,
    String? source,
    String? category,
    String? requestId,
    String? commandId,
    String? state,
    Map<String, Object?> parameters = const <String, Object?>{},
    List<String> tags = const [],
    Map<String, Object?> details = const <String, Object?>{},
  }) {
    return add(
      EventLogLevel.error,
      message,
      domain: domain,
      timestamp: timestamp,
      source: source,
      category: category,
      requestId: requestId,
      commandId: commandId,
      state: state,
      parameters: parameters,
      tags: tags,
      details: details,
    );
  }

  List<EventLogEntry> filter({
    EventLogLevel? level,
    String query = '',
    List<String> tags = const [],
  }) {
    return filterEventEntries(_entries, level: level, query: query, tags: tags);
  }

  String exportText(Iterable<EventLogEntry> events) {
    return events.map(formatEntry).join('\n');
  }

  void clear() {
    _entries.clear();
  }
}

List<EventLogEntry> filterEventEntries(
  Iterable<EventLogEntry> entries, {
  EventLogLevel? level,
  String query = '',
  List<String> tags = const [],
}) {
  final normalizedQuery = query.trim().toLowerCase();
  final normalizedTags = tags.map((tag) => tag.toLowerCase()).toSet();
  return entries
      .where((entry) {
        if (level != null && entry.level != level) return false;
        if (normalizedTags.isNotEmpty) {
          final entryTags = entry.tags.map((tag) => tag.toLowerCase()).toSet();
          if (!normalizedTags.every(entryTags.contains)) return false;
        }
        if (normalizedQuery.isEmpty) return true;
        final haystack = [
          entry.message,
          entry.domain.name,
          entry.source ?? '',
          entry.category ?? '',
          entry.requestId ?? '',
          entry.commandId ?? '',
          entry.state ?? '',
          entry.tags.join(' '),
          compactDetails(entry.parameters),
          compactDetails(entry.details),
        ].join(' ').toLowerCase();
        return haystack.contains(normalizedQuery);
      })
      .toList(growable: false);
}

String formatEntry(EventLogEntry entry) {
  final tags = entry.tags.isEmpty ? '' : ' [${entry.tags.join(',')}]';
  final ids = [
    if (entry.commandId != null) 'command=${entry.commandId}',
    if (entry.requestId != null) 'request=${entry.requestId}',
    if (entry.source != null) 'source=${entry.source}',
  ].join(' ');
  final details = entry.details.isEmpty
      ? ''
      : ' ${compactDetails(entry.details, maxChars: 2000)}';
  return '${entry.timestamp.toIso8601String()} '
      '${entry.level.name.toUpperCase()} ${entry.domain.name}$tags '
      '${ids.isEmpty ? '' : '$ids '}${entry.message}$details';
}

String compactDetails(Object? value, {int maxChars = 600}) {
  if (value == null) return '';
  String text;
  try {
    text = const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    text = value.toString();
  }
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars)}...';
}

Map<String, Object?> _normalizeDetails(Map<String, Object?> details) {
  return {
    for (final entry in details.entries)
      if (entry.value != null) entry.key: _normalizeValue(entry.value),
  };
}

Object? _normalizeValue(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  if (value is DateTime) return value.toIso8601String();
  if (value is Iterable) return value.map(_normalizeValue).toList();
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _normalizeValue(entry.value),
    };
  }
  return value.toString();
}
