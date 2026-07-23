import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/logging/event_log.dart';
import '../../services/endpoints/endpoint_spec.dart';
import '../../services/endpoints/edge_catalog.dart';
import '../../services/http/reachy_http_client.dart';

enum SettingsActionStatus { idle, running, success, failed }

class DiscoveredRobot {
  const DiscoveredRobot({
    required this.hardwareId,
    required this.name,
    required this.ipv4,
    required this.reachable,
    required this.selected,
  });

  factory DiscoveredRobot.fromJson(Map<String, Object?> value) {
    return DiscoveredRobot(
      hardwareId: _string(value['hardwareId']) ?? '',
      name: _string(value['name']) ?? 'Reachy Mini',
      ipv4: _string(value['ipv4']) ?? '',
      reachable: value['reachable'] == true,
      selected: value['selected'] == true,
    );
  }

  final String hardwareId;
  final String name;
  final String ipv4;
  final bool reachable;
  final bool selected;
}

class RobotDiscoveryState {
  const RobotDiscoveryState({
    this.status = SettingsActionStatus.idle,
    this.state = 'initializing',
    this.selectedHardwareId,
    this.localIpv4,
    this.errorCode,
    this.error,
    this.debugDetail,
    this.candidates = const [],
  });

  final SettingsActionStatus status;
  final String state;
  final String? selectedHardwareId;
  final String? localIpv4;
  final String? errorCode;
  final String? error;
  final String? debugDetail;
  final List<DiscoveredRobot> candidates;
  bool get busy => status == SettingsActionStatus.running;
}

class SettingsActionState {
  const SettingsActionState({
    this.status = SettingsActionStatus.idle,
    this.message,
    this.error,
  });

  final SettingsActionStatus status;
  final String? message;
  final String? error;

  bool get busy => status == SettingsActionStatus.running;
}

class SettingsController extends ChangeNotifier {
  factory SettingsController({
    required ReachyHttpClient httpClient,
    required EventLogController eventLog,
  }) => SettingsController._(httpClient, eventLog);

  SettingsController._(this._httpClient, this._eventLog);

  final ReachyHttpClient _httpClient;
  final EventLogController _eventLog;
  SettingsActionState _testSound = const SettingsActionState();
  RobotDiscoveryState _robots = const RobotDiscoveryState();
  bool _disposed = false;

  SettingsActionState get testSound => _testSound;
  RobotDiscoveryState get robots => _robots;

  Future<bool> discoverRobots(AppConfig config, {bool force = true}) async {
    if (_disposed || _robots.busy) return false;
    _eventLog.info(
      force ? 'Robot discovery requested' : 'Robot discovery state requested',
      source: 'settings',
      tags: const <String>['robot-discovery', 'network'],
    );
    _robots = RobotDiscoveryState(
      status: SettingsActionStatus.running,
      state: _robots.state,
      selectedHardwareId: _robots.selectedHardwareId,
      localIpv4: _robots.localIpv4,
      errorCode: _robots.errorCode,
      error: _robots.error,
      debugDetail: _robots.debugDetail,
      candidates: _robots.candidates,
    );
    notifyListeners();
    final endpoint = edgeEndpoint(
      id: force ? 'edge.robots_discover' : 'edge.robots',
      method: force ? HttpVerb.post : HttpVerb.get,
      path: force ? EdgeEndpoints.robotDiscover : EdgeEndpoints.robots,
      label: 'Reachy Mini discovery',
      risk: EndpointRisk.read,
    );
    final result = await _httpClient.requestEndpoint(
      config,
      endpoint,
      timeout: const Duration(seconds: 8),
    );
    final applied = _applyRobotResult(result.ok, result.data, result.error);
    if (applied) {
      _eventLog.info(
        'Robot discovery completed: ${_robots.state}',
        source: 'settings',
        tags: const <String>['robot-discovery', 'network'],
      );
    }
    return applied;
  }

  Future<bool> selectRobot(AppConfig config, String hardwareId) async {
    if (_disposed || _robots.busy) return false;
    _eventLog.info(
      'Robot selection requested: $hardwareId',
      source: 'settings',
      tags: const <String>['robot-discovery', 'selection'],
    );
    _robots = RobotDiscoveryState(
      status: SettingsActionStatus.running,
      state: _robots.state,
      selectedHardwareId: _robots.selectedHardwareId,
      localIpv4: _robots.localIpv4,
      errorCode: _robots.errorCode,
      error: _robots.error,
      debugDetail: _robots.debugDetail,
      candidates: _robots.candidates,
    );
    notifyListeners();
    final result = await _httpClient.requestEndpoint(
      config,
      edgeEndpoint(
        id: 'edge.robot_selection',
        method: HttpVerb.put,
        path: EdgeEndpoints.robotSelection,
        label: 'Reachy Mini selection',
        risk: EndpointRisk.control,
      ),
      body: {'hardwareId': hardwareId},
      timeout: const Duration(seconds: 8),
    );
    final applied = _applyRobotResult(result.ok, result.data, result.error);
    if (applied) {
      _eventLog.info(
        'Robot selection completed: ${_robots.selectedHardwareId ?? hardwareId}',
        source: 'settings',
        tags: const <String>['robot-discovery', 'selection'],
      );
    }
    return applied;
  }

