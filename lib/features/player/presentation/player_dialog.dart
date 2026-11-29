import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';

import '../../../l10n/l10n_ext.dart';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/models/account.dart';
import '../../../core/models/app_controller.dart';
import '../../../core/network/network_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../personal_library/application/personal_library_controller.dart';
import '../../personal_library/presentation/library_controls.dart';
import '../application/playback_retry_controller.dart';
import '../application/live_channel_input_controller.dart';
import '../application/clearkey_restream.dart';
import '../data/clearkey_license_client.dart';
import '../domain/dash_manifest.dart';
import '../domain/live_channel_directory.dart';
import '../../m3u/domain/m3u_drm.dart';
import '../../m3u/domain/m3u_playlist.dart';
import '../../personal_library/domain/playback_policy.dart';
import '../../library/data/xtream_api.dart';
import '../../library/domain/media_models.dart';
import 'responsive_player_frame.dart';
import 'playback_track_menu.dart';
import 'player_video_overlay.dart';
import 'live_channel_indicator.dart';

/// Plays a single channel/movie or a consecutive series episode queue.
/// MediaKit advances to the next queued item at the end of an episode.
class PlayerDialog extends StatefulWidget {
  const PlayerDialog({
    super.key,
    required this.media,
    this.episodeQueue = const [],
    this.initialIndex = 0,
    this.seriesTitle,
  });

  final MediaEntry media;
  final List<MediaEntry> episodeQueue;
  final int initialIndex;
  final String? seriesTitle;

  @override
  State<PlayerDialog> createState() => _PlayerDialogState();
}

class _PlayerDialogState extends State<PlayerDialog> {
  late final Player _player;
  late final AppController _app;
  bool _playbackFailed = false;
  late final VideoController _video;
  late final AccountCredentials? _credentials;
  late final XtreamApi _api;
  late final NetworkClient _network;
  StreamSubscription<String>? _errors;
  StreamSubscription<void>? _accessRevocations;
  bool _sessionRevoked = false;
  bool _sourceUnavailable = false;
  StreamSubscription<Playlist>? _playlistUpdates;
  StreamSubscription<bool>? _completionUpdates;
  StreamSubscription<Duration>? _positionUpdates;
  StreamSubscription<Duration>? _durationUpdates;
  StreamSubscription<bool>? _playingUpdates;
  StreamSubscription<bool>? _bufferingUpdates;
  PersonalLibraryController? _personalLibrary;
  String? _playbackAccountId;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _lastSavedPosition = Duration.zero;
  int? _pendingManualIndex;
  bool _opening = true;
  bool _openInProgress = false;
  bool _retryAfterOpen = false;
  bool _reloadingSource = false;
  bool _playbackHealthy = false;
  int? _retrySeconds;
  late final PlaybackRetryController _retryController;
  bool _nativeDisposed = false;
  bool _completed = false;
  String? _failure;
  final _videoStatus = ValueNotifier(const PlayerVideoStatus(opening: true));
  String _liveFormat = 'm3u8';
  late int _currentIndex;
  MediaEntry? _activeLiveMedia;
  LiveChannelDirectory? _liveDirectory;
  CancelToken? _liveCatalogCancellation;
  bool _liveCatalogUnavailable = false;
  int? _queuedChannelNumber;
  int _queuedChannelSteps = 0;
  MediaEntry? _pendingLiveChannel;
  late final LiveChannelInputController _channelInput;
  final _liveNotice = ValueNotifier<LiveChannelNotice?>(null);
  Timer? _liveNoticeTimer;
  /// Decrypting restream state for ClearKey channels. Created lazily so a
  /// player without protected entries never touches ffmpeg.
  ClearKeyRestream? _restream;
  ClearKeyLicenseClient? _licenseClient;
  /// Whether the queue opened as a single item because it holds protected
  /// entries; navigation then re-opens instead of using mpv's playlist.
  bool _singleItemOpen = false;
  /// Quality selection for decrypting restreams. `null` bandwidth means
  /// auto (the highest rendition the provider offers).
  List<DashQuality>? _drmQualities;
  int? _drmBandwidth;

  bool get _isSeriesQueue => widget.episodeQueue.isNotEmpty;
  late final Future<void> _tuned = _tunePlayer();
  List<MediaEntry> get _items =>
      _isSeriesQueue ? widget.episodeQueue : [_activeLiveMedia ?? widget.media];
  bool get _isLive => widget.media.kind == LibraryKind.live;
  MediaEntry get _currentMedia => _isSeriesQueue
      ? widget.episodeQueue[_currentIndex
            .clamp(0, widget.episodeQueue.length - 1)
            .toInt()]
      : _activeLiveMedia ?? widget.media;
  bool get _hasNext => _isSeriesQueue && _currentIndex < _items.length - 1;
  bool get _hasPrevious => _isSeriesQueue && _currentIndex > 0;

  // Fullscreen controls live on a separate route and do not rebuild when the
  // underlying dialog calls setState. Publish the same status to both views.
  void _updatePlayerState(VoidCallback update) {
    if (!mounted) return;
    setState(update);
    _videoStatus.value = PlayerVideoStatus(
      opening: _opening,
      retryCountdownSeconds: _retrySeconds,
      completed: _completed && _isSeriesQueue,
      failure: _failure,
      accessBlocked: _sessionRevoked || _sourceUnavailable,
      sourceUnavailable: _sourceUnavailable,
    );
  }

