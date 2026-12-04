import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moveoone_flutter/moveoone_flutter.dart';

import 'support/sdk_harness.dart';

const _defaults = [
  "predict timeout: 500 ms (default)",
  "max buffer size: 500 events (default)",
  "flush interval: 10000 ms (default)",
  "logging: on (Option)", // on in code, so that the lines can be read
  "latency tracking: on (default)",
];

const _options = [
  "predict timeout: 800 ms (Option)",
  "max buffer size: 200 events (Option)",
  "flush interval: 20000 ms (Option)",
  "logging: on (Option)",
  "latency tracking: off (Option)",
];

void _setEveryOption(SdkHarness h) {
  h.sdk.setPredictTimeout(800);
  h.sdk.setMaxBufferSize(200);
  h.sdk.setFlushInterval(20);
  h.sdk.calculateLatency(false);
}

void main() {
  group('precedence:', () {
    test('with nothing set anywhere, the defaults apply', () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      h.remoteConfigIs({"version": 0});
      await h.initializeAndFetch();

      expect(h.logLines, contains("Remote Config version 0 received"));
      expect(h.effectiveValues, _defaults);
    });

    test('values set in code apply when nothing is set remotely', () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      _setEveryOption(h);
      h.remoteConfigIs({"version": 2});
      await h.initializeAndFetch();

      expect(h.effectiveValues, _options);
    });

    test('remote values override the values set in code', () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      _setEveryOption(h);
      h.remoteConfigIs({
        "version": 6,
        "predict_timeout_ms": 1200,
        "max_buffer_size": 50,
        "flush_interval_ms": 2500,
        "logging_enabled": true,
        "latency_tracking_enabled": true,
      });
      await h.initializeAndFetch();

      expect(h.logLines, contains("Remote Config version 6 received"));
      expect(h.effectiveValues, [
        "predict timeout: 1200 ms (Remote Config)",
        "max buffer size: 50 events (Remote Config)",
        "flush interval: 2500 ms (Remote Config)",
        "logging: on (Remote Config)",
        "latency tracking: on (Remote Config)",
      ]);
    });

    const oneAtATime = {
      "predict_timeout_ms": [1200, 0, "predict timeout: 1200 ms (Remote Config)"],
      "max_buffer_size": [50, 1, "max buffer size: 50 events (Remote Config)"],
      "flush_interval_ms": [2500, 2, "flush interval: 2500 ms (Remote Config)"],
      "logging_enabled": [true, 3, "logging: on (Remote Config)"],
      "latency_tracking_enabled": [true, 4, "latency tracking: on (Remote Config)"],
    };
    oneAtATime.forEach((field, c) {
      test('$field set remotely leaves the other four as set in code', () async {
        final h = await SdkHarness.start();
        h.sdk.setLogging(true);
        _setEveryOption(h);
        h.remoteConfigIs({"version": 1, field: c[0]});
        await h.initializeAndFetch();

        final expected = List<String>.from(_options)..[c[1] as int] = c[2] as String;
        expect(h.effectiveValues, expected);
      });
    });

    test('before the fetch returns, the values set in code and the defaults apply',
        () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      h.server.remoteConfigReply = (_, __) => Reply.json(
        {"version": 1, "predict_timeout_ms": 1200, "flush_interval_ms": 2500},
        heldUntil: Completer<void>().future,
      );
      h.sdk.setPredictTimeout(800);
      h.sdk.initialize(token);
      await settle();

      expect(h.effectiveValues, [
        "predict timeout: 800 ms (Option)",
        ..._defaults.skip(1),
      ]);
    });
  });

  group('received values:', () {
    const clamped = {
      "predict_timeout_ms": {
        99: "predict timeout: 100 ms",
        100: "predict timeout: 100 ms",
        5000: "predict timeout: 5000 ms",
        5001: "predict timeout: 5000 ms",
        -5: "predict timeout: 100 ms",
      },
      "max_buffer_size": {
        9: "max buffer size: 10 events",
        10: "max buffer size: 10 events",
        5000: "max buffer size: 5000 events",
        5001: "max buffer size: 5000 events",
      },
      "flush_interval_ms": {
        999: "flush interval: 1000 ms",
        1000: "flush interval: 1000 ms",
        300000: "flush interval: 300000 ms",
        300001: "flush interval: 300000 ms",
      },
    };
    clamped.forEach((field, cases) {
      cases.forEach((received, line) {
        test('$field $received is used as "$line"', () async {
          final h = await SdkHarness.start();
          h.sdk.setLogging(true);
          h.remoteConfigIs({"version": 1, field: received});
          await h.initializeAndFetch();
          expect(h.effectiveValues, contains("$line (Remote Config)"));
        });
      });
    });

    test('a field of the wrong type is ignored, and so are unknown fields',
        () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      _setEveryOption(h);
      h.remoteConfigIs({
        "version": 4,
        "predict_timeout_ms": 700.5,
        "max_buffer_size": true,
        "flush_interval_ms": "2000",
        "logging_enabled": 0,
        "latency_tracking_enabled": "true",
        "something_new": {"a": 1},
        "hostname": "https://example.com",
      });
      await h.initializeAndFetch();

      expect(h.logLines, contains("Remote Config version 4 received"));
      expect(h.effectiveValues, _options);
    });

    test('one wrong field does not discard the rest', () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      h.remoteConfigIs({
        "version": 4,
        "predict_timeout_ms": 700.0, // whole, however it is written
        "max_buffer_size": 12.5,
        "flush_interval_ms": 1500,
        "latency_tracking_enabled": 1,
      });
      await h.initializeAndFetch();

      expect(h.effectiveValues, [
        "predict timeout: 700 ms (Remote Config)",
        "max buffer size: 500 events (default)",
        "flush interval: 1500 ms (Remote Config)",
        "logging: on (Option)",
        "latency tracking: on (default)",
      ]);
    });
  });

  group('predict timeout and max buffer size:', () {
    test('a remote predict timeout is what predict waits for', () async {
      final h = await SdkHarness.start();
      h.sdk.setPredictTimeout(3000);
      h.remoteConfigIs({"version": 1, "predict_timeout_ms": 250});
      h.server.predictReply = Reply.json({}, delay: const Duration(seconds: 1));
      await h.initializeAndFetch();
      h.sdk.start("screen");

      final result = await h.sdk.predict("model");
      expect(result.status, "timeout");
      expect(result.message, "Request timed out after 250 milliseconds");
    });

    test('a remote max buffer size is what forces a flush', () async {
      final h = await SdkHarness.start();
      h.sdk.setMaxBufferSize(50);
      h.remoteConfigIs({"version": 1, "max_buffer_size": 20});
      await h.initializeAndFetch();
      h.sdk.start("screen");

      h.track(18);
      await settle();
      expect(h.server.eventRequests, isEmpty);
      h.track(1);
      await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
      expect(h.server.eventBatchSizes, [20]);
    });

    test('a max buffer size that arrives mid-session, below what is buffered, flushes on the next event',
        () async {
      final h = await SdkHarness.start();
      h.remoteConfigIs({"version": 1, "max_buffer_size": 10});
      h.sdk.start("screen");
      h.track(30);

      await h.initializeAndFetch();
      expect(h.server.eventRequests, isEmpty);

      h.track(1);
      await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
      expect(h.server.eventBatchSizes, [32]);
      expect(h.server.eventRequests.single.authorization, token);
    });
  });

  group('flush interval:', () {
    test('a remote value that is not a whole number of seconds is honoured',
        () async {
      final h = await SdkHarness.start();
      h.sdk.setFlushInterval(30);
      h.remoteConfigIs({"version": 1, "flush_interval_ms": 1500});
      await h.initializeAndFetch();

      final started = DateTime.now();
      h.sdk.start("screen");
      h.track(2);
      await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");

      final waited = h.server.eventRequests.single.at.difference(started);
      expect(waited.inMilliseconds, inInclusiveRange(1450, 2300));
      expect(h.server.eventBatchSizes, [3]);
    });

    test('a timer already running is left to fire; the new value applies from the next one',
        () async {
      final h = await SdkHarness.start();
      h.sdk.setFlushInterval(1);
      h.remoteConfigIs({"version": 1, "flush_interval_ms": 4000});

      final started = DateTime.now();
      h.sdk.start("screen"); // schedules the timer for 1 second
      await h.initializeAndFetch();
      await until(() => h.server.eventRequests.isNotEmpty, reason: "a flush");
      final first = h.server.eventRequests.single.at.difference(started);
      expect(first.inMilliseconds, inInclusiveRange(950, 1800));

      h.track(1); // schedules the next timer, for 4 seconds
      await settle(const Duration(milliseconds: 2000));
      expect(h.server.eventRequests, hasLength(1));
      await until(() => h.server.eventRequests.length == 2, reason: "a flush");
    });
  });

  group('logging:', () {
    test('turned on remotely, the SDK logs from the moment the response arrives',
        () async {
      final h = await SdkHarness.start();
      h.remoteConfigIs({"version": 3, "logging_enabled": true});

      h.sdk.start("screen");
      expect(h.logs, isEmpty);

      await h.initializeAndFetch();
      expect(h.logLines.first, "Remote Config version 3 received");
      expect(h.effectiveValues, contains("logging: on (Remote Config)"));

      h.sdk.track("screen", event("e"));
      expect(h.logLines.last, anyOf("track", "Setting flush timeout"));
      expect(h.logs.every((line) => line.startsWith("[MOVEO_ONE] ")), isTrue);
    });

    test('turned on remotely, it overrides setLogging(false)', () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(false);
      h.remoteConfigIs({"version": 3, "logging_enabled": true});
      await h.initializeAndFetch();
      h.sdk.start("screen");
      expect(h.logLines, contains("start"));
    });

    test('turned off remotely, the SDK stops logging despite setLogging(true)',
        () async {
      final h = await SdkHarness.start();
      h.sdk.setLogging(true);
      h.remoteConfigIs({"version": 3, "logging_enabled": false});

      h.sdk.initialize(token);
      expect(h.logLines, contains("Initialized"));
      await until(() => h.server.remoteConfigAnswered == 1);
      await settle();
      h.logs.clear();

      h.sdk.setMaxBufferSize(1); // clamped, which would be logged
      h.sdk.start("screen");
      h.track(12);
      await h.sdk.predict("model");
      await settle(const Duration(milliseconds: 300));

      expect(h.server.eventRequests, isNotEmpty);
      expect(h.logs, isEmpty);
    });

    test('with logging off and nothing set remotely, a whole session prints nothing',
        () async {
      final printed = <String>[];
      await runZoned(
        () async {
          final server = await LocalServer.start();
          addTearDown(server.close);
          server.eventsReply = const Reply.status(500);
          server.latencyReply = const Reply.dropped();
          final sdk = MoveoOne.forTesting(
            eventServiceEndpoint: server.eventEndpoint,
            dolphinBaseUrl: server.baseUrl,
          );

          sdk.initialize(token);
          sdk.setMaxBufferSize(1);
          sdk.setPredictTimeout(100);
          sdk.start("screen");
          for (var i = 0; i < 12; i++) {
            sdk.track("screen", event("e$i"));
          }
          await sdk.predict("model");
          server.predictReply = Reply.json({}, delay: const Duration(seconds: 1));
          await sdk.predict("model");
          await settle(const Duration(milliseconds: 300));

          expect(server.eventRequests, isNotEmpty);
          expect(server.predictRequests, hasLength(2));
        },
        zoneSpecification: ZoneSpecification(
          print: (_, __, ___, line) => printed.add(line),
        ),
      );
      expect(printed, isEmpty);
    });

    test('setLogging(true) prints through print, with the existing prefix',
        () async {
      final printed = <String>[];
      await runZoned(
        () async {
          final server = await LocalServer.start();
          addTearDown(server.close);
          final sdk = MoveoOne.forTesting(
            eventServiceEndpoint: server.eventEndpoint,
            dolphinBaseUrl: server.baseUrl,
          );
          sdk.setLogging(true);
          sdk.initialize(token, remoteConfigEnabled: false);
          sdk.start("screen");
        },
        zoneSpecification: ZoneSpecification(
          print: (_, __, ___, line) => printed.add(line),
        ),
      );
      expect(printed, contains("[MOVEO_ONE] Initialized"));
      expect(printed, contains("[MOVEO_ONE] start"));
      expect(printed.every((line) => line.startsWith("[MOVEO_ONE] ")), isTrue);
    });
  });

  group('latency tracking:', () {
    test('turned off remotely, no report is sent despite calculateLatency(true)',
        () async {
      final h = await SdkHarness.start();
      h.sdk.calculateLatency(true);
      h.remoteConfigIs({"version": 1, "latency_tracking_enabled": false});
      await h.initializeAndFetch();
      h.sdk.start("screen");

      await h.sdk.predict("model");
      await settle(const Duration(milliseconds: 300));

      expect(h.server.predictRequests, hasLength(1));
      expect(h.server.latencyRequests, isEmpty);
    });

    test('turned on remotely, reports are sent despite calculateLatency(false)',
        () async {
      final h = await SdkHarness.start();
      h.sdk.calculateLatency(false);
      h.remoteConfigIs({"version": 1, "latency_tracking_enabled": true});
      await h.initializeAndFetch();
      h.sdk.start("screen");

      await h.sdk.predict("model");
      await until(() => h.server.latencyRequests.isNotEmpty, reason: "a report");
    });

    test('the setting is read when the predict call finishes', () async {
      final h = await SdkHarness.start();
      final release = Completer<void>();
      h.server.remoteConfigReply = (_, __) => Reply.json(
        {"version": 1, "latency_tracking_enabled": false},
        heldUntil: release.future,
      );
      h.server.predictReply = Reply.json(
        {"prediction_probability": 0.5, "prediction_binary": false},
        delay: const Duration(milliseconds: 300),
      );
      h.sdk.initialize(token);
      h.sdk.start("screen");

      final prediction = h.sdk.predict("model");
      release.complete(); // arrives while the prediction is under way
      expect((await prediction).status, "success");
      await settle(const Duration(milliseconds: 300));

      expect(h.server.latencyRequests, isEmpty);
    });
  });
}