  bool _applyRobotResult(bool ok, Object? raw, String? requestError) {
    if (_disposed) return ok;
    final envelope = _record(raw);
    final data = _record(envelope?['data']) ?? envelope;
    final candidates = data?['candidates'];
    final parsed = candidates is List
        ? candidates
              .map(_record)
              .whereType<Map<String, Object?>>()
              .map(DiscoveredRobot.fromJson)
              .toList(growable: false)
        : const <DiscoveredRobot>[];
    final errorRecord = _record(envelope?['error']);
    final upstreamCode = _string(errorRecord?['code']);
    final normalizedCode = ok
        ? null
        : _robotDiscoveryErrorCode(upstreamCode, requestError);
    final error =
        _string(data?['error']) ??
        _string(errorRecord?['message']) ??
        (normalizedCode == 'edge_unreachable'
            ? 'Computer backend connection is unavailable'
            : requestError);
    _robots = RobotDiscoveryState(
      status: ok ? SettingsActionStatus.success : SettingsActionStatus.failed,
      state: _string(data?['state']) ?? (ok ? 'ready' : 'failed'),
      selectedHardwareId:
          _string(data?['selectedHardwareId']) ??
          (ok ? null : _robots.selectedHardwareId),
      localIpv4: _string(data?['localIpv4']) ?? (ok ? null : _robots.localIpv4),
      errorCode: normalizedCode,
      error: error,
      debugDetail: ok ? null : requestError,
      candidates: ok || parsed.isNotEmpty ? parsed : _robots.candidates,
    );
    if (!ok) {
      _eventLog.error(
        'Robot discovery failed: ${requestError ?? error ?? normalizedCode}',
        source: 'settings',
        category: 'network',
        state: normalizedCode ?? 'failed',
        tags: const <String>['robot-discovery', 'network'],
      );
    }
    notifyListeners();
    return ok;
  }

  Future<bool> playTestSound(AppConfig config) async {
    if (_disposed || _testSound.busy) return false;
    _setTestSound(
      const SettingsActionState(status: SettingsActionStatus.running),
    );
    _eventLog.info(
      'Official daemon test sound requested',
      source: 'flutter',
      category: 'audio',
      tags: const ['settings', 'audio', 'test-sound'],
    );
    const endpoint = EndpointSpec(
      id: 'edge.audio_test_sound',
      source: EndpointSource.edge,
      method: HttpVerb.post,
      path: EdgeEndpoints.audioTestSound,
      label: 'Official daemon test sound',
      group: 'Edge audio',
      risk: EndpointRisk.control,
      poll: PollKind.manual,
    );
    final result = await _httpClient.requestEndpoint(
      config,
      endpoint,
      timeout: const Duration(seconds: 15),
    );
    if (_disposed) return result.ok;
    final payload = _record(result.data);
    final data = _record(payload?['data']) ?? payload;
    if (result.ok) {
      final message = _string(data?['message']) ?? 'Test sound played';
      _setTestSound(
        SettingsActionState(
          status: SettingsActionStatus.success,
          message: message,
        ),
      );
      _eventLog.info(
        'Official daemon test sound completed',
        source: 'flutter',
        category: 'audio',
        state: 'completed',
        tags: const ['settings', 'audio', 'test-sound'],
      );
      return true;
    }
    final errorRecord = _record(payload?['error']);
    final error =
        _string(errorRecord?['message']) ??
        _string(errorRecord?['code']) ??
        result.error ??
        'Test sound failed';
    _setTestSound(
      SettingsActionState(status: SettingsActionStatus.failed, error: error),
    );
    _eventLog.error(
      'Official daemon test sound failed: $error',
      source: 'flutter',
      category: 'audio',
      state: 'failed',
      tags: const ['settings', 'audio', 'test-sound'],
    );
    return false;
  }

  void _setTestSound(SettingsActionState next) {
    _testSound = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Map<String, Object?>? _record(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return Map<String, Object?>.from(value);
  return null;
}

String? _string(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _robotDiscoveryErrorCode(String? upstreamCode, String? detail) {
  if (upstreamCode != null && upstreamCode.isNotEmpty) return upstreamCode;
  final normalized = detail?.toLowerCase() ?? '';
  if (normalized.contains('socketexception') ||
      normalized.contains('connection refused') ||
      normalized.contains('refused network connection') ||
      normalized.contains('拒绝网络连接') ||
      normalized.contains('errno = 1225') ||
      normalized.contains('failed host lookup')) {
    return 'edge_unreachable';
  }
  return 'robot_discovery_failed';
}