  Future<void> _closeVideo(
    VideoState video, {
    bool exploreCatalog = false,
  }) async {
    if (video.mounted && video.isFullscreen()) {
      await video.exitFullscreen();
    }
    if (!mounted) return;
    if (exploreCatalog) {
      _app.exploreUpdatedCatalog();
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      Navigator.of(context).pop();
    }
  }

  // media_kit normally binds Arrow Up/Down to volume. Override those keys
  // on Live TV while retaining its standard desktop shortcuts for playback,
  // seeking, fullscreen and media keys. The same map is used in fullscreen.
  Map<ShortcutActivator, VoidCallback> _livePlayerShortcuts(
    VideoState video,
  ) => {
    const SingleActivator(LogicalKeyboardKey.mediaPlay): () => _player.play(),
    const SingleActivator(LogicalKeyboardKey.mediaPause): () => _player.pause(),
    const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
        _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
        _player.next(),
    const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
        _player.previous(),
    const SingleActivator(LogicalKeyboardKey.space): () =>
        _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.keyJ): () =>
        _player.seek(_player.state.position - const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.keyI): () =>
        _player.seek(_player.state.position + const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
        _player.seek(_player.state.position - const Duration(seconds: 2)),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
        _player.seek(_player.state.position + const Duration(seconds: 2)),
    const SingleActivator(
      LogicalKeyboardKey.arrowUp,
      includeRepeats: false,
    ): () =>
        _directionalKey(-1),
    const SingleActivator(
      LogicalKeyboardKey.arrowDown,
      includeRepeats: false,
    ): () =>
        _directionalKey(1),
    const SingleActivator(LogicalKeyboardKey.keyW, includeRepeats: false): () =>
        _directionalKey(-1),
    const SingleActivator(LogicalKeyboardKey.keyS, includeRepeats: false): () =>
        _directionalKey(1),
    const SingleActivator(LogicalKeyboardKey.keyF): () =>
        video.toggleFullscreen(),
    const SingleActivator(LogicalKeyboardKey.escape): () {
      if (_channelInput.digits.isNotEmpty) {
        _channelInput.clear();
      } else if (video.isFullscreen()) {
        unawaited(video.exitFullscreen());
      }
    },
  };

  void _directionalKey(int direction) {
    if (!_canNavigateLive) return;
    _channelInput.clear();
    _stepChannel(direction);
  }

  Widget _videoControls(VideoState video) {
    final nativeControls = AdaptiveVideoControls(video);
    final shortcuts = _isLive ? _livePlayerShortcuts(video) : null;
    final controls = _isLive
        ? MaterialDesktopVideoControlsTheme(
            normal: MaterialDesktopVideoControlsThemeData(
              keyboardShortcuts: shortcuts,
            ),
            fullscreen: MaterialDesktopVideoControlsThemeData(
              keyboardShortcuts: shortcuts,
            ),
            child: nativeControls,
          )
        : nativeControls;
    return PlayerVideoOverlay(
      status: _videoStatus,
      controls: controls,
      onRetry: () => _retryPlayback(manual: true),
      onClose: () => _closeVideo(video),
      onExploreCatalog: () => _closeVideo(video, exploreCatalog: true),
      liveChannelNotice: _isLive ? _liveNotice : null,
      network: _isLive ? _network : null,
      onChannelKeyEvent: _isLive ? _onChannelKey : null,
    );
  }

