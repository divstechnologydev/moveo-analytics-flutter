import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moveoone_flutter/src/constants.dart';

import 'support/sdk_harness.dart';

Future<Map<String, dynamic>> _reportAfterPredict(SdkHarness h) async {
  final before = h.server.latencyRequests.length;
  await h.sdk.predict("model-1");
  await until(() => h.server.latencyRequests.length > before, reason: "a report");
  return h.server.latencyRequests.last.json;
}

void main() {
  test('a report records the timeout used and the Remote Config version, as text',
      () async {
    final h = await SdkHarness.start();
    h.sdk.setPredictTimeout(700);
    h.remoteConfigIs({"version": 3, "predict_timeout_ms": 800});
    await h.initializeAndFetch();
    h.sdk.start("screen");

    final report = await _reportAfterPredict(h);

    expect(report["latency_data"], {
      "predict_timeout_ms": "800",
      "remote_config_version": "3",
    });
    // The rest of the report is as before.
    expect(report.keys.toSet(), {
      "model_id",
      "session_id",
      "client",
      "total_execution_time_ms",
      "latency_data",
    });
    expect(report["model_id"], "model-1");
    expect(report["session_id"], startsWith("sid_"));
    expect(report["client"], "flutter");
    expect(report["total_execution_time_ms"], isA<int>());
    expect(h.server.latencyRequests.single.authorization, token);
  });

  test('the recorded timeout is the one in effect: the value set in code, or the default',
      () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs({"version": 2});
    await h.initializeAndFetch();
    h.sdk.start("screen");

    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "500",
      "remote_config_version": "2",
    });

    h.sdk.setPredictTimeout(700);
    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "700",
      "remote_config_version": "2",
    });
  });

  test('before any successful fetch, the recorded version is 0', () async {
    final h = await SdkHarness.start();
    h.server.remoteConfigReply = (_, __) => const Reply.status(404);
    await h.initializeAndFetch();
    h.sdk.start("screen");

    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "500",
      "remote_config_version": "0",
    });
  });

  test('reports after a timed-out and after a failed prediction carry both keys',
      () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs({"version": 3, "predict_timeout_ms": 150});
    await h.initializeAndFetch();
    h.sdk.start("screen");

    h.server.predictReply = Reply.json({}, delay: const Duration(seconds: 1));
    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "150",
      "remote_config_version": "3",
    });

    h.server.predictReply = const Reply.status(404);
    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "150",
      "remote_config_version": "3",
    });
  });

  test('a Remote Config arriving during a call changes neither value for that call',
      () async {
    final h = await SdkHarness.start();
    final release = Completer<void>();
    h.server.remoteConfigReply = (_, __) => Reply.json(
      {"version": 9, "predict_timeout_ms": 3000},
      heldUntil: release.future,
    );
    h.server.predictReply = Reply.json(
      {"prediction_probability": 0.5, "prediction_binary": false},
      delay: const Duration(milliseconds: 300),
    );
    h.sdk.initialize(token);
    h.sdk.start("screen");

    final prediction = h.sdk.predict("model-1");
    release.complete();
    await prediction;
    await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");
    expect(h.server.latencyRequests.single.json["latency_data"], {
      "predict_timeout_ms": "500",
      "remote_config_version": "0",
    });

    expect((await _reportAfterPredict(h))["latency_data"], {
      "predict_timeout_ms": "3000",
      "remote_config_version": "9",
    });
  });

  test('the session-start event is unchanged', () async {
    final h = await SdkHarness.start();
    h.remoteConfigIs({"version": 3, "max_buffer_size": 10});
    await h.initializeAndFetch();
    h.sdk.start("screen", metadata: {"app_version": "2.0"});
    h.track(9);
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

    final request = h.server.eventRequests.single;
    expect(request.json.keys, ["events"]);
    final start = (request.json["events"] as List).first as Map<String, dynamic>;
    expect(start.keys.toSet(), {"c", "type", "t", "prop", "meta", "additionalMeta", "sId"});
    expect(start["c"], "screen");
    expect(start["type"], "start_session");
    expect(start["prop"], isEmpty);
    expect(start["meta"], {"app_version": "2.0", "libVersion": libVersion});
    expect(start["additionalMeta"], isEmpty);
  });
}
