import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'constants.dart';
import 'effective_values.dart';

/// The values an organization holds in Moveo One, as fetched, already clamped
/// to the allowed ranges. A value that is not set is null. Held in memory
/// only.
class RemoteConfig {
  /// What holds until a fetch succeeds: version 0 with nothing set.
  static const RemoteConfig nothingSet = RemoteConfig._(0);

  final int version;
  final int? predictTimeoutMs;
  final int? maxBufferSize;
  final int? flushIntervalMs;
  final bool? loggingEnabled;
  final bool? latencyTrackingEnabled;

  const RemoteConfig._(
    this.version, {
    this.predictTimeoutMs,
    this.maxBufferSize,
    this.flushIntervalMs,
    this.loggingEnabled,
    this.latencyTrackingEnabled,
  });

  /// Reads a response body. Unknown fields are ignored, and so is a known
  /// field of the wrong type: a number that is not whole, or anything but true
  /// or false for a switch.
  ///
  /// Throws a [FormatException] when the body is not a JSON object.
  factory RemoteConfig.fromResponseBody(String body) {
    final fields = jsonDecode(body);
    if (fields is! Map) {
      throw const FormatException("not a JSON object");
    }
    final predictTimeoutMs = _wholeNumber(fields["predict_timeout_ms"]);
    final maxBufferSize = _wholeNumber(fields["max_buffer_size"]);
    final flushIntervalMs = _wholeNumber(fields["flush_interval_ms"]);
    return RemoteConfig._(
      _wholeNumber(fields["version"]) ?? 0,
      predictTimeoutMs: predictTimeoutMs == null
          ? null
          : EffectiveValues.clampPredictTimeoutMs(predictTimeoutMs),
      maxBufferSize: maxBufferSize == null
          ? null
          : EffectiveValues.clampMaxBufferSize(maxBufferSize),
      flushIntervalMs: flushIntervalMs == null
          ? null
          : EffectiveValues.clampFlushIntervalMs(flushIntervalMs),
      loggingEnabled: _trueOrFalse(fields["logging_enabled"]),
      latencyTrackingEnabled: _trueOrFalse(fields["latency_tracking_enabled"]),
    );
  }

  // The numbers 0 and 1 and the text "true" are not true or false.
  static bool? _trueOrFalse(Object? value) => value is bool ? value : null;

  static int? _wholeNumber(Object? value) {
    if (value is int) {
      return value;
    }
    // A whole number may arrive written as 500.0.
    if (value is double && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    return null;
  }
}

/// What one Remote Config request came to: a Remote Config, or the reason
/// there is none.
class RemoteConfigFetchResult {
  /// Null when the fetch failed.
  final RemoteConfig? remoteConfig;

  /// Why the fetch failed, for the log; null when it succeeded.
  final String? failure;

  /// Whether the same request might succeed a few seconds later. A 4xx status
  /// or an undecodable body would only be given again.
  final bool mayPassOnRetry;

  const RemoteConfigFetchResult._(
    this.remoteConfig,
    this.failure,
    this.mayPassOnRetry,
  );

  const RemoteConfigFetchResult._failed(String failure, bool mayPassOnRetry)
      : this._(null, failure, mayPassOnRetry);
}

const String _path = "/api/remote-config";
const String _platform = "flutter";

/// Makes one Remote Config request with [token] to the host of
/// [eventServiceEndpoint], the host events are already sent to; nothing in a
/// response can change it. Every failure is reported in the result; nothing is
/// thrown.
Future<RemoteConfigFetchResult> fetchRemoteConfig(
  String eventServiceEndpoint,
  String token,
  Duration timeout,
) async {
  http.Client? client;
  try {
    final uri = Uri.parse(eventServiceEndpoint).replace(
      path: _path,
      queryParameters: {"platform": _platform, "lib_version": libVersion},
    );
    final request = http.Request("GET", uri)
      ..headers["Authorization"] = token
      // The token goes to this host only, wherever a response points.
      ..followRedirects = false;
    client = http.Client();

    final http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } catch (_) {
      // Includes a timeout.
      return const RemoteConfigFetchResult._failed(
        "no response from the network",
        true,
      );
    }

    final status = response.statusCode;
    if (status != 200) {
      return RemoteConfigFetchResult._failed(
        "status $status",
        status >= 500 && status <= 599,
      );
    }
    try {
      final body = utf8.decode(response.bodyBytes);
      return RemoteConfigFetchResult._(
        RemoteConfig.fromResponseBody(body),
        null,
        false,
      );
    } on FormatException {
      return const RemoteConfigFetchResult._failed("undecodable body", false);
    }
  } catch (e) {
    return RemoteConfigFetchResult._failed(e.toString(), false);
  } finally {
    // Also ends a request that was given up on.
    client?.close();
  }
}
