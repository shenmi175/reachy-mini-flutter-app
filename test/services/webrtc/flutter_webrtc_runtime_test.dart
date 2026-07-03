import 'package:flutter_test/flutter_test.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/flutter_webrtc_runtime.dart';
import 'package:reachy_mini_flutter/src/services/webrtc/reachy_webrtc_runtime.dart';

void main() {
  test(
    'audio constraints enable echo cancellation noise suppression and auto gain',
    () {
      const settings = WebRtcAudioSettings();

      expect(settings.toMediaConstraints(), {
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });
    },
  );

  test('normalizes Reachy daemon offer SDP for flutter_webrtc Windows', () {
    const sdp =
        'v=0\r\n'
        'm=video 9 UDP/TLS/RTP/SAVPF 97\r\n'
        'a=rtcp-mux\r\n'
        'a=rtcp-mux-only\r\n'
        'm=audio 0 UDP/TLS/RTP/SAVPF 100\r\n'
        'a=rtcp-mux\r\n'
        'a=rtcp-mux-only\r\n'
        'm=application 0 UDP/DTLS/SCTP webrtc-datachannel\r\n'
        'a=sctp-port:5000\r\n';

    final normalized = normalizeReachyDaemonOfferSdp(sdp);

    expect(normalized, isNot(contains('a=rtcp-mux-only')));
    expect(normalized, contains('a=rtcp-mux\r\n'));
    expect(
      normalized,
      contains('m=application 0 UDP/DTLS/SCTP webrtc-datachannel'),
    );
    expect(normalized.endsWith('\r\n'), isTrue);
  });

  test('normalization keeps non-Windows-sensitive media lines', () {
    const sdp =
        'v=0\n'
        'a=group:BUNDLE video0 audio1 application2\n'
        'm=video 9 UDP/TLS/RTP/SAVPF 97 96 98 99 101\n'
        'a=rtpmap:97 H264/90000\n'
        'a=fmtp:97 packetization-mode=1;profile-level-id=42c01f;level-asymmetry-allowed=1\n'
        'm=audio 0 UDP/TLS/RTP/SAVPF 100\n'
        'a=rtpmap:100 OPUS/48000/2\n'
        'a=fmtp:100 sprop-stereo=1;sprop-maxcapturerate=16000\n';

    final normalized = normalizeReachyDaemonOfferSdp(sdp);

    expect(normalized, contains('a=group:BUNDLE video0 audio1 application2'));
    expect(normalized, contains('a=rtpmap:97 H264/90000'));
    expect(normalized, contains('a=rtpmap:100 OPUS/48000/2'));
    expect(normalized, contains('\r\n'));
    expect(normalized.endsWith('\r\n'), isTrue);
  });

  test('normalization restores the final CRLF removed by string trim', () {
    const trimmedSdp = 'v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 97';

    final normalized = normalizeReachyDaemonOfferSdp(trimmedSdp);

    expect(normalized, 'v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 97\r\n');
  });
}
