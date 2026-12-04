import 'package:flutter_test/flutter_test.dart';

import 'support/sdk_harness.dart';

void main() {
  test('predict before initialize, before start, or without a model makes no request',
      () async {
    final h = await SdkHarness.start();

    final notInitialized = await h.sdk.predict("model");
    expect(notInitialized.success, isFalse);
    expect(notInitialized.status, "not_initialized");

    h.sdk.initialize(token, remoteConfigEnabled: false);
    final noSession = await h.sdk.predict("model");
    expect(noSession.status, "no_session");

    h.sdk.start("screen");
    final noModel = await h.sdk.predict("  ");
    expect(noModel.status, "invalid_model_id");

    await settle();
    expect(h.server.predictRequests, isEmpty);
    expect(h.server.latencyRequests, isEmpty);
  });

  test('predict sends the buffered events, the session and the token, and returns the prediction',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");
    h.track(2);

    final result = await h.sdk.predict("my model");

    expect(result.success, isTrue);
    expect(result.status, "success");
    expect(result.predictionProbability, 0.87);
    expect(result.predictionBinary, isTrue);

    final request = h.server.predictRequests.single;
    expect(request.method, "POST");
    expect(request.uri.path, "/api/models/my%20model/predict");
    expect(request.authorization, token);
    expect((request.json["events"] as List).length, 3);
    expect(request.json["session_id"], startsWith("sid_"));
  });

  test('existing statuses are unchanged', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");

    h.server.predictReply = Reply.json({"message": "loading"}, status: 202);
    final pending = await h.sdk.predict("model");
    expect(pending.status, "pending");
    expect(pending.message, "loading");

    h.server.predictReply = const Reply.status(404);
    expect((await h.sdk.predict("model")).status, "not_found");

    h.server.predictReply = const Reply.status(401);
    expect((await h.sdk.predict("model")).status, "unauthorized");

    h.server.predictReply = const Reply.dropped();
    final dropped = await h.sdk.predict("model");
    expect(dropped.success, isFalse);
  });

  test('with nothing set, predict times out at 500 ms and says so', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");
    h.server.predictReply = Reply.json({}, delay: const Duration(seconds: 3));

    late final dynamic result;
    final took = await millisecondsFor(() async {
      result = await h.sdk.predict("model");
    });

    expect(result.success, isFalse);
    expect(result.status, "timeout");
    expect(result.message, "Request timed out after 500 milliseconds");
    expect(took, inInclusiveRange(480, 1500));
  });

  test('a response inside the default timeout is not a timeout', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");
    h.server.predictReply = Reply.json(
      {"prediction_probability": 0.5, "prediction_binary": false},
      delay: const Duration(milliseconds: 200),
    );

    expect((await h.sdk.predict("model")).status, "success");
  });

  test('a predict timeout set in code applies to the next predict call',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");
    h.server.predictReply = Reply.json(
      {"prediction_probability": 0.5, "prediction_binary": false},
      delay: const Duration(milliseconds: 900),
    );

    expect((await h.sdk.predict("model")).status, "timeout");

    h.sdk.setPredictTimeout(3000);
    expect((await h.sdk.predict("model")).status, "success");

    h.sdk.setPredictTimeout(200);
    late final dynamic result;
    final took = await millisecondsFor(() async {
      result = await h.sdk.predict("model");
    });
    expect(result.status, "timeout");
    expect(result.message, "Request timed out after 200 milliseconds");
    expect(took, inInclusiveRange(180, 800));
  });

  group('a predict timeout set in code is clamped to 100..5000:', () {
    const cases = {99: 100, 100: 100, 101: 101, 4999: 4999, 5000: 5000, 5001: 5000};
    cases.forEach((requested, applied) {
      test('$requested applies $applied', () async {
        final h = await SdkHarness.start();
        h.sdk.setLogging(true);
        h.sdk.setPredictTimeout(requested);

        expect(
          h.effectiveValues,
          contains("predict timeout: $applied ms (Option)"),
        );
        final clampLine =
            "predict timeout: requested $requested ms is outside the allowed range, applied $applied ms";
        expect(h.logLines.contains(clampLine), requested != applied);
      });
    });

    test('the lower limit is what predict waits for', () async {
      final h = await SdkHarness.start();
      h.sdk.initialize(token, remoteConfigEnabled: false);
      h.sdk.setPredictTimeout(1);
      h.sdk.start("screen");
      h.server.predictReply = Reply.json({}, delay: const Duration(seconds: 2));

      final result = await h.sdk.predict("model");
      expect(result.message, "Request timed out after 100 milliseconds");
    });
  });

  test('with latency tracking left on, a latency report follows predict',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");

    await h.sdk.predict("model");
    await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");

    final report = h.server.latencyRequests.single;
    expect(report.method, "POST");
    expect(report.authorization, token);
  });

  test('with calculateLatency(false), no latency report is sent', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.calculateLatency(false);
    h.sdk.start("screen");

    await h.sdk.predict("model");
    await settle(const Duration(milliseconds: 300));

    expect(h.server.predictRequests, hasLength(1));
    expect(h.server.latencyRequests, isEmpty);
  });
}
