enum EventLogLevel { info, warn, error }

class EventLogEntry {
  const EventLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.message,
    this.tags = const [],
  });

  final int id;
  final DateTime timestamp;
  final EventLogLevel level;
  final String message;
  final List<String> tags;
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
    DateTime? timestamp,
    List<String> tags = const [],
  }) {
    final entry = EventLogEntry(
      id: _nextId++,
      timestamp: timestamp ?? DateTime.now(),
      level: level,
      message: message,
      tags: List.unmodifiable(tags),
    );
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    return entry;
  }

  EventLogEntry info(String message, {List<String> tags = const []}) {
    return add(EventLogLevel.info, message, tags: tags);
  }

  EventLogEntry warn(String message, {List<String> tags = const []}) {
    return add(EventLogLevel.warn, message, tags: tags);
  }

  EventLogEntry error(String message, {List<String> tags = const []}) {
    return add(EventLogLevel.error, message, tags: tags);
  }

  void clear() {
    _entries.clear();
  }
}
