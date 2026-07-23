import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum ConnectionAttemptStatus {
  idle,
  active,
  recovering,
  succeeded,
  timedOut,
  blocked,
  failed,
}

enum ConnectionStageStatus {
  pending,
  active,
  succeeded,
  timedOut,
  failed,
  blocked,
}

enum ConnectionStageId { livekit, edge, robotDiscovery, agent, daemon }

extension ConnectionStageIdWire on ConnectionStageId {
  String get wireName => switch (this) {
    ConnectionStageId.livekit => 'livekit',
    ConnectionStageId.edge => 'edge',
    ConnectionStageId.robotDiscovery => 'robot_discovery',
    ConnectionStageId.agent => 'agent',
    ConnectionStageId.daemon => 'daemon',
  };

  static ConnectionStageId? parse(Object? value) {
    final wire = value?.toString();
    for (final stage in ConnectionStageId.values) {
      if (stage.wireName == wire) return stage;
    }
    return null;
  }
}

class ConnectionStageSnapshot {
  const ConnectionStageSnapshot({
    required this.id,
    this.status = ConnectionStageStatus.pending,
    this.startedAt,
    this.completedAt,
    this.deadlineAt,
    this.errorCode,
    this.detail,
    this.evidence = const <String, Object?>{},
  });

  factory ConnectionStageSnapshot.fromJson(Map<String, Object?> json) {
    return ConnectionStageSnapshot(
      id: ConnectionStageIdWire.parse(json['id']) ?? ConnectionStageId.livekit,
      status: _stageStatusFromWire(json['status']),
      startedAt: DateTime.tryParse('${json['startedAt'] ?? ''}'),
      completedAt: DateTime.tryParse('${json['completedAt'] ?? ''}'),
      deadlineAt: DateTime.tryParse('${json['deadlineAt'] ?? ''}'),
      errorCode: _nonEmpty(json['errorCode']),
      detail: _nonEmpty(json['detail']),
      evidence: _record(json['evidence']) ?? const <String, Object?>{},
    );
  }

  final ConnectionStageId id;
  final ConnectionStageStatus status;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? deadlineAt;
  final String? errorCode;
  final String? detail;
  final Map<String, Object?> evidence;

  ConnectionStageSnapshot copyWith({
    ConnectionStageStatus? status,
    DateTime? startedAt,
    DateTime? completedAt,
    DateTime? deadlineAt,
    String? errorCode,
    String? detail,
    Map<String, Object?>? evidence,
    bool clearStartedAt = false,
    bool clearCompletedAt = false,
    bool clearDeadlineAt = false,
    bool clearError = false,
  }) {
    return ConnectionStageSnapshot(
      id: id,
      status: status ?? this.status,
      startedAt: clearStartedAt ? null : startedAt ?? this.startedAt,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      deadlineAt: clearDeadlineAt ? null : deadlineAt ?? this.deadlineAt,
      errorCode: clearError ? null : errorCode ?? this.errorCode,
      detail: clearError ? null : detail ?? this.detail,
      evidence: evidence ?? this.evidence,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id.wireName,
    'status': _stageStatusWire(status),
    'startedAt': startedAt?.toUtc().toIso8601String(),
    'completedAt': completedAt?.toUtc().toIso8601String(),
    'deadlineAt': deadlineAt?.toUtc().toIso8601String(),
    'errorCode': errorCode,
    'detail': detail,
    'evidence': evidence,
  };
}

class ConnectionAttemptSnapshot {
  const ConnectionAttemptSnapshot({
    required this.status,
    required this.stages,
    this.attemptId,
    this.hardwareId,
    this.networkFingerprint,
    this.startedAt,
    this.deadlineAt,
    this.recoveryDeadlineAt,
    this.failedStage,
    this.manualRetryRequired = false,
    this.errorCode,
    this.detail,
  });

  factory ConnectionAttemptSnapshot.idle() => ConnectionAttemptSnapshot(
    status: ConnectionAttemptStatus.idle,
    stages: _initialStages(),
  );

