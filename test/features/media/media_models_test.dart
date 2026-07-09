import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/core/result/api_result.dart';
import 'package:reachy_mini_flutter/src/features/media/media_models.dart';

void main() {
  test('normalizes camera sources from agent envelope', () {
    final sources = normalizeCameraSources({
      'payload': {
        'sources': [
          {
            'id': 'daemon-webrtc',
            'name': 'Daemon WebRTC',
            'kind': 'daemon-webrtc',
            'status': 'ready',
          },
        ],
      },
    });

    expect(sources, hasLength(1));
    expect(sources.single.id, 'daemon-webrtc');
    expect(sources.single.status, 'ready');
  });

  test('normalizes media library status and files', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final status = normalizeMediaLibraryStatus(
      ApiResult<Object?>(
        ok: true,
        latencyMs: 5,
        timestamp: timestamp,
        data: {
          'data': {
            'mediaRoot': {'path': '/mnt/reachy-media', 'exists': true},
          },
        },
      ),
    );
    final items = normalizeMediaLibraryItems(
      ApiResult<Object?>(
        ok: true,
        latencyMs: 5,
        timestamp: timestamp,
        data: {
          'payload': {
            'items': [
              {
                'id': 'capture/one.jpg',
                'name': 'one.jpg',
                'category': 'capture',
                'size': 2048,
              },
            ],
          },
        },
      ),
    );

    expect(status.ready, isTrue);
    expect(status.rootPath, '/mnt/reachy-media');
    expect(items.single.name, 'one.jpg');
    expect(items.single.sizeLabel, '2.0 KB');
  });

  test('normalizes media runtime and library archive metadata', () {
    final media = normalizeMediaSnapshot({
      'ready': true,
      'runtime': {
        'camera': {
          'enabled': false,
          'running': false,
          'lastReason': 'user-stop',
        },
        'bluetoothAudio': {'enabled': true, 'running': true},
      },
    });
    final items = normalizeMediaLibraryItems(
      ApiResult<Object?>(
        ok: true,
        latencyMs: 5,
        timestamp: DateTime(2026, 7, 5, 10),
        data: const {
          'data': {
            'items': [
              {
                'id': 'recording-empty',
                'name': 'empty.mp4',
                'category': 'recording',
                'relativePath': 'recordings/empty.mp4',
                'sizeBytes': 0,
                'mimeType': 'video/mp4',
                'archived': false,
                'thumbnailUrl':
                    '/api/v2/media/library/files/recording-empty/thumbnail',
              },
              {
                'id': 'capture-1',
                'name': 'capture.jpg',
                'category': 'capture',
                'relativePath': 'captures/capture.jpg',
                'sizeBytes': 4096,
                'mimeType': 'image/jpeg',
                'archived': true,
              },
            ],
          },
        },
      ),
    );

    expect(media.available, isTrue);
    expect(media.cameraRuntime.known, isTrue);
    expect(media.cameraRuntime.enabled, isFalse);
    expect(media.cameraRuntime.running, isFalse);
    expect(media.bluetoothAudioRuntime.running, isTrue);
    expect(items, hasLength(1));
    expect(items.first.id, 'capture-1');
    expect(items.first.sizeBytes, 4096);
    expect(items.first.archived, isTrue);
    expect(items.first.canArchive, isFalse);
  });

  test('normalizes media library automount error as not ready', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final status = normalizeMediaLibraryStatus(
      ApiResult<Object?>(
        ok: true,
        latencyMs: 5,
        timestamp: timestamp,
        data: const {
          'ok': true,
          'data': {
            'ok': false,
            'mediaRoot': {
              'path': '/mnt/reachy-media',
              'ready': false,
              'errors': [
                {
                  'code': 'media_root_automount_not_ready',
                  'message': 'not mounted',
                },
              ],
            },
            'errors': [
              {
                'code': 'media_root_automount_not_ready',
                'message': 'not mounted',
              },
            ],
          },
        },
      ),
    );

    expect(status.ready, isFalse);
    expect(status.rootPath, '/mnt/reachy-media');
    expect(status.errors, contains('not mounted'));
  });

  test('normalizes failed stream quality without fallback estimates', () {
    final timestamp = DateTime(2026, 6, 27, 10);
    final quality = normalizeStreamQuality(
      ApiResult<Object?>(
        ok: true,
        latencyMs: 5,
        timestamp: timestamp,
        data: const {
          'ok': false,
          'error': {
            'code': 'stream_quality_metrics_incomplete',
            'message': 'bitrate unavailable',
          },
        },
      ),
    );

    expect(quality.available, isFalse);
    expect(quality.bitrateKbps, isNull);
    expect(quality.qualityScore, isNull);
    expect(quality.detail, contains('bitrate unavailable'));
  });

  test('normalizes audio routes and bluetooth devices', () {
    final routes = normalizeAudioRoutes({
      'routes': [
        {
          'id': 'reachy',
          'name': 'Reachy speaker',
          'default': true,
          'isReachySpeaker': true,
          'volume': 55,
        },
      ],
    });
    final bluetooth = normalizeBluetoothStatus({
      'available': true,
      'controller': {'powered': true},
      'pairing': {
        'active': true,
        'secondsRemaining': 42,
        'latestRequest': {'passkey': '123456'},
      },
      'connectedDevices': [
        {'address': 'AA:BB', 'name': 'Speaker', 'connected': true},
      ],
    });

    expect(routes.single.isDefault, isTrue);
    expect(routes.single.isReachySpeaker, isTrue);
    expect(routes.single.volume, 55);
    expect(bluetooth.available, isTrue);
    expect(bluetooth.pairing, isTrue);
    expect(bluetooth.pairingSecondsRemaining, 42);
    expect(bluetooth.pairingRequest, '123456');
    expect(bluetooth.connectedDevices.single.name, 'Speaker');
  });

  test('normalizes daemon audio mixer sources', () {
    final mixer = normalizeAudioMixer({
      'audioMixer': {
        'available': true,
        'running': true,
        'speakerSink': 'reachymini_audio_sink',
        'ducking': true,
        'lastBufferGapMs': 11,
        'maxBufferGapMs': 88,
        'queueUnderrunCount': 25,
        'queueOverrunCount': 1,
        'stutterRisk': true,
        'stutterLevel': 'bad',
        'stutterReasons': ['max gap 88ms', 'queue overruns 1'],
        'sources': [
          {
            'id': 'bluetooth',
            'kind': 'bluetooth',
            'running': true,
            'active': true,
            'metadata': {
              'address': 'AA:BB:CC:DD:EE:FF',
              'device': 'bluealsa:DEV=AA:BB:CC:DD:EE:FF,PROFILE=a2dp',
            },
          },
        ],
      },
    });

    expect(mixer.available, isTrue);
    expect(mixer.running, isTrue);
    expect(mixer.bluetoothRunning, isTrue);
    expect(mixer.bluetoothWaitingForAudio, isFalse);
    expect(mixer.audiblePathReady, isTrue);
    expect(mixer.bluetoothSource, 'AA:BB:CC:DD:EE:FF');
    expect(mixer.speakerSink, 'reachymini_audio_sink');
    expect(mixer.ducking, isTrue);
    expect(mixer.lastBufferGapMs, 11);
    expect(mixer.maxBufferGapMs, 88);
    expect(mixer.queueUnderrunCount, 25);
    expect(mixer.queueOverrunCount, 1);
    expect(mixer.stutterRisk, isTrue);
    expect(mixer.stutterLevel, 'bad');
    expect(mixer.stutterReasons, contains('max gap 88ms'));
  });

  test('does not infer current stutter from stale daemon mixer counters', () {
    final mixer = normalizeAudioMixer({
      'audioMixer': {
        'available': true,
        'running': true,
        'audiblePathReady': true,
        'lastBufferGapMs': 59,
        'maxBufferGapMs': 190,
        'queueUnderrunCount': 31286,
        'queueOverrunCount': 0,
        'stutterRisk': false,
        'stutterLevel': 'none',
        'stutterReasons': <String>[],
        'bluetooth': {
          'kind': 'bluetooth',
          'running': true,
          'active': true,
          'lastBufferGapMs': 59,
          'maxBufferGapMs': 190,
          'queueUnderrunCount': 31286,
          'queueOverrunCount': 0,
          'stutterRisk': false,
          'stutterLevel': 'none',
          'stutterReasons': <String>[],
          'metadata': {'address': 'AA:BB:CC:DD:EE:FF'},
        },
      },
    });

    expect(mixer.bluetoothRunning, isTrue);
    expect(mixer.audiblePathReady, isTrue);
    expect(mixer.maxBufferGapMs, 190);
    expect(mixer.queueUnderrunCount, 31286);
    expect(mixer.stutterRisk, isFalse);
    expect(mixer.stutterLevel, 'none');
    expect(mixer.stutterReasons, isEmpty);
  });

  test('infers current stutter from last gap when daemon risk is absent', () {
    final mixer = normalizeAudioMixer({
      'audioMixer': {
        'available': true,
        'running': true,
        'audiblePathReady': true,
        'lastBufferGapMs': 128,
        'maxBufferGapMs': 190,
        'queueUnderrunCount': 25,
        'queueOverrunCount': 0,
        'bluetooth': {
          'kind': 'bluetooth',
          'running': true,
          'active': true,
          'lastBufferGapMs': 128,
          'maxBufferGapMs': 190,
          'metadata': {'address': 'AA:BB:CC:DD:EE:FF'},
        },
      },
    });

    expect(mixer.stutterRisk, isTrue);
    expect(mixer.stutterReasons, contains('last gap 128ms'));
  });

  test('normalizes waiting bluetooth source as running but not audible', () {
    final mixer = normalizeAudioMixer({
      'audioMixer': {
        'available': true,
        'running': true,
        'activeSources': 0,
        'bluetoothWaitingForAudio': true,
        'audiblePathReady': false,
        'bluetooth': {
          'kind': 'bluetooth',
          'running': true,
          'active': false,
          'waitingForAudio': true,
          'metadata': {'address': 'AA:BB:CC:DD:EE:FF'},
        },
      },
    });

    expect(mixer.bluetoothRunning, isTrue);
    expect(mixer.bluetoothWaitingForAudio, isTrue);
    expect(mixer.audiblePathReady, isFalse);
    expect(mixer.bluetoothFailed, isFalse);
    expect(mixer.detail, 'waiting for bluetooth audio');
  });

  test('normalizes agent WebRTC bluetooth bridge as mixer state', () {
    final mixer = normalizeAudioMixer({
      'kind': 'webrtc-audio-bridge',
      'running': true,
      'address': 'AA:BB:CC:DD:EE:FF',
      'audioReady': true,
      'webrtcConnected': true,
      'audioBuffers': 12,
      'audioBytes': 4096,
      'queueUnderrunCount': 2,
      'lastError': 'bluealsa underrun',
    });

    expect(mixer.available, isTrue);
    expect(mixer.running, isTrue);
    expect(mixer.bluetoothRunning, isTrue);
    expect(mixer.bluetoothWaitingForAudio, isFalse);
    expect(mixer.audiblePathReady, isTrue);
    expect(mixer.bluetoothFailed, isFalse);
    expect(mixer.bluetoothSource, 'AA:BB:CC:DD:EE:FF');
    expect(mixer.queueUnderrunCount, 2);
    expect(mixer.activeSources, 1);
    expect(mixer.errors, contains('bluealsa underrun'));
  });

  test('normalizes active bluetooth pcm without marking bridge running', () {
    final mixer = normalizeAudioMixer({
      'bluetoothBridge': {
        'kind': 'webrtc-audio-bridge',
        'running': false,
        'dependenciesReady': true,
        'workerDiagnostics': {'bluetoothReady': true},
      },
      'playback': {
        'streamActive': true,
        'activePcms': [
          {'address': 'AA:BB:CC:DD:EE:FF', 'profile': 'a2dp'},
        ],
      },
      'activeStream': {'address': 'AA:BB:CC:DD:EE:FF'},
      'errors': [
        'unsupported_official_daemon_capability',
        'audio_stream_not_audible',
      ],
    });

    expect(mixer.available, isTrue);
    expect(mixer.bluetoothPcmActive, isTrue);
    expect(mixer.machineInputReady, isTrue);
    expect(mixer.bluetoothRunning, isFalse);
    expect(mixer.bluetoothFailed, isFalse);
    expect(mixer.bluetoothSource, 'AA:BB:CC:DD:EE:FF');
    expect(mixer.workerDependenciesReady, isTrue);
    expect(mixer.errors, isEmpty);
  });

  test('normalizes bluetooth bridge worker dependency failures', () {
    final mixer = normalizeAudioMixer({
      'bluetoothBridge': {
        'kind': 'webrtc-audio-bridge',
        'running': false,
        'dependenciesReady': false,
        'blockedReason': 'media_webrtc_dependency_missing: webrtcsrc',
        'workerDiagnostics': {
          'bluetoothReady': false,
          'missing': ['webrtcsrc'],
        },
      },
    });

    expect(mixer.workerDependenciesReady, isFalse);
    expect(mixer.workerBlockedReason, contains('webrtcsrc'));
    expect(mixer.bluetoothRunning, isFalse);
  });

  test('does not treat stale inactive bluetooth source as running', () {
    final mixer = normalizeAudioMixer({
      'audioMixer': {
        'available': true,
        'running': true,
        'activeSources': 0,
        'lastError': 'GstAlsaSrc bluetooth_audio_source streaming stopped',
        'lastErrorCode': 'gst-stream-error-quark:-5',
        'lastFailedSource': 'bluetooth',
        'bluetooth': {
          'kind': 'bluetooth',
          'running': true,
          'active': false,
          'metadata': {'address': 'AA:BB:CC:DD:EE:FF'},
        },
      },
    });

    expect(mixer.running, isTrue);
    expect(mixer.bluetoothRunning, isFalse);
    expect(mixer.bluetoothWaitingForAudio, isFalse);
    expect(mixer.audiblePathReady, isFalse);
    expect(mixer.bluetoothFailed, isTrue);
    expect(mixer.activeSources, 0);
    expect(mixer.errors.first, contains('GstAlsaSrc'));
  });
}
