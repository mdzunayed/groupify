import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import 'voice.dart';

/// Push-to-talk audio through Agora's voice SDK (ADR-084). The channel uses live broadcasting: everyone joins as audience
/// and only the floor holder becomes a broadcaster, which is the role Agora's co-host authentication checks against the
/// token's right to publish. The engine is created only once the server hands out a token, so a build or server without
/// voice never loads it.
class AgoraVoiceTransport implements VoiceTransport {
  static const _microphoneChannel = MethodChannel('groupify/microphone');

  RtcEngine? _engine;
  final _events = StreamController<VoiceEvent>.broadcast();

  @override
  Stream<VoiceEvent> get events => _events.stream;

  void _emit(VoiceEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Future<bool> requestMicrophone() async {
    // iOS asks on first use of the microphone, with NSMicrophoneUsageDescription.
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    return await _microphoneChannel.invokeMethod<bool>('request') ?? false;
  }

  @override
  Future<void> join(VoiceToken token) async {
    final engine = _engine ?? createAgoraRtcEngine();
    if (_engine == null) {
      _engine = engine;
      await engine.initialize(RtcEngineContext(appId: token.appId,
        channelProfile: ChannelProfileType.channelProfileLiveBroadcasting, audioScenario: AudioScenarioType.audioScenarioChatroom));
      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (_, _) => _emit(const VoiceConnected()),
        onRejoinChannelSuccess: (_, _) => _emit(const VoiceConnected()),
        onConnectionStateChanged: (_, state, _) {
          if (state == ConnectionStateType.connectionStateConnected) _emit(const VoiceConnected());
          if (state == ConnectionStateType.connectionStateReconnecting) _emit(const VoiceDisconnected());
          // A failed connection is the one error that matters to the screen; other engine errors can be passing ones.
          if (state == ConnectionStateType.connectionStateFailed) _emit(const VoiceFailed());
        },
        onTokenPrivilegeWillExpire: (_, _) => _emit(const VoiceTokenExpiring()),
        onRequestToken: (_) => _emit(const VoiceTokenExpiring()),
        onAudioVolumeIndication: (_, speakers, _, totalVolume) {
          // The engine reports the rider's own microphone as uid 0 in a callback of its own.
          final local = speakers.length == 1 && speakers.first.uid == 0;
          _emit(local ? VoiceLevel(remote: -1, local: speakers.first.volume ?? 0) : VoiceLevel(remote: totalVolume, local: -1));
        },
      ));
      await engine.disableVideo();
      await engine.enableAudio();
      await engine.setAudioProfile(profile: AudioProfileType.audioProfileSpeechStandard,
        scenario: AudioScenarioType.audioScenarioChatroom);
      await engine.enableAudioVolumeIndication(interval: 250, smooth: 3, reportVad: false);
      await engine.setDefaultAudioRouteToSpeakerphone(true);
    }
    await engine.joinChannel(token: token.token, channelId: token.channel, uid: token.uid, options: const ChannelMediaOptions(
      channelProfile: ChannelProfileType.channelProfileLiveBroadcasting, clientRoleType: ClientRoleType.clientRoleAudience,
      publishMicrophoneTrack: false, autoSubscribeAudio: true, autoSubscribeVideo: false));
  }

  @override
  Future<void> renew(VoiceToken token) async => _engine?.renewToken(token.token);

  @override
  Future<void> setTalking(bool talking) async {
    await _engine?.updateChannelMediaOptions(ChannelMediaOptions(
      clientRoleType: talking ? ClientRoleType.clientRoleBroadcaster : ClientRoleType.clientRoleAudience,
      publishMicrophoneTrack: talking));
  }

  @override
  Future<void> leave() async {
    final engine = _engine;
    _engine = null;
    if (engine == null) return;
    try {
      await engine.leaveChannel();
    } finally {
      await engine.release();
    }
  }
}
