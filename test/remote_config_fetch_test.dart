import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moveoone_flutter/moveoone_flutter.dart';
import 'package:moveoone_flutter/src/constants.dart';

import 'support/sdk_harness.dart';

void main() {
  test('initialize starts one GET carrying the token, the platform and the library version',
      () async {
    final h = await SdkHarness.start();
    await h.initializeAndFetch();

    final request = h.server.remoteConfigRequests.single;
    expect(request.method, "GET");
    expect(request.uri.path, "/api/remote-config");
    expect(request.authorization, token);
    expect(request.uri.queryParameters, {
      "platform": "flutter",
      "lib_version": libVersion,
    });
  });

  test('initialize returns before the response, and predict meanwhile uses the value set in code',
      () async {
    final h = await SdkHarness.start();
    final release = Completer<void>();
    h.server.remoteConfigReply = (_, __) => Reply.json(
      {"version": 2, "predict_timeout_ms": 3000},
      heldUntil: release.future,
    );
    h.server.predictReply = Reply.json(
      {"prediction_probability": 0.5, "prediction_binary": false},
      delay: const Duration(milliseconds: 700),
    );
    h.sdk.setPredictTimeout(200);

    h.sdk.initialize(token);
    expect(h.server.remoteConfigAnswered, 0);

    h.sdk.start("screen");
    final before = await h.sdk.predict("model");
    expect(before.message, "Request timed out after 200 milliseconds");
    expect(h.server.remoteConfigAnswered, 0);

    release.complete();
    await until(() => h.server.remoteConfigAnswered == 1, reason: "the answer");
    await settle();

    // The value that arrived mid-session applies to the next call.
    expect((await h.sdk.predict("model")).status, "success");
  });

  test('initialize with an empty token starts no request', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize("");
    h.sdk.initialize("   ");
    await settle(const Duration(milliseconds: 300));
    expect(h.server.requests, isEmpty);
  });

  test('initialize again with the same token after a success makes no request and keeps the values',
      () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    h.remoteConfigIs({"version": 3, "predict_timeout_ms": 900});
    await h.initializeAndFetch();

    h.sdk.initialize(token);
    h.sdk.initialize(token);
    await settle(const Duration(milliseconds: 300));

    expect(h.server.remoteConfigRequests, hasLength(1));
    expect(h.effectiveValues, contains("predict timeout: 900 ms (Remote Config)"));
  });

  test('nothing but initialize starts a Remote Config request', () async {
    final h = await SdkHarness.start();
    await h.initializeAndFetch();
    h.sdk.setFlushInterval(1);
    h.sdk.setMaxBufferSize(10);

    h.sdk.start("screen");
    h.track(25);
    await h.sdk.predict("model");
    h.sdk.updateSessionMetadata({"k": "v"});
    await settle(const Duration(milliseconds: 1300));

    expect(h.server.eventRequests, isNotEmpty);
    expect(h.server.remoteConfigRequests, hasLength(1));
  });

  test('a different token drops the previous values and fetches for the new one',
      () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    h.server.remoteConfigReply = (request, _) => request.authorization == "a"
        ? Reply.json({"version": 3, "predict_timeout_ms": 3000})
        : Reply.json({"version": 7, "max_buffer_size": 20});

    await h.initializeAndFetch("a");
    expect(h.effectiveValues, contains("predict timeout: 3000 ms (Remote Config)"));

    h.sdk.initialize("b");
    // Dropped at once, before the new answer.
    expect(h.logLines, contains("Remote Config dropped"));
    expect(h.effectiveValues, contains("predict timeout: 500 ms (default)"));

    await until(() => h.server.remoteConfigAnswered == 2, reason: "b's answer");
    await settle();
    expect(h.server.remoteConfigRequests.map((r) => r.authorization), ["a", "b"]);
    expect(h.effectiveValues, contains("predict timeout: 500 ms (default)"));
    expect(h.effectiveValues, contains("max buffer size: 20 events (Remote Config)"));
  });

  test('a late response for a token no longer in use is discarded', () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    final releaseA = Completer<void>();
    h.server.remoteConfigReply = (request, _) => request.authorization == "a"
        ? Reply.json(
            {"version": 3, "predict_timeout_ms": 3000},
            heldUntil: releaseA.future,
          )
        : Reply.json({"version": 7, "max_buffer_size": 20});

    h.sdk.initialize("a");
    await until(() => h.server.remoteConfigRequests.length == 1);
    await h.initializeAndFetch("b");

    releaseA.complete();
    await until(() => h.server.remoteConfigAnswered == 2, reason: "a's answer");
    await settle();

    expect(h.logLines, isNot(contains("Remote Config version 3 received")));
    expect(h.effectiveValues, contains("predict timeout: 500 ms (default)"));
    expect(h.effectiveValues, contains("max buffer size: 20 events (Remote Config)"));
  });

  test('several tokens in a row, answered out of order, leave one token in use for requests and Remote Config alike',
      () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    const tokens = ["t1", "t2", "t3", "t4", "t5"];
    // The earlier the token, the later its answer.
    h.server.remoteConfigReply = (request, _) {
      final n = tokens.indexOf(request.authorization!) + 1;
      return Reply.json(
        {"version": n, "predict_timeout_ms": 1000 + n, "max_buffer_size": 10},
        delay: Duration(milliseconds: (tokens.length - n) * 80),
      );
    };

    for (final t in tokens) {
      h.sdk.initialize(t);
    }
    await until(() => h.server.remoteConfigAnswered == 5, reason: "all answers");
    await settle();

    expect(h.effectiveValues, contains("predict timeout: 1005 ms (Remote Config)"));

    h.sdk.start("screen");
    h.track(9);
    await h.sdk.predict("model");
    await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

    expect(h.server.eventRequests.single.authorization, "t5");
    expect(h.server.predictRequests.single.authorization, "t5");
    final report = h.server.latencyRequests.single;
    expect(report.authorization, "t5");
    expect(report.json["latency_data"], {
      "predict_timeout_ms": "1005",
      "remote_config_version": "5",
    });
  });

  test('a new SDK instance starts at version 0 with nothing set, even after an earlier one fetched',
      () async {
    final first = await SdkHarness.start();
    first.remoteConfigIs({"version": 5, "predict_timeout_ms": 3000});
    await first.initializeAndFetch();

    final logs = <String>[];
    final never = Completer<void>();
    first.server.remoteConfigReply =
        (_, __) => Reply.json({"version": 5}, heldUntil: never.future);
    final second = MoveoOne.forTesting(
      eventServiceEndpoint: first.server.eventEndpoint,
      dolphinBaseUrl: first.server.baseUrl,
      logSink: logs.add,
    );
    second.setLogging(true);
    second.initialize(token);
    second.start("screen");
    await second.predict("model");
    await until(() => first.server.latencyRequests.isNotEmpty, reason: "a report");

    expect(logs.map(SdkHarness.withoutPrefix), contains("predict timeout: 500 ms (default)"));
    expect(first.server.latencyRequests.single.json["latency_data"], {
      "predict_timeout_ms": "500",
      "remote_config_version": "0",
    });
  });

  test('a redirect is not followed, so the token goes nowhere else', () async {
    final h = await SdkHarness.start(
      remoteConfigRetryDelay: const Duration(milliseconds: 50),
    );
    h.sdk.setLogging(true);
    h.server.remoteConfigReply = (_, __) => Reply(
      302,
      "",
      headers: {"location": "${h.server.baseUrl}/elsewhere"},
    );

    await h.initializeAndFetch();
    await settle(const Duration(milliseconds: 300));

    expect(h.server.requests.map((r) => r.path), ["/api/remote-config"]);
    expect(h.logLines, contains("Remote Config fetch failed: status 302"));
  });
}
