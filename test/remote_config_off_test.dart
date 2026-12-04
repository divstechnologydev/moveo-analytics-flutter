import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'support/sdk_harness.dart';

const _everythingSetRemotely = {
  "version": 9,
  "predict_timeout_ms": 1200,
  "max_buffer_size": 50,
  "flush_interval_ms": 2500,
  "logging_enabled": false,
  "latency_tracking_enabled": false,
};

void main() {
  test('with Remote Config off, initialize makes no Remote Config request',
      () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs(_everythingSetRemotely);
    h.sdk.setLogging(true);

    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.initialize(token, remoteConfigEnabled: false);
    await settle(const Duration(milliseconds: 400));

    expect(h.server.requests, isEmpty);
    expect(h.logLines, contains("Remote Config is off"));
  });

  test('with Remote Config off, all five settings come from code and defaults',
      () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs(_everythingSetRemotely);
    h.sdk.setLogging(true);
    h.sdk.initialize(token, remoteConfigEnabled: false);
    await settle();

    expect(h.effectiveValues, [
      "predict timeout: 500 ms (default)",
      "max buffer size: 500 events (default)",
      "flush interval: 10000 ms (default)",
      "logging: on (Option)",
      "latency tracking: on (default)",
    ]);

    h.sdk.setPredictTimeout(800);
    h.sdk.setMaxBufferSize(200);
    h.sdk.setFlushInterval(20);
    h.sdk.calculateLatency(false);
    expect(h.effectiveValues, [
      "predict timeout: 800 ms (Option)",
      "max buffer size: 200 events (Option)",
      "flush interval: 20000 ms (Option)",
      "logging: on (Option)",
      "latency tracking: off (Option)",
    ]);
  });

  test('with Remote Config off, events and predictions are sent as before and reports record version 0',
      () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs(_everythingSetRemotely);
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.setMaxBufferSize(10);
    h.sdk.start("screen");
    h.track(9);

    expect((await h.sdk.predict("model")).status, "success");
    await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

    expect(h.server.remoteConfigRequests, isEmpty);
    expect(h.server.eventBatchSizes, [10]);
    expect(h.server.eventRequests.single.authorization, token);
    expect(h.server.predictRequests.single.authorization, token);
    expect(h.server.latencyRequests.single.json["latency_data"], {
      "predict_timeout_ms": "500",
      "remote_config_version": "0",
    });
  });

  test('turning it off in the same launch drops the remote values from use',
      () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    h.remoteConfigIs({"version": 9, "predict_timeout_ms": 1200});
    await h.initializeAndFetch();
    expect(h.effectiveValues, contains("predict timeout: 1200 ms (Remote Config)"));

    h.sdk.initialize(token, remoteConfigEnabled: false);

    expect(h.logLines, contains("Remote Config dropped"));
    expect(h.effectiveValues, contains("predict timeout: 500 ms (default)"));
    h.sdk.start("screen");
    await h.sdk.predict("model");
    await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");
    expect(
      h.server.latencyRequests.single.json["latency_data"]["remote_config_version"],
      "0",
    );
    expect(h.server.remoteConfigRequests, hasLength(1));
  });

  test('a response still in flight when it is turned off is discarded', () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    final release = Completer<void>();
    h.server.remoteConfigReply = (_, __) => Reply.json(
      {"version": 9, "predict_timeout_ms": 1200},
      heldUntil: release.future,
    );

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigRequests.length == 1);
    h.sdk.initialize(token, remoteConfigEnabled: false);
    release.complete();
    await until(() => h.server.remoteConfigAnswered == 1, reason: "the answer");
    await settle();

    expect(h.logLines, isNot(contains("Remote Config version 9 received")));
    expect(h.effectiveValues, contains("predict timeout: 500 ms (default)"));
  });

  test('a retry that is due after it was turned off makes no request', () async {
    final h = await SdkHarness.start(
      remoteConfigRetryDelay: const Duration(milliseconds: 150),
    );
    h.server.remoteConfigReply = (_, __) => const Reply.status(503);

    h.sdk.initialize(token);
    await until(() => h.server.remoteConfigAnswered == 1, reason: "the failure");
    h.sdk.initialize(token, remoteConfigEnabled: false);
    await settle(const Duration(milliseconds: 600));

    expect(h.server.remoteConfigRequests, hasLength(1));
  });

  test('turning it on again starts a fetch', () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    h.remoteConfigIs({"version": 9, "predict_timeout_ms": 1200});

    h.sdk.initialize(token, remoteConfigEnabled: false);
    await settle();
    expect(h.server.remoteConfigRequests, isEmpty);

    await h.initializeAndFetch();
    expect(h.server.remoteConfigRequests, hasLength(1));
    expect(h.effectiveValues, contains("predict timeout: 1200 ms (Remote Config)"));
  });
}
