import 'package:flutter_test/flutter_test.dart';

import 'support/sdk_harness.dart';

void main() {
  test('tracking up to the max buffer size flushes with the token', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen"); // the session start event is the first of the 500

    h.track(498);
    await settle();
    expect(h.server.eventRequests, isEmpty);

    h.track(1);
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

    expect(h.server.eventBatchSizes, [500]);
    final request = h.server.eventRequests.single;
    expect(request.method, "POST");
    expect(request.authorization, token);
    final first = (request.json["events"] as List).first as Map;
    expect(first["type"], "start_session");
  });

  test('events below the max buffer size are flushed after the flush interval',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.setFlushInterval(1);
    h.sdk.start("screen");
    h.track(3);

    await settle(const Duration(milliseconds: 700));
    expect(h.server.eventRequests, isEmpty);

    // Due 300 ms from here; a flush much later than the interval fails.
    await until(
      () => h.server.eventRequests.isNotEmpty,
      within: const Duration(milliseconds: 1500),
      reason: "a flush soon after the 1 second interval",
    );
    expect(h.server.eventBatchSizes, [4]);
  });

  test('with nothing set, events wait for the 10 second default', () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.setLogging(true);
    h.sdk.start("screen");
    h.track(3);

    // Well past the 150 ms of earlier versions.
    await settle(const Duration(milliseconds: 1500));
    expect(h.server.eventRequests, isEmpty);
    expect(h.effectiveValues, contains("flush interval: 10000 ms (default)"));
    expect(h.effectiveValues, contains("max buffer size: 500 events (default)"));
  });

  test('a max buffer size set in code is used at the next buffer check',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.setMaxBufferSize(20);
    h.sdk.start("screen");

    h.track(18);
    await settle();
    expect(h.server.eventRequests, isEmpty);

    h.track(1);
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
    expect(h.server.eventBatchSizes, [20]);
  });

  test('lowering the max buffer size below what is buffered flushes on the next event',
      () async {
    final h = await SdkHarness.start();
    h.sdk.initialize(token, remoteConfigEnabled: false);
    h.sdk.start("screen");
    h.track(30);

    h.sdk.setMaxBufferSize(10);
    await settle();
    expect(h.server.eventRequests, isEmpty, reason: "the setter does not flush");

    h.track(1);
    await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
    expect(h.server.eventBatchSizes, [32]);
  });

  group('a max buffer size set in code is clamped to 10..5000:', () {
    const cases = {9: 10, 10: 10, 11: 11, 4999: 4999, 5000: 5000, 5001: 5000};
    cases.forEach((requested, applied) {
      test('$requested applies $applied', () async {
        final h = await SdkHarness.start();
        h.sdk.setLogging(true);
        h.sdk.setMaxBufferSize(requested);

        expect(
          h.effectiveValues,
          contains("max buffer size: $applied events (Option)"),
        );
        final clampLine =
            "max buffer size: requested $requested events is outside the allowed range, applied $applied events";
        expect(h.logLines.contains(clampLine), requested != applied);
      });
    });

    test('the lower limit is what the buffer check uses', () async {
      final h = await SdkHarness.start();
      h.sdk.initialize(token, remoteConfigEnabled: false);
      h.sdk.setMaxBufferSize(1);
      h.sdk.start("screen");
      h.track(8);
      await settle();
      expect(h.server.eventRequests, isEmpty);
      h.track(1);
      await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
      expect(h.server.eventBatchSizes, [10]);
    });
  });

  test('the flush interval set in code is not clamped', () async {
    final h = await SdkHarness.start();
    h.sdk.setLogging(true);
    h.sdk.setFlushInterval(900);
    expect(h.effectiveValues, contains("flush interval: 900000 ms (Option)"));
  });
}