  @override
  void initState() {
    super.initState();
    final app = context.read<AppController>();
    _app = app;
    _app.addListener(_onAccountChanged);
    _credentials = app.credentials;
    _api = app.api;
    _network = app.network;
    _personalLibrary = app.personalLibrary;
    _playbackAccountId = app.activeAccount?.id;
    _currentIndex = _isSeriesQueue
        ? widget.initialIndex.clamp(0, widget.episodeQueue.length - 1).toInt()
        : 0;
    _activeLiveMedia = _isLive ? widget.media : null;
    _channelInput = LiveChannelInputController(
      onChanged: (digits) {
        if (!mounted) return;
        if (digits.isEmpty) {
          _liveNoticeTimer?.cancel();
          _liveNotice.value = null;
        } else {
          _showLiveNotice(LiveChannelNotice.forDigits(digits));
        }
      },
      onSubmitted: _selectChannelNumber,
    );
    _retryController = PlaybackRetryController(
      onCountdownChanged: (seconds) {
        if (mounted) {
          _updatePlayerState(() => _retrySeconds = seconds);
        }
      },
      onRetry: _retryPlayback,
    );
    _player = Player();
    _video = VideoController(_player);
    // media_kit 1.2.x hardcodes mpv defaults that break live restreams: a 5s
    // network timeout aborts while the decoder fetches its first fragment,
    // and cache-on-disk fails outright where no cache file can be written.
    // Both are retuned before any media is opened. All channels benefit.
    unawaited(_tunePlayer());
    _accessRevocations = _credentials?.accessGrant?.revocations.listen(
      (_) => _revokeSession(),
    );
    _errors = _player.stream.error.listen((message) {
      if (!mounted ||
          _nativeDisposed ||
          _reloadingSource ||
          _sessionRevoked ||
          _sourceUnavailable) {
        return;
      }
      _playbackFailed = true;
      if (_credentials?.protected == true) {
        if (RegExp(r'\b(?:401|403)\b').hasMatch(message) &&
            _playbackAccountId != null) {
          unawaited(
            app.recoverProtectedCredentials(_playbackAccountId!).catchError((
              Object _,
            ) {
              // A failed refresh must not crash the player event listener.
            }),
          );
        }
        if (_credentials!.linkExpired) {
          _revokeSession();
          return;
        }
        if (app.credentials?.sourceScope != _credentials.sourceScope) {
          _stopUnavailable();
          return;
        }
      }
      _showPlaybackFailure(context.l10n.mediaEnginePlaybackFailed);
    });
    _positionUpdates = _player.stream.position.listen((position) {
      _position = position;
      if (_currentMedia.kind != LibraryKind.live &&
          (_position - _lastSavedPosition).inMilliseconds.abs() >= 10000) {
        _lastSavedPosition = _position;
        _recordProgress(_currentMedia);
      }
    });
    _durationUpdates = _player.stream.duration.listen((duration) {
      _duration = duration;
    });
    _playingUpdates = _player.stream.playing.listen((playing) {
      if (playing) {
        _markPlaybackHealthy();
      } else {
        _playbackHealthy = false;
        _retryController.playbackInterrupted();
        if (_position > Duration.zero) {
          _recordProgress(_currentMedia);
        }
      }
    });
    _bufferingUpdates = _player.stream.buffering.listen((buffering) {
      if (!buffering) _markPlaybackHealthy();
    });
    _playlistUpdates = _player.stream.playlist.listen((playlist) {
      if (!mounted || playlist.medias.isEmpty) {
        return;
      }
      // Single-item queues are dialog-driven; the native playlist index has
      // no relation to the queue position.
      if (_singleItemOpen) {
        return;
      }
      final nextIndex = playlist.index.clamp(0, _items.length - 1).toInt();
      if (_currentIndex == nextIndex) {
        return;
      }
      final previous = _currentMedia;
      final manual = _pendingManualIndex == nextIndex;
      _pendingManualIndex = null;
      // The media engine advances automatically when the preceding episode
      // ends. Manual skipping is not treated as completing an episode.
      _recordProgress(previous, completed: !manual);
      _retryController.reset();
      _retryAfterOpen = false;
      _playbackHealthy = false;
      _position = Duration.zero;
      _duration = Duration.zero;
      _lastSavedPosition = Duration.zero;
      _updatePlayerState(() {
        _currentIndex = nextIndex;
        _failure = null;
        _completed = false;
      });
    });
    _completionUpdates = _player.stream.completed.listen((completed) {
      if (!mounted) {
        return;
      }
      if (_sessionRevoked || _sourceUnavailable) return;
      if (completed && _currentMedia.kind != LibraryKind.live) {
        _recordProgress(_currentMedia, completed: true);
      }
      if (completed && _hasNext && _singleItemOpen) {
        // Protected queues have no native auto-advance; navigation re-opens
        // through the restream path instead.
        unawaited(_goTo(_currentIndex + 1));
        return;
      }
      _updatePlayerState(() => _completed = completed && !_hasNext);
    });
    if (widget.media.sourceScope.isNotEmpty && !app.canUseMedia(widget.media)) {
      _stopUnavailable();
    } else {
      unawaited(_tuned.then((_) => _open()));
      if (_isLive) unawaited(_loadLiveDirectory());
    }
  }

  /// media_kit 1.2.x hardcodes mpv defaults tuned for files, not for
  /// decrypting restreams whose first byte can take longer than its 5s
  /// network timeout, and whose demuxer cache must not depend on a writable
  /// disk file. Applied once per player, before any media is opened.
  Future<void> _tunePlayer() async {
    try {
      final native = _player.platform as NativePlayer;
      await native.setProperty('network-timeout', '30');
      await native.setProperty('cache-on-disk', 'no');
    } catch (_) {
      // Tuning is best effort: the defaults still allow normal playback.
    }
  }

  bool get _canNavigateLive {
    return _isLive &&
        mounted &&
        !_nativeDisposed &&
        !_sessionRevoked &&
        !_sourceUnavailable &&
        _playbackAccountId != null &&
        _app.activeAccount?.id == _playbackAccountId &&
        _app.credentials?.sourceScope == _credentials?.sourceScope &&
        _app.canUseMedia(_currentMedia);
  }

