import 'edge_service_recovery_stub.dart'
    if (dart.library.io) 'edge_service_recovery_io.dart'
    as implementation;

class EdgeServiceStartResult {
  const EdgeServiceStartResult({
    required this.ok,
    required this.code,
    required this.message,
    this.detail,
    this.completed = true,
    this.operationId,
    this.attached = false,
  });

  final bool ok;
  final String code;
  final String message;
  final String? detail;
  final bool completed;
  final String? operationId;
  final bool attached;
}

class BackendOperationSnapshot {
  const BackendOperationSnapshot({
    this.id,
    this.command,
    this.state,
    this.phase,
    this.ownerPid,
    this.startedAt,
    this.lastHeartbeatAt,
    this.deadlineAt,
    this.attached = false,
  });

  factory BackendOperationSnapshot.fromJson(Map<String, Object?> json) =>
      BackendOperationSnapshot(
        id: json['id']?.toString(),
        command: json['command']?.toString(),
        state: json['state']?.toString(),
        phase: json['phase']?.toString(),
        ownerPid: int.tryParse('${json['ownerPid']}'),
        startedAt: DateTime.tryParse('${json['startedAt']}'),
        lastHeartbeatAt: DateTime.tryParse('${json['lastHeartbeatAt']}'),
        deadlineAt: DateTime.tryParse('${json['deadlineAt']}'),
        attached: json['attached'] == true,
      );

  final String? id;
  final String? command;
  final String? state;
  final String? phase;
  final int? ownerPid;
  final DateTime? startedAt;
  final DateTime? lastHeartbeatAt;
  final DateTime? deadlineAt;
  final bool attached;

  bool get active =>
      state == 'running' &&
      (deadlineAt == null || DateTime.now().isBefore(deadlineAt!.toLocal()));
}

class BackendControllerSnapshot {
  const BackendControllerSnapshot({
    required this.desiredState,
    required this.actualState,
    required this.phase,
    required this.revision,
    required this.components,
    this.operationId,
    this.errorCode,
    this.errorMessage,
    this.errorDetail,
    this.accepted = true,
    this.completed = true,
    this.operation,
    this.ownership = const <String, Object?>{},
    this.recovery = const <String, Object?>{},
    this.runtimeProvider = 'unknown',
    this.startupPolicy = const <String, Object?>{},
    this.processes = const <Map<String, Object?>>[],
    this.retryFromStage,
    this.connectionAttempt = const <String, Object?>{},
  });

  factory BackendControllerSnapshot.fromJson(Map<String, Object?> json) {
    final error = json['error'];
    final errorMap = error is Map ? Map<String, Object?>.from(error) : null;
    final components = json['components'];
    final operation = json['operation'];
    final ownership = json['ownership'];
    final recovery = json['recovery'];
    final startupPolicy = json['startupPolicy'];
    final processes = json['processes'];
    final connectionAttempt = json['connectionAttempt'];
    return BackendControllerSnapshot(
      desiredState: json['desiredState']?.toString() ?? 'off',
      actualState: json['actualState']?.toString() ?? 'faulted',
      phase: json['phase']?.toString() ?? 'faulted',
      revision: json['revision'] is int
          ? json['revision']! as int
          : int.tryParse('${json['revision']}') ?? 0,
      components: components is Map
          ? Map<String, Object?>.from(components)
          : const <String, Object?>{},
      operationId: json['operationId']?.toString(),
      errorCode: errorMap?['code']?.toString(),
      errorMessage: errorMap?['message']?.toString(),
      errorDetail: errorMap?['detail']?.toString(),
      accepted: json['accepted'] != false,
      completed: json['completed'] != false,
      operation: operation is Map
          ? BackendOperationSnapshot.fromJson(
              Map<String, Object?>.from(operation),
            )
          : null,
      ownership: ownership is Map
          ? Map<String, Object?>.from(ownership)
          : const <String, Object?>{},
      recovery: recovery is Map
          ? Map<String, Object?>.from(recovery)
          : const <String, Object?>{},
      runtimeProvider: json['runtimeProvider']?.toString() ?? 'unknown',
      startupPolicy: startupPolicy is Map
          ? Map<String, Object?>.from(startupPolicy)
          : const <String, Object?>{},
      processes: processes is List
          ? processes
                .whereType<Map>()
                .map((value) => Map<String, Object?>.from(value))
                .toList(growable: false)
          : const <Map<String, Object?>>[],
      retryFromStage: json['retryFromStage']?.toString(),
      connectionAttempt: connectionAttempt is Map
          ? Map<String, Object?>.from(connectionAttempt)
          : const <String, Object?>{},
    );
  }

  final String desiredState;
  final String actualState;
  final String phase;
  final int revision;
  final Map<String, Object?> components;
  final String? operationId;
  final String? errorCode;
  final String? errorMessage;
  final String? errorDetail;
  final bool accepted;
  final bool completed;
  final BackendOperationSnapshot? operation;
  final Map<String, Object?> ownership;
  final Map<String, Object?> recovery;
  final String runtimeProvider;
  final Map<String, Object?> startupPolicy;
  final List<Map<String, Object?>> processes;
  final String? retryFromStage;
  final Map<String, Object?> connectionAttempt;
}

abstract interface class EdgeServiceRecovery {
  bool get supported;

  Future<BackendControllerSnapshot> status();

  Future<EdgeServiceStartResult> startService();

  Future<EdgeServiceStartResult> stopService({
    bool allowRecordingStop = false,
    bool force = false,
  });

  Future<EdgeServiceStartResult> restartService({
    bool allowRecordingStop = false,
  });

  Future<EdgeServiceStartResult> retryFromStage(String stage);

  Future<EdgeServiceStartResult> repairStartupPolicy();
}

EdgeServiceRecovery createEdgeServiceRecovery({
  String serviceName = 'ReachyMiniEdge',
}) {
  return implementation.createPlatformEdgeServiceRecovery(
    serviceName: serviceName,
  );
}