  factory ConnectionAttemptSnapshot.fromJson(Map<String, Object?> json) {
    final rawStages = json['stages'];
    final parsed = rawStages is List
        ? rawStages
              .map(_record)
              .whereType<Map<String, Object?>>()
              .map(ConnectionStageSnapshot.fromJson)
              .toList(growable: false)
        : const <ConnectionStageSnapshot>[];
    final byId = {for (final stage in parsed) stage.id: stage};
    return ConnectionAttemptSnapshot(
      status: _attemptStatusFromWire(json['state']),
      attemptId: _nonEmpty(json['attemptId']),
      hardwareId: _nonEmpty(json['hardwareId']),
      networkFingerprint: _nonEmpty(json['networkFingerprint']),
      startedAt: DateTime.tryParse('${json['startedAt'] ?? ''}'),
      deadlineAt: DateTime.tryParse('${json['deadlineAt'] ?? ''}'),
      recoveryDeadlineAt: DateTime.tryParse(
        '${json['recoveryDeadlineAt'] ?? ''}',
      ),
      failedStage: ConnectionStageIdWire.parse(json['failedStage']),
      manualRetryRequired: json['manualRetryRequired'] == true,
      errorCode: _nonEmpty(json['errorCode']),
      detail: _nonEmpty(json['detail']),
      stages: [
        for (final id in ConnectionStageId.values)
          byId[id] ?? ConnectionStageSnapshot(id: id),
      ],
    );
  }

  final ConnectionAttemptStatus status;
  final String? attemptId;
  final String? hardwareId;
  final String? networkFingerprint;
  final DateTime? startedAt;
  final DateTime? deadlineAt;
  final DateTime? recoveryDeadlineAt;
  final ConnectionStageId? failedStage;
  final bool manualRetryRequired;
  final String? errorCode;
  final String? detail;
  final List<ConnectionStageSnapshot> stages;

  bool get active =>
      status == ConnectionAttemptStatus.active ||
      status == ConnectionAttemptStatus.recovering;
  bool get terminal => const {
    ConnectionAttemptStatus.succeeded,
    ConnectionAttemptStatus.timedOut,
    ConnectionAttemptStatus.blocked,
    ConnectionAttemptStatus.failed,
  }.contains(status);
  int get completedStages => stages
      .where((stage) => stage.status == ConnectionStageStatus.succeeded)
      .length;
  ConnectionStageSnapshot stage(ConnectionStageId id) =>
      stages.firstWhere((stage) => stage.id == id);

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'state': _attemptStatusWire(status),
    'attemptId': attemptId,
    'hardwareId': hardwareId,
    'networkFingerprint': networkFingerprint,
    'startedAt': startedAt?.toUtc().toIso8601String(),
    'deadlineAt': deadlineAt?.toUtc().toIso8601String(),
    'recoveryDeadlineAt': recoveryDeadlineAt?.toUtc().toIso8601String(),
    'failedStage': failedStage?.wireName,
    'manualRetryRequired': manualRetryRequired,
    'errorCode': errorCode,
    'detail': detail,
    'stages': stages.map((stage) => stage.toJson()).toList(growable: false),
  };
}

abstract interface class ConnectionAttemptStore {
  Future<ConnectionAttemptSnapshot?> load();
  Future<void> save(ConnectionAttemptSnapshot snapshot);
}

