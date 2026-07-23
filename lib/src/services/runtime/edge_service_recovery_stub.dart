import 'edge_service_recovery.dart';

EdgeServiceRecovery createPlatformEdgeServiceRecovery({
  required String serviceName,
}) {
  return const UnsupportedEdgeServiceRecovery();
}

class UnsupportedEdgeServiceRecovery implements EdgeServiceRecovery {
  const UnsupportedEdgeServiceRecovery();

  @override
  bool get supported => false;

  @override
  Future<BackendControllerSnapshot> status() async {
    return const BackendControllerSnapshot(
      desiredState: 'off',
      actualState: 'faulted',
      phase: 'unsupported',
      revision: 0,
      components: <String, Object?>{},
      errorCode: 'backend_controller_unsupported',
      errorMessage: 'Backend control is only available on Windows.',
    );
  }

  @override
  Future<EdgeServiceStartResult> startService() async {
    return const EdgeServiceStartResult(
      ok: false,
      code: 'edge_service_recovery_unsupported',
      message: 'Edge service recovery is only available on Windows.',
    );
  }

  @override
  Future<EdgeServiceStartResult> stopService({
    bool allowRecordingStop = false,
    bool force = false,
  }) async {
    return const EdgeServiceStartResult(
      ok: false,
      code: 'backend_controller_unsupported',
      message: 'Backend control is only available on Windows.',
    );
  }

  @override
  Future<EdgeServiceStartResult> restartService({
    bool allowRecordingStop = false,
  }) => startService();

  @override
  Future<EdgeServiceStartResult> retryFromStage(String stage) => startService();

  @override
  Future<EdgeServiceStartResult> repairStartupPolicy() => startService();
}
