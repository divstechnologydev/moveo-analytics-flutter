import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/sdk_harness.dart';

const _retryDelay = Duration(milliseconds: 150);

/// A failed fetch: how the server answers, the reason logged, and whether the
/// SDK tries once more.
class _Failure {
  final String name;
  final Reply reply;
  final String logged;
  final bool retried;
  final Duration fetchTimeout;

  const _Failure(
    this.name,
    this.reply,
    this.logged, {
    required this.retried,
    this.fetchTimeout = const Duration(seconds: 10),
  });
}

void main() {
  final failures = [
    const _Failure("a dropped connection", Reply.dropped(),
        "no response from the network", retried: true),
    _Failure(
      "a timeout",
      Reply.json({"version": 1}, heldUntil: Completer<void>().future),
      "no response from the network",
      retried: true,
      fetchTimeout: const Duration(milliseconds: 200),
    ),
    const _Failure("status 500", Reply.status(500), "status 500", retried: true),
    const _Failure("status 503", Reply.status(503), "status 503", retried: true),
    const _Failure("a rejected token", Reply.status(401), "status 401",
        retried: false),
    const _Failure("status 404", Reply.status(404), "status 404", retried: false),
    const _Failure("a body that is not JSON", Reply(200, "<html>"),
        "undecodable body", retried: false),
    const _Failure("a body that is not a JSON object", Reply(200, "[1, 2]"),
        "undecodable body", retried: false),
  ];

  for (final failure in failures) {
    test('${failure.name}: logged, nothing thrown, values kept, ${failure.retried ? "retried exactly once" : "not retried"}',
        () async {
      final h = await SdkHarness.start(
        remoteConfigRetryDelay: _retryDelay,
        remoteConfigFetchTimeout: failure.fetchTimeout,
      );
      h.sdk.setLogging(true);
      h.sdk.setPredictTimeout(800);
      h.server.remoteConfigReply = (_, __) => failure.reply;

      h.sdk.initialize(token);
      await until(
        () => h.logLines.contains("Remote Config fetch failed: ${failure.logged}"),
        reason: "the failure to be logged",
      );

      // Long enough for the retry, its own failure, and any further attempt.
      await settle(_retryDelay * 4 + failure.fetchTimeout * (failure.retried && failure.fetchTimeout.inSeconds < 1 ? 2 : 0));
      expect(h.server.remoteConfigRequests, hasLength(failure.retried ? 2 : 1));
      if (failure.retried) {
        final requests = h.server.remoteConfigRequests;
        final gap = requests[1].at.difference(requests[0].at);
        expect(gap, greaterThanOrEqualTo(_retryDelay));
      }

      // The SDK carries on with the value set in code and the defaults.
      expect(h.effectiveValues, [
        "predict timeout: 800 ms (Option)",
        "max buffer size: 500 events (default)",
        "flush interval: 10000 ms (default)",
        "logging: on (Option)",
        "latency tracking: on (default)",
      ]);
      h.sdk.start("screen");
      expect((await h.sdk.predict("model")).status, "success");
    });
  }

  test('a retry that succeeds puts the values into effect', () async {
    final h = await SdkHarness.start(remoteConfigRetryDelay: _retryDelay);
    h.sdk.setLogging(true);
    h.server.remoteConfigReply = (_, nth) => nth == 1
        ? const Reply.dropped()
        : Reply.json({"version": 4, "predict_timeout_ms": 900});

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 2, reason: "the retry");
    await settle();

    expect(h.logLines, contains("Remote Config version 4 received"));
    expect(h.effectiveValues, contains("predict timeout: 900 ms (Remote Config)"));
  });

  test('initialize again after a failure starts one new request with its own single retry',
      () async {
    final h = await SdkHarness.start(remoteConfigRetryDelay: _retryDelay);
    h.server.remoteConfigReply = (_, __) => const Reply.status(503);

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 2, reason: "the retry");
    await settle(_retryDelay * 3);
    expect(h.server.remoteConfigRequests, hasLength(2));

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 4, reason: "the retry");
    await settle(_retryDelay * 3);
    expect(h.server.remoteConfigRequests, hasLength(4));
  });

  test('a retry that is due after the token changed makes no request', () async {
    final h = await SdkHarness.start(remoteConfigRetryDelay: _retryDelay);
    h.server.remoteConfigReply = (request, _) => request.authorization == "a"
        ? const Reply.status(503)
        : Reply.json({"version": 1});

    h.sdk.initialize("a");
    await until(() => h.server.remoteConfigAnswered == 1, reason: "a's failure");
    await h.initializeAndFetch("b");
    await settle(_retryDelay * 3);

    expect(h.server.remoteConfigRequests.map((r) => r.authorization), ["a", "b"]);
  });

  test('a retry that is due after the values arrived makes no request', () async {
    final h = await SdkHarness.start(remoteConfigRetryDelay: _retryDelay);
    h.server.remoteConfigReply = (_, nth) =>
        nth == 1 ? const Reply.status(503) : Reply.json({"version": 1});

    // The second call lands before the first answer, so it also fetches.
    h.sdk.initialize(token);
    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 2, reason: "both answers");
    await settle(_retryDelay * 3);

    expect(h.server.remoteConfigRequests, hasLength(2));
  });

  test('tracking and predict do not wait for the retry', () async {
    final h = await SdkHarness.start(
      remoteConfigRetryDelay: const Duration(seconds: 2),
    );
    h.server.remoteConfigReply = (_, __) => const Reply.status(503);
    h.sdk.setMaxBufferSize(10);

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 1, reason: "the failure");
    h.sdk.start("screen");
    h.track(9);
    expect((await h.sdk.predict("model")).status, "success");
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

    expect(h.server.remoteConfigRequests, hasLength(1));
  });
}