class FileConnectionAttemptStore implements ConnectionAttemptStore {
  FileConnectionAttemptStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final root = Platform.environment['LOCALAPPDATA'];
    final base = root == null || root.trim().isEmpty
        ? Directory.current.path
        : root;
    return File(
      '$base${Platform.pathSeparator}ReachyMini${Platform.pathSeparator}state'
      '${Platform.pathSeparator}connection-attempt-v1.json',
    );
  }

  @override
  Future<ConnectionAttemptSnapshot?> load() async {
    if (!await _file.exists()) return null;
    try {
      final raw = jsonDecode(await _file.readAsString());
      final data = _record(raw);
      if (data == null || data['schemaVersion'] != 1) return null;
      return ConnectionAttemptSnapshot.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(ConnectionAttemptSnapshot snapshot) async {
    await _file.parent.create(recursive: true);
    final temp = File(
      '${_file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temp.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
    if (await _file.exists()) await _file.delete();
    await temp.rename(_file.path);
  }
}

class ConnectionAttemptController extends ChangeNotifier {
  ConnectionAttemptController({
    ConnectionAttemptStore? store,
    DateTime Function()? now,
    this.totalTimeout = const Duration(seconds: 90),
    this.recoveryTimeout = const Duration(seconds: 30),
    Map<ConnectionStageId, Duration>? stageTimeouts,
  }) : _store = store ?? FileConnectionAttemptStore(),
       _now = now ?? DateTime.now,
       stageTimeouts =
           stageTimeouts ??
           const {
             ConnectionStageId.livekit: Duration(seconds: 45),
             ConnectionStageId.edge: Duration(seconds: 30),
             ConnectionStageId.robotDiscovery: Duration(seconds: 10),
             ConnectionStageId.agent: Duration(seconds: 10),
             ConnectionStageId.daemon: Duration(seconds: 10),
           };

  final ConnectionAttemptStore _store;
  final DateTime Function() _now;
  final Duration totalTimeout;
  final Duration recoveryTimeout;
  final Map<ConnectionStageId, Duration> stageTimeouts;
  ConnectionAttemptSnapshot _state = ConnectionAttemptSnapshot.idle();
  Timer? _deadlineTimer;
  bool _disposed = false;

  ConnectionAttemptSnapshot get state => _state;

  Future<void> initialize() async {
    final restored = await _store.load();
    if (_disposed || restored == null) return;
    if (restored.active) {
      final activeStage = restored.stages
          .where((stage) => stage.status == ConnectionStageStatus.active)
          .map((stage) => stage.id)
          .firstOrNull;
      _state = _terminalSnapshot(
        restored,
        activeStage ?? restored.failedStage ?? ConnectionStageId.livekit,
        code: 'connection_manual_retry_required',
        detail: 'The previous connection attempt was interrupted.',
      );
      await _commit();
      return;
    }
    _state = restored;
    notifyListeners();
  }

  Future<void> begin({String? hardwareId, String? networkFingerprint}) async {
    final now = _now();
    _state = ConnectionAttemptSnapshot(
      status: ConnectionAttemptStatus.active,
      attemptId: _attemptId(now),
      hardwareId: hardwareId,
      networkFingerprint: networkFingerprint,
      startedAt: now,
      deadlineAt: now.add(totalTimeout),
      stages: _initialStages(),
    );
    await startStage(ConnectionStageId.livekit);
  }

  Future<void> beginRecovery(ConnectionStageId stage) async {
    if (_state.manualRetryRequired ||
        _state.status == ConnectionAttemptStatus.idle) {
      return;
    }
    final now = _now();
    _state = ConnectionAttemptSnapshot(
      status: ConnectionAttemptStatus.recovering,
      attemptId: _state.attemptId ?? _attemptId(now),
      hardwareId: _state.hardwareId,
      networkFingerprint: _state.networkFingerprint,
      startedAt: _state.startedAt ?? now,
      deadlineAt: now.add(recoveryTimeout),
      recoveryDeadlineAt: now.add(recoveryTimeout),
      failedStage: stage,
      stages: _resetFrom(_state.stages, stage),
    );
    await startStage(stage);
  }

  Future<void> retryFrom(ConnectionStageId stage) async {
    final now = _now();
    _state = ConnectionAttemptSnapshot(
      status: ConnectionAttemptStatus.active,
      attemptId: _attemptId(now),
      hardwareId: _state.hardwareId,
      networkFingerprint: _state.networkFingerprint,
      startedAt: now,
      deadlineAt: now.add(totalTimeout),
      failedStage: null,
      manualRetryRequired: false,
      stages: _resetFrom(_state.stages, stage),
    );
    await startStage(stage);
  }

  Future<void> startStage(ConnectionStageId id) async {
    if (!_state.active) return;
    final now = _now();
    final globalDeadline = _state.deadlineAt ?? now.add(totalTimeout);
    final localDeadline = now.add(stageTimeouts[id] ?? totalTimeout);
    final deadline = localDeadline.isBefore(globalDeadline)
        ? localDeadline
        : globalDeadline;
    _state = _copyAttempt(
      _state,
      stages: _replaceStage(
        _state.stages,
        id,
        (stage) => stage.copyWith(
          status: ConnectionStageStatus.active,
          startedAt: now,
          deadlineAt: deadline,
          clearCompletedAt: true,
          clearError: true,
        ),
      ),
    );
    await _commit();
  }

  Future<void> succeedStage(
    ConnectionStageId id, {
    Map<String, Object?> evidence = const <String, Object?>{},
  }) async {
    if (!_state.active) return;
    final now = _now();
    final stages = _replaceStage(
      _state.stages,
      id,
      (stage) => stage.copyWith(
        status: ConnectionStageStatus.succeeded,
        completedAt: now,
        evidence: evidence,
        clearDeadlineAt: true,
        clearError: true,
      ),
    );
    final complete = id == ConnectionStageId.daemon;
    _state = _copyAttempt(
      _state,
      status: complete ? ConnectionAttemptStatus.succeeded : _state.status,
      stages: stages,
      manualRetryRequired: false,
      clearFailure: complete,
      clearRecoveryDeadline: complete,
      hardwareId: id == ConnectionStageId.robotDiscovery
          ? _nonEmpty(evidence['hardwareId'])
          : null,
      networkFingerprint: id == ConnectionStageId.robotDiscovery
          ? _nonEmpty(evidence['networkFingerprint'])
          : null,
    );
    await _commit();
  }

  Future<void> failStage(
    ConnectionStageId id, {
    required String code,
    String? detail,
    bool timedOut = false,
    bool blocked = false,
  }) async {
    if (!_state.active) return;
    final stageStatus = blocked
        ? ConnectionStageStatus.blocked
        : timedOut
        ? ConnectionStageStatus.timedOut
        : ConnectionStageStatus.failed;
    final attemptStatus = blocked
        ? ConnectionAttemptStatus.blocked
        : timedOut
        ? ConnectionAttemptStatus.timedOut
        : ConnectionAttemptStatus.failed;
    final now = _now();
    _state = _copyAttempt(
      _state,
      status: attemptStatus,
      failedStage: id,
      manualRetryRequired: true,
      errorCode: code,
      detail: detail,
      stages: _replaceStage(
        _state.stages,
        id,
        (stage) => stage.copyWith(
          status: stageStatus,
          completedAt: now,
          errorCode: code,
          detail: detail,
          clearDeadlineAt: true,
        ),
      ),
    );
    await _commit();
  }

  Future<void> setIdle() async {
    _state = ConnectionAttemptSnapshot.idle();
    await _commit();
  }

  bool allows(ConnectionStageId requiredStage) {
    if (!_state.manualRetryRequired) return true;
    final failed = _state.failedStage;
    if (failed == null) return false;
    return requiredStage.index < failed.index;
  }

  Map<String, Object?> diagnosticJson() => _state.toJson();

  ConnectionAttemptSnapshot _terminalSnapshot(
    ConnectionAttemptSnapshot source,
    ConnectionStageId stage, {
    required String code,
    required String detail,
  }) {
    final now = _now();
    return _copyAttempt(
      source,
      status: ConnectionAttemptStatus.timedOut,
      failedStage: stage,
      manualRetryRequired: true,
      errorCode: code,
      detail: detail,
      stages: _replaceStage(
        source.stages,
        stage,
        (value) => value.copyWith(
          status: ConnectionStageStatus.timedOut,
          completedAt: now,
          errorCode: code,
          detail: detail,
          clearDeadlineAt: true,
        ),
      ),
    );
  }

  Future<void> _commit() async {
    _scheduleDeadline();
    if (!_disposed) notifyListeners();
    await _store.save(_state);
  }

  void _scheduleDeadline() {
    _deadlineTimer?.cancel();
    if (!_state.active) return;
    final activeStage = _state.stages
        .where((stage) => stage.status == ConnectionStageStatus.active)
        .firstOrNull;
    final deadlines = [
      _state.deadlineAt,
      activeStage?.deadlineAt,
    ].whereType<DateTime>().toList(growable: false);
    if (deadlines.isEmpty) return;
    deadlines.sort();
    final delay = deadlines.first.difference(_now());
    _deadlineTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      unawaited(_expireIfNeeded());
    });
  }

  Future<void> _expireIfNeeded() async {
    if (_disposed || !_state.active) return;
    final now = _now();
    final activeStage = _state.stages
        .where((stage) => stage.status == ConnectionStageStatus.active)
        .firstOrNull;
    final stage = activeStage?.id ?? _state.failedStage;
    final expired =
        (_state.deadlineAt != null && !now.isBefore(_state.deadlineAt!)) ||
        (activeStage?.deadlineAt != null &&
            !now.isBefore(activeStage!.deadlineAt!));
    if (!expired || stage == null) {
      _scheduleDeadline();
      return;
    }
    await failStage(
      stage,
      code: _timeoutCode(stage),
      detail: 'Connection stage ${stage.wireName} exceeded its deadline.',
      timedOut: true,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _deadlineTimer?.cancel();
    super.dispose();
  }
}

List<ConnectionStageSnapshot> _initialStages() => [
  for (final id in ConnectionStageId.values) ConnectionStageSnapshot(id: id),
];

List<ConnectionStageSnapshot> _resetFrom(
  List<ConnectionStageSnapshot> source,
  ConnectionStageId from,
) => [
  for (final stage in source)
    if (stage.id.index < from.index &&
        stage.status == ConnectionStageStatus.succeeded)
      stage
    else if (stage.id.index < from.index)
      stage.copyWith(status: ConnectionStageStatus.pending, clearError: true)
    else
      ConnectionStageSnapshot(id: stage.id),
];

List<ConnectionStageSnapshot> _replaceStage(
  List<ConnectionStageSnapshot> source,
  ConnectionStageId id,
  ConnectionStageSnapshot Function(ConnectionStageSnapshot) update,
) => [for (final stage in source) stage.id == id ? update(stage) : stage];

ConnectionAttemptSnapshot _copyAttempt(
  ConnectionAttemptSnapshot source, {
  ConnectionAttemptStatus? status,
  List<ConnectionStageSnapshot>? stages,
  ConnectionStageId? failedStage,
  bool? manualRetryRequired,
  String? errorCode,
  String? detail,
  bool clearFailure = false,
  bool clearRecoveryDeadline = false,
  String? hardwareId,
  String? networkFingerprint,
}) => ConnectionAttemptSnapshot(
  status: status ?? source.status,
  stages: stages ?? source.stages,
  attemptId: source.attemptId,
  hardwareId: hardwareId ?? source.hardwareId,
  networkFingerprint: networkFingerprint ?? source.networkFingerprint,
  startedAt: source.startedAt,
  deadlineAt: source.deadlineAt,
  recoveryDeadlineAt: clearRecoveryDeadline ? null : source.recoveryDeadlineAt,
  failedStage: clearFailure ? null : failedStage ?? source.failedStage,
  manualRetryRequired: manualRetryRequired ?? source.manualRetryRequired,
  errorCode: clearFailure ? null : errorCode ?? source.errorCode,
  detail: clearFailure ? null : detail ?? source.detail,
);

String _attemptId(DateTime now) =>
    '${now.toUtc().microsecondsSinceEpoch}-${pid.toRadixString(16)}';

String _timeoutCode(ConnectionStageId stage) => switch (stage) {
  ConnectionStageId.livekit => 'backend_livekit_connection_timeout',
  ConnectionStageId.edge => 'backend_edge_connection_timeout',
  ConnectionStageId.robotDiscovery => 'robot_discovery_timeout',
  ConnectionStageId.agent => 'agent_connection_timeout',
  ConnectionStageId.daemon => 'daemon_connection_timeout',
};

String _attemptStatusWire(ConnectionAttemptStatus status) => switch (status) {
  ConnectionAttemptStatus.timedOut => 'timed_out',
  _ => status.name,
};

ConnectionAttemptStatus _attemptStatusFromWire(Object? value) =>
    switch (value?.toString()) {
      'active' => ConnectionAttemptStatus.active,
      'recovering' => ConnectionAttemptStatus.recovering,
      'succeeded' => ConnectionAttemptStatus.succeeded,
      'timed_out' => ConnectionAttemptStatus.timedOut,
      'blocked' => ConnectionAttemptStatus.blocked,
      'failed' => ConnectionAttemptStatus.failed,
      _ => ConnectionAttemptStatus.idle,
    };

String _stageStatusWire(ConnectionStageStatus status) => switch (status) {
  ConnectionStageStatus.timedOut => 'timed_out',
  _ => status.name,
};

ConnectionStageStatus _stageStatusFromWire(Object? value) =>
    switch (value?.toString()) {
      'active' => ConnectionStageStatus.active,
      'succeeded' => ConnectionStageStatus.succeeded,
      'timed_out' => ConnectionStageStatus.timedOut,
      'failed' => ConnectionStageStatus.failed,
      'blocked' => ConnectionStageStatus.blocked,
      _ => ConnectionStageStatus.pending,
    };

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