  /// Channel lists are reused when already loaded; opening a favorite from
  /// My Library loads them on demand without changing the selected workspace.
  Future<void> _loadLiveDirectory() async {
    final accountId = _playbackAccountId;
    final credentials = _credentials;
    if (accountId == null ||
        (credentials == null && !_app.isM3uAccount) ||
        !_canNavigateLive) {
      return;
    }
    try {
      final cached = _app.cachedLiveChannels;
      final channels =
          cached ??
          (_app.isM3uAccount
              ? _app.playlistChannels
              : await _api.catalog(
                  credentials!,
                  LibraryKind.live,
                  cancelToken: _liveCatalogCancellation = CancelToken(),
                ));
      if (!_canNavigateLive || _app.activeAccount?.id != accountId) return;
      final directory = LiveChannelDirectory(channels);
      _liveDirectory = directory;
      _liveCatalogUnavailable = directory.isEmpty;
      if (_queuedChannelNumber != null) {
        final number = _queuedChannelNumber!;
        _queuedChannelNumber = null;
        _queuedChannelSteps = 0;
        _selectChannelNumber(number);
      } else if (_queuedChannelSteps != 0) {
        final steps = _queuedChannelSteps;
        _queuedChannelSteps = 0;
        _stepChannel(steps);
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      if (!_canNavigateLive) return;
      _liveCatalogUnavailable = true;
      final hadInput = _queuedChannelNumber != null || _queuedChannelSteps != 0;
      _queuedChannelNumber = null;
      _queuedChannelSteps = 0;
      // Loading a catalog is not itself a channel change. Stay silent until
      // the user has requested navigation.
      if (hadInput) {
        _showLiveNotice(
          LiveChannelNotice.forMessage(context.l10n.liveChannelsUnavailable),
          timeout: const Duration(seconds: 3),
        );
      }
    }
  }

  void _showLiveNotice(LiveChannelNotice notice, {Duration? timeout}) {
    if (!mounted) return;
    _liveNoticeTimer?.cancel();
    _liveNotice.value = notice;
    if (timeout != null) {
      _liveNoticeTimer = Timer(timeout, () {
        if (mounted) _liveNotice.value = null;
      });
    }
  }

  void _selectChannelNumber(int number) {
    if (!_canNavigateLive) return;
    final directory = _liveDirectory;
    if (directory == null) {
      if (_liveCatalogUnavailable) {
        _showLiveNotice(
          LiveChannelNotice.forMessage(context.l10n.liveChannelsUnavailable),
          timeout: const Duration(seconds: 3),
        );
        return;
      }
      _queuedChannelNumber = number;
      _queuedChannelSteps = 0;
      _showLiveNotice(
        LiveChannelNotice.forMessage(context.l10n.liveChannelsLoading),
      );
      return;
    }
    final target = directory.byNumber(number);
    if (target == null || !_app.canUseMedia(target)) {
      _showLiveNotice(
        LiveChannelNotice.forMessage(context.l10n.liveChannelNotFound(number)),
        timeout: const Duration(seconds: 3),
      );
      return;
    }
    _requestLiveChannel(target);
  }

  void _stepChannel(int direction) {
    if (!_canNavigateLive) return;
    final directory = _liveDirectory;
    if (directory == null) {
      if (_liveCatalogUnavailable) {
        _showLiveNotice(
          LiveChannelNotice.forMessage(context.l10n.liveChannelsUnavailable),
          timeout: const Duration(seconds: 3),
        );
        return;
      }
      _queuedChannelNumber = null;
      _queuedChannelSteps = (_queuedChannelSteps + direction)
          .clamp(-100, 100)
          .toInt();
      _showLiveNotice(
        LiveChannelNotice.forMessage(context.l10n.liveChannelsLoading),
      );
      return;
    }
    final target = directory.stepFrom(
      _pendingLiveChannel?.id ?? _currentMedia.id,
      direction,
    );
    if (target == null || !_app.canUseMedia(target)) {
      _showLiveNotice(
        LiveChannelNotice.forMessage(context.l10n.liveChannelsUnavailable),
        timeout: const Duration(seconds: 3),
      );
      return;
    }
    _requestLiveChannel(target);
  }

  KeyEventResult _onChannelKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || !_canNavigateLive) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final digit = LiveChannelKeys.digit(key);
    if (digit != null) {
      _channelInput.addDigit(digit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace &&
        _channelInput.digits.isNotEmpty) {
      _channelInput.backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter && _channelInput.digits.isNotEmpty) {
      _channelInput.submitNow();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _channelInput.digits.isNotEmpty) {
      _channelInput.clear();
      return KeyEventResult.handled;
    }
    final direction = LiveChannelKeys.direction(key);
    if (direction != null) {
      _directionalKey(direction);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Most recent request wins. If media_kit is still opening or stopping the
  /// previous source, wait for it to settle instead of opening concurrently.
  void _requestLiveChannel(MediaEntry target) {
    if (!_canNavigateLive) return;
    _showLiveNotice(
      LiveChannelNotice.forChannel(target),
      timeout: const Duration(seconds: 4),
    );
    if (_currentMedia.id == target.id && _pendingLiveChannel == null) return;
    _pendingLiveChannel = target;
    _retryAfterOpen = false;
    if (!_openInProgress) _applyPendingLiveChannel();
  }

  void _applyPendingLiveChannel() {
    final next = _pendingLiveChannel;
    _pendingLiveChannel = null;
    if (next == null || !_canNavigateLive || !_app.canUseMedia(next)) return;
    if (_currentMedia.id == next.id) return;
    _retryController.reset();
    _playbackHealthy = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _lastSavedPosition = Duration.zero;
    _updatePlayerState(() {
      _activeLiveMedia = next;
      _completed = false;
      _failure = null;
    });
    unawaited(_open(retry: true));
  }

  void _showPlaybackFailure(String message) {
    if (!mounted || _sessionRevoked || _sourceUnavailable) return;
    _liveNoticeTimer?.cancel();
    _liveNotice.value = null;
    _playbackHealthy = false;
    _updatePlayerState(() {
      _opening = false;
      _failure = message;
    });
    _retryController.reportFailure();
  }

  void _markPlaybackHealthy() {
    if (!mounted ||
        _nativeDisposed ||
        _sessionRevoked ||
        _sourceUnavailable ||
        _reloadingSource ||
        !_player.state.playing ||
        _player.state.buffering ||
        _playbackHealthy) {
      return;
    }
    _playbackHealthy = true;
    _retryAfterOpen = false;
    _playbackFailed = false;
    _retryController.playbackRecovered();
    _updatePlayerState(() {
      _opening = false;
      _failure = null;
    });
  }

  void _retryPlayback({bool manual = false}) {
    if (!mounted ||
        _nativeDisposed ||
        _sessionRevoked ||
        _sourceUnavailable ||
        (!manual && _failure == null)) {
      return;
    }
    if (manual) _retryController.reset();
    // Close any old error UI immediately. Opening the same Player keeps its
    // fullscreen surface and track controls intact across a reconnect.
    _updatePlayerState(() {
      _opening = true;
      _failure = null;
      _completed = false;
    });
    unawaited(_open(retry: true));
  }

  void _onAccountChanged() {
    if (_app.activeAccount?.id != _playbackAccountId) {
      _stopUnavailable();
      return;
    }
    if (_app.isM3uAccount) {
      if (!_app.canUseMedia(_currentMedia)) _stopUnavailable();
      return;
    }
    if (_credentials?.protected != true) return;
    if (_credentials!.linkExpired) {
      _revokeSession();
      return;
    }
    if (_playbackFailed &&
        _app.credentials?.sourceScope != _credentials.sourceScope) {
      _stopUnavailable();
    }
  }

  void _revokeSession() {
    if (_sessionRevoked) {
      unawaited(_stopNativeSession());
      return;
    }
    _sessionRevoked = true;
    _liveCatalogCancellation?.cancel();
    _pendingLiveChannel = null;
    _queuedChannelNumber = null;
    _queuedChannelSteps = 0;
    _channelInput.clear();
    _liveNoticeTimer?.cancel();
    _liveNotice.value = null;
    _retryAfterOpen = false;
    _retryController.cancelPending();
    _recordProgress(_currentMedia);
    unawaited(_stopNativeSession());
    if (mounted) {
      _updatePlayerState(() {
        _opening = false;
        _failure = context.l10n.protectedExpired;
      });
    }
  }

  void _stopUnavailable() {
    if (_sourceUnavailable) return;
    _sourceUnavailable = true;
    _liveCatalogCancellation?.cancel();
    _pendingLiveChannel = null;
    _queuedChannelNumber = null;
    _queuedChannelSteps = 0;
    _channelInput.clear();
    _liveNoticeTimer?.cancel();
    _liveNotice.value = null;
    _retryAfterOpen = false;
    _retryController.cancelPending();
    _recordProgress(_currentMedia);
    unawaited(_stopNativeSession());
    if (mounted) {
      _updatePlayerState(() {
        _opening = false;
        _failure = context.l10n.updatedSourceExplanation;
      });
    }
  }

  Future<void> _stopNativeSession() async {
    if (_nativeDisposed) return;
    unawaited(_restream?.stop());
    try {
      await _player.stop();
    } catch (_) {
      // Revocation must fail closed even if the backend cannot unload normally.
      await _disposeNativePlayer();
    }
  }

  Future<void> _disposeNativePlayer() async {
    if (_nativeDisposed) return;
    _nativeDisposed = true;
    try {
      await _player.dispose();
    } catch (_) {
      // Native errors may contain provider URLs; never forward them.
    }
  }

  void _recordProgress(MediaEntry media, {bool completed = false}) {
    final library = _personalLibrary;
    final account = _playbackAccountId;
    if (library == null || account == null || media.kind == LibraryKind.live) {
      return;
    }
    if (!completed && _position <= Duration.zero) {
      return;
    }
    final duration = _duration;
    final finished =
        completed ||
        PlaybackPolicy.isComplete(
          positionMs: _position.inMilliseconds,
          durationMs: duration.inMilliseconds,
        );
    unawaited(
      library
          .saveProgress(
            accountId: account,
            media: media,
            seriesTitle: widget.seriesTitle,
            position: _position,
            duration: duration,
            completed: finished,
          )
          .catchError((Object _) {
            // Database errors are surfaced by the library, never by the native player.
          }),
    );
  }

  Future<Duration?> _resumePosition() async {
    final library = _personalLibrary;
    final accountId = _playbackAccountId;
    if (library == null ||
        accountId == null ||
        _currentMedia.kind == LibraryKind.live ||
        // A decrypting restream emits a live-edge MPEG-TS without a seek
        // index, so resuming into a position is not possible.
        _drmFor(_currentMedia) != null) {
      return null;
    }
    try {
      final previous = await library.progressFor(accountId, _currentMedia);
      if (!mounted ||
          previous == null ||
          !PlaybackPolicy.canResume(
            positionMs: previous.positionMs,
            durationMs: previous.durationMs,
            completed: previous.completed,
          )) {
        return null;
      }
      final shouldResume = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.l10n.resumePlaybackQuestion),
          content: Text(
            context.l10n.resumeAt(
              _formatTime(Duration(milliseconds: previous.positionMs)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.l10n.startOver),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.l10n.resume),
            ),
          ],
        ),
      );
      if (!mounted) {
        return null;
      }
      if (shouldResume == false) {
        // Starting over must clear the prior completed/hidden state.
        return null;
      }
      return shouldResume == true
          ? Duration(milliseconds: previous.positionMs)
          : null;
    } catch (_) {
      return null;
    }
  }

  String _formatTime(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// The playlist-declared protection of an entry, if any. Xtream sources
  /// never carry DRM metadata.
  M3uDrm? _drmFor(MediaEntry entry) =>
      _app.isM3uAccount ? _app.playlistStream(entry)?.drm : null;

  String _qualityButtonLabel() {
    final qualities = _drmQualities;
    if (qualities == null || qualities.isEmpty) return '';
    final selected = _drmBandwidth;
    if (selected == null) return context.l10n.qualityAuto;
    final nearest = qualities.reduce(
      (a, b) => (a.bandwidth - selected).abs() <= (b.bandwidth - selected).abs()
          ? a
          : b,
    );
    return nearest.label;
  }

  String _qualityOptionLabel(DashQuality quality) {
    final megabits = (quality.bandwidth / 1000000).toStringAsFixed(1);
    return '${quality.label} · $megabits Mbps';
  }

  void _showFatalFailure(String message) {
    // Unsupported protection and unresolvable keys must not enter the
    // automatic retry loop: repeating them cannot succeed. Manual retry
    // stays available from the failure view.
    if (!mounted || _sessionRevoked || _sourceUnavailable) return;
    _retryController.cancelPending();
    _updatePlayerState(() {
      _opening = false;
      _failure = message;
    });
  }

  Future<Media?> _mediaFor(
    MediaEntry entry,
    AccountCredentials? credentials,
  ) async {
    if (!_app.isM3uAccount) {
      final uri = _api.streamUrl(credentials!, entry, liveFormat: _liveFormat);
      return Media(uri.toString(), httpHeaders: _network.mediaHeaders);
    }
    final stream = _app.playlistStream(entry);
    if (stream == null) {
      throw StateError('The M3U source is unavailable.');
    }
    final drm = stream.drm;
    if (drm != null) return _protectedMedia(stream, drm);
    // Pipe headers are an exact per-item override. Do not merge the
    // global User-Agent when a playlist supplies its own headers.
    return Media(
      stream.uri.toString(),
      httpHeaders: stream.headers.isEmpty
          ? _network.mediaHeaders
          : stream.headers,
    );
  }

  Future<Media?> _protectedMedia(M3uStream stream, M3uDrm drm) async {
    if (!drm.isSupported) {
      _showFatalFailure(context.l10n.drmUnsupported);
      return null;
    }
    Map<String, String>? keys;
    try {
      keys = await _clearKeys(drm);
    } on AppException catch (_) {
      if (mounted) _showFatalFailure(context.l10n.drmLicenseFetchFailed);
      return null;
    }
    if (!mounted) return null;
    if (keys == null || keys.isEmpty) {
      _showFatalFailure(context.l10n.drmLicenseFetchFailed);
      return null;
    }
    try {
      _restream ??= ClearKeyRestream(
        manifestFetcher: DashManifestFetcher(_network.dio),
      );
      final playback = await _restream!.start(
        source: stream.uri,
        headers: stream.headers.isEmpty
            ? _network.mediaHeaders
            : stream.headers,
        keys: keys,
        targetBandwidth: _drmBandwidth,
      );
      _drmQualities = playback.qualities;
      return Media(playback.playbackUrl.toString());
    } on AppException catch (_) {
      if (mounted) _showFatalFailure(context.l10n.drmRestreamFailed);
      return null;
    }
  }

  /// Inline ClearKey pairs are used verbatim; a license server is queried
  /// once per playback attempt and its octet keys are converted to hex.
  Future<Map<String, String>?> _clearKeys(M3uDrm drm) async {
    if (drm.keys.isNotEmpty) return drm.keys;
    final licenseUrl = drm.licenseUrl;
    if (licenseUrl == null) return null;
    final client = _licenseClient ??= ClearKeyLicenseClient(_network.dio);
    return client.fetch(
      licenseUrl,
      drm.licenseHeaders.isEmpty
          ? _network.mediaHeaders
          : drm.licenseHeaders,
    );
  }

  Future<void> _open({bool retry = false}) async {
    // Player tuning must precede the first media open.
    await _tuned;
    if (!mounted || _nativeDisposed || _sessionRevoked || _sourceUnavailable) {
      return;
    }
    // A retry can arrive while the previous asynchronous open is still
    // completing. Queue at most one reload instead of racing two opens.
    if (_openInProgress) {
      if (retry) _retryAfterOpen = true;
      return;
    }
    _openInProgress = true;
    try {
      await _performOpen(retry: retry);
    } finally {
      _openInProgress = false;
      if (_pendingLiveChannel != null) {
        _retryAfterOpen = false;
        _applyPendingLiveChannel();
      } else if (_retryAfterOpen &&
          mounted &&
          !_nativeDisposed &&
          !_sessionRevoked &&
          !_sourceUnavailable) {
        _retryAfterOpen = false;
        unawaited(_open(retry: true));
      }
    }
  }

  Future<void> _performOpen({required bool retry}) async {
    final initialCredentials = _credentials;
    // Protected credentials can be refreshed after a 401/403. Reuse only the
    // current credentials for the same protected account, never a new source.
    final credentials =
        initialCredentials?.protected == true &&
            _app.credentials?.sourceScope == initialCredentials?.sourceScope
        ? _app.credentials
        : initialCredentials;
    if (initialCredentials?.protected == true) {
      if (initialCredentials!.linkExpired ||
          (credentials?.linkExpired ?? false) ||
          _sessionRevoked) {
        _revokeSession();
        return;
      }
      if (_app.credentials?.sourceScope != initialCredentials.sourceScope) {
        _stopUnavailable();
        return;
      }
    }
    if (credentials == null && !_app.isM3uAccount) {
      if (mounted) {
        _updatePlayerState(() {
          _opening = false;
          _failure = context.l10n.mediaResourceOpenFailed;
        });
      }
      return;
    }
    _playbackHealthy = false;
    _retryController.playbackInterrupted();
    _updatePlayerState(() {
      _opening = true;
      _completed = false;
      _failure = null;
      _playbackFailed = false;
    });
    try {
      // Reopening a stream must not show the resume dialog again. For VOD,
      // retain the position from before the failed connection.
      final resumeAt = retry
          ? (_currentMedia.kind != LibraryKind.live &&
                    _position > Duration.zero &&
                    PlaybackPolicy.canResume(
                      positionMs: _position.inMilliseconds,
                      durationMs: _duration.inMilliseconds,
                      completed: false,
                    )
                ? _position
                : null)
          : await _resumePosition();
      if (!mounted || _nativeDisposed) return;
      if (credentials != null &&
          credentials.protected &&
          _app.credentials?.sourceScope != credentials.sourceScope) {
        _stopUnavailable();
        return;
      }
      if (retry) {
        // A fresh open, rather than play(), is needed to request a new HLS
        // redirect/token when the provider's previous URL has expired.
        _reloadingSource = true;
        try {
          await _player.stop();
        } finally {
          _reloadingSource = false;
        }
        if (!mounted || _nativeDisposed) return;
      }
      // A protected entry needs a decrypting restream that exists only for
      // the media being played. Queues holding such entries therefore open
      // as single items and every navigation re-opens through this path.
      final hasProtectedEntries = _items.any(
        (entry) => _drmFor(entry) != null,
      );
      _singleItemOpen = hasProtectedEntries;
      if (!hasProtectedEntries) {
        _drmQualities = null;
      }
      final List<Media> items;
      if (hasProtectedEntries) {
        final media = await _mediaFor(_currentMedia, credentials);
        if (!mounted || _nativeDisposed) return;
        if (media == null) return;
        items = [media];
      } else {
        // Plain entries never fail fatally; the null branch is DRM-only.
        items = [for (final entry in _items) (await _mediaFor(entry, credentials))!];
      }
      await _player.setPlaylistMode(PlaylistMode.none);
      if (!mounted || _nativeDisposed) return;
      if (credentials?.linkExpired == true || _sessionRevoked) {
        _revokeSession();
        return;
      }
      if (credentials != null &&
          credentials.protected &&
          _app.credentials?.sourceScope != credentials.sourceScope) {
        _stopUnavailable();
        return;
      }
      await _player.open(
        Playlist(items, index: _singleItemOpen ? 0 : _currentIndex),
      );
      if (!mounted || _nativeDisposed) return;
      if (credentials?.linkExpired == true || _sessionRevoked) {
        _revokeSession();
        return;
      }
      if (credentials != null &&
          credentials.protected &&
          _app.credentials?.sourceScope != credentials.sourceScope) {
        _stopUnavailable();
        return;
      }
      if (resumeAt != null) {
        try {
          await _player.seek(resumeAt);
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text(context.l10n.resumeNotSupported)),
            );
          }
        }
      }
    } catch (_) {
      if (mounted) {
        if (credentials?.linkExpired == true) {
          _revokeSession();
        } else {
          _playbackFailed = true;
          _showPlaybackFailure(context.l10n.mediaResourceOpenFailed);
          _onAccountChanged();
        }
      }
    } finally {
      if (mounted && !_nativeDisposed) {
        _updatePlayerState(() => _opening = false);
      }
    }
  }

  Future<void> _goTo(int index) async {
    if (_sessionRevoked ||
        _sourceUnavailable ||
        (_credentials?.linkExpired ?? false) ||
        index < 0 ||
        index >= _items.length) {
      return;
    }
    _retryController.reset();
    _retryAfterOpen = false;
    _playbackHealthy = false;
    _recordProgress(_currentMedia);
    _position = Duration.zero;
    _duration = Duration.zero;
    _lastSavedPosition = Duration.zero;
    _pendingManualIndex = index;
    _updatePlayerState(() {
      _currentIndex = index;
      _completed = false;
      _failure = null;
    });
    try {
      if (_singleItemOpen) {
        _pendingManualIndex = null;
        await _open(retry: true);
      } else {
        await _player.jump(index);
      }
    } catch (_) {
      if (mounted) {
        _showPlaybackFailure(context.l10n.episodeSwitchFailed);
      }
    }
  }

  Future<void> _releasePlayer() async {
    try {
      await _accessRevocations?.cancel();
      await _errors?.cancel();
      await _playlistUpdates?.cancel();
      await _completionUpdates?.cancel();
      await _positionUpdates?.cancel();
      await _durationUpdates?.cancel();
      await _playingUpdates?.cancel();
      await _bufferingUpdates?.cancel();
    } finally {
      // A subscription cancellation failure must not leak native resources.
      try {
        await _disposeNativePlayer();
      } catch (_) {
        // The UI is already disposed. Do not emit a widget error or reveal a
        // provider URL from a native player exception.
      }
      await _restream?.stop();
      _restream = null;
    }
  }

  @override
  void dispose() {
    _retryAfterOpen = false;
    _liveCatalogCancellation?.cancel();
    _liveNoticeTimer?.cancel();
    _channelInput.dispose();
    _retryController.dispose();
    _app.removeListener(_onAccountChanged);
    _recordProgress(_currentMedia);
    unawaited(_releasePlayer().catchError((Object _) {}));
    _videoStatus.dispose();
    _liveNotice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = _currentMedia;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: _isLive ? _onChannelKey : null,
      child: ResponsivePlayerFrame(
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 5, 0),
          child: Row(
            children: [
              Icon(
                Icons.play_circle_outline,
                color: theme.colorScheme.primary,
                size: 21,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    if (_isSeriesQueue)
                      Text(
                        'S${current.seasonNumber ?? '?'} E${current.episodeNumber ?? '?'} · ${_currentIndex + 1} of ${_items.length} · Auto-play on',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppPalette.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (_isSeriesQueue) ...[
                IconButton(
                  tooltip: context.l10n.previousEpisode,
                  onPressed:
                      _hasPrevious && !_sessionRevoked && !_sourceUnavailable
                      ? () => _goTo(_currentIndex - 1)
                      : null,
                  icon: const Icon(
                    Icons.skip_previous_rounded,
                    color: Colors.white,
                  ),
                ),
                IconButton(
                  key: const Key('nextEpisode'),
                  tooltip: context.l10n.nextEpisode,
                  onPressed: _hasNext && !_sessionRevoked && !_sourceUnavailable
                      ? () => _goTo(_currentIndex + 1)
                      : null,
                  icon: const Icon(
                    Icons.skip_next_rounded,
                    color: Colors.white,
                  ),
                ),
              ],
              if (current.kind == LibraryKind.live &&
                  !_sessionRevoked &&
                  !_sourceUnavailable)
                FavoriteToggleButton(media: current, onDarkSurface: true),
              // The TS/HLS switch changes Xtream URL generation only.
              // M3U streams already provide their exact media URL.
              if (current.kind == LibraryKind.live &&
                  !_app.isM3uAccount &&
                  !_sessionRevoked &&
                  !_sourceUnavailable)
                PopupMenuButton<String>(
                  tooltip: context.l10n.liveStreamFormat,
                  onSelected: (value) {
                    if (_liveFormat == value) return;
                    _liveFormat = value;
                    _retryPlayback(manual: true);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'm3u8', child: Text('HLS (.m3u8)')),
                    PopupMenuItem(value: 'ts', child: Text('MPEG-TS (.ts)')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _liveFormat.toUpperCase(),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              // Decrypting restreams expose the provider's rendition list;
              // picking one reopens the restream with the new target.
              if (_drmQualities != null &&
                  _drmQualities!.length > 1 &&
                  !_sessionRevoked &&
                  !_sourceUnavailable)
                PopupMenuButton<int>(
                  tooltip: context.l10n.playbackQuality,
                  onSelected: (value) {
                    final target = value <= 0 ? null : value;
                    if (target == _drmBandwidth) return;
                    _drmBandwidth = target;
                    _retryPlayback(manual: true);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 0,
                      child: Text(context.l10n.qualityAuto),
                    ),
                    for (final quality in _drmQualities!)
                      PopupMenuItem(
                        value: quality.bandwidth,
                        child: Text(_qualityOptionLabel(quality)),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _qualityButtonLabel(),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              if (!_sessionRevoked && !_sourceUnavailable)
                PlaybackTrackMenu(player: _player),
              IconButton(
                tooltip: context.l10n.closePlayer,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ],
          ),
        ),
        video: Video(
          controller: _video,
          fit: BoxFit.contain,
          fill: Colors.black,
          controls: _videoControls,
        ),
      ),
    );
  }
}
