import 'remote_config.dart';

/// What one `predict` call runs under, all taken at the same moment.
class ForOnePredict {
  final String token;
  final int predictTimeoutMs;

  /// 0 when no Remote Config has been fetched for the token in this launch.
  final int remoteConfigVersion;

  const ForOnePredict(
    this.token,
    this.predictTimeoutMs,
    this.remoteConfigVersion,
  );
}

/// The one place that decides which value is in effect for each setting the
/// Remote Config covers: the Remote Config value if one is set, otherwise the
/// value set in code, otherwise the built-in default.
///
/// It also holds the token, so that the token sent on requests and the token
/// whose Remote Config is in effect are one value and cannot disagree.
class EffectiveValues {
  static const int defaultPredictTimeoutMs = 500;
  static const int defaultMaxBufferSize = 500;
  static const int defaultFlushIntervalSeconds = 10;
  static const bool defaultLoggingEnabled = false;
  static const bool defaultLatencyTrackingEnabled = true;

  // The allowed ranges. They are fixed here on purpose: nothing read at run
  // time can widen them. The first two apply to values set in code and to
  // values received in a Remote Config alike.
  static const int minPredictTimeoutMs = 100;
  static const int maxPredictTimeoutMs = 5000;
  static const int minMaxBufferSize = 10;
  static const int maxMaxBufferSize = 5000;
  // For a received value only: the flush interval set in code is not clamped.
  static const int minFlushIntervalMs = 1000;
  static const int maxFlushIntervalMs = 300000;

  // The token in use: sent on every request, and the one whose Remote Config
  // is in use or awaited.
  String _token = "";

  // Values set in code; null until one is set.
  int? _predictTimeoutMsOption;
  int? _maxBufferSizeOption;
  // In whole seconds, as it was given.
  int? _flushIntervalSecondsOption;
  bool? _loggingEnabledOption;
  bool? _latencyTrackingEnabledOption;

  // While Remote Config is off none is fetched, held or put into effect.
  bool _remoteConfigEnabled = true;

  // The Remote Config fetched for the token in this launch. Null until a fetch
  // succeeds and whenever Remote Config is off, which reads as version 0 with
  // nothing set.
  RemoteConfig? _remoteConfig;

  RemoteConfig get _remote => _remoteConfig ?? RemoteConfig.nothingSet;

  String get token => _token;

  /// The token, the predict timeout and the Remote Config version for one
  /// `predict` call, taken together.
  ForOnePredict forOnePredict() =>
      ForOnePredict(_token, predictTimeoutMs, _remote.version);

  int get predictTimeoutMs =>
      _remote.predictTimeoutMs ??
      _predictTimeoutMsOption ??
      defaultPredictTimeoutMs;

  int get maxBufferSize =>
      _remote.maxBufferSize ?? _maxBufferSizeOption ?? defaultMaxBufferSize;

  /// How long the flush timer is scheduled for. The Remote Config holds it in
  /// milliseconds and the value set in code is in whole seconds; this is
  /// either.
  int get flushIntervalMs =>
      _remote.flushIntervalMs ??
      (_flushIntervalSecondsOption ?? defaultFlushIntervalSeconds) * 1000;

  bool get loggingEnabled =>
      _remote.loggingEnabled ?? _loggingEnabledOption ?? defaultLoggingEnabled;

  bool get latencyTrackingEnabled =>
      _remote.latencyTrackingEnabled ??
      _latencyTrackingEnabledOption ??
      defaultLatencyTrackingEnabled;

  /// One line per effective value, stating the value and where it comes from.
  List<String> logDescription() {
    final remote = _remote;
    return [
      "predict timeout: $predictTimeoutMs ms "
          "(${_source(remote.predictTimeoutMs, _predictTimeoutMsOption)})",
      "max buffer size: $maxBufferSize events "
          "(${_source(remote.maxBufferSize, _maxBufferSizeOption)})",
      "flush interval: $flushIntervalMs ms "
          "(${_source(remote.flushIntervalMs, _flushIntervalSecondsOption)})",
      "logging: ${_onOrOff(loggingEnabled)} "
          "(${_source(remote.loggingEnabled, _loggingEnabledOption)})",
      "latency tracking: ${_onOrOff(latencyTrackingEnabled)} "
          "(${_source(remote.latencyTrackingEnabled, _latencyTrackingEnabledOption)})",
    ];
  }

  static String _onOrOff(bool enabled) => enabled ? "on" : "off";

  static String _source(Object? remote, Object? option) =>
      remote != null ? "Remote Config" : (option != null ? "Option" : "default");

  /// Sets the predict timeout and returns the value applied, which differs
  /// from [requestedMs] when that was outside the allowed range.
  int setPredictTimeoutOption(int requestedMs) =>
      _predictTimeoutMsOption = clampPredictTimeoutMs(requestedMs);

  /// Sets the max buffer size and returns the value applied, which differs
  /// from [requestedEvents] when that was outside the allowed range.
  int setMaxBufferSizeOption(int requestedEvents) =>
      _maxBufferSizeOption = clampMaxBufferSize(requestedEvents);

  /// In whole seconds. It is not clamped.
  void setFlushIntervalOption(int seconds) {
    _flushIntervalSecondsOption = seconds;
  }

  void setLoggingOption(bool enabled) {
    _loggingEnabledOption = enabled;
  }

  void setLatencyTrackingOption(bool enabled) {
    _latencyTrackingEnabledOption = enabled;
  }

  /// Makes [token] the token in use and turns Remote Config on or off. A
  /// Remote Config that was fetched for another token, or that is held as
  /// Remote Config is turned off, is dropped in the same step; returns whether
  /// one was.
  bool use(String token, bool remoteConfigEnabled) {
    final keepsRemoteConfig = remoteConfigEnabled && _token == token;
    _token = token;
    _remoteConfigEnabled = remoteConfigEnabled;
    if (keepsRemoteConfig || _remoteConfig == null) {
      return false;
    }
    _remoteConfig = null;
    return true;
  }

  /// Whether a fetch for [token] is still worth making: Remote Config is on,
  /// [token] is the token in use, and no Remote Config has been fetched for it
  /// in this launch.
  bool awaitsRemoteConfig(String token) =>
      _remoteConfigEnabled && _token == token && _remoteConfig == null;

  /// Puts a fetched Remote Config into effect as a whole. One fetched for a
  /// token no longer in use, or arriving after Remote Config was turned off,
  /// is discarded; returns whether it was applied.
  bool apply(RemoteConfig fetched, String fetchedForToken) {
    if (!_remoteConfigEnabled || _token != fetchedForToken) {
      return false;
    }
    _remoteConfig = fetched;
    return true;
  }

  static int clampPredictTimeoutMs(int timeoutMs) =>
      _clamp(timeoutMs, minPredictTimeoutMs, maxPredictTimeoutMs);

  static int clampMaxBufferSize(int events) =>
      _clamp(events, minMaxBufferSize, maxMaxBufferSize);

  static int clampFlushIntervalMs(int intervalMs) =>
      _clamp(intervalMs, minFlushIntervalMs, maxFlushIntervalMs);

  static int _clamp(int value, int min, int max) =>
      value < min ? min : (value > max ? max : value);
}
