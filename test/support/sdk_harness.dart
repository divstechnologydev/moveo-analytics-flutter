import 'package:flutter_test/flutter_test.dart';
import 'package:moveoone_flutter/moveoone_flutter.dart';
import 'package:moveoone_flutter/src/constants.dart';
import 'package:moveoone_flutter/src/moveo_one_data.dart';

import 'local_server.dart';

export 'local_server.dart';

const String token = "token-a";

/// A fresh SDK instance pointed at its own [LocalServer], and the lines it
/// logs. Nothing one test does is visible to the next.
class SdkHarness {
  final LocalServer server;
  final MoveoOne sdk;

  /// Every line the SDK logged, in order.
  final List<String> logs;

  SdkHarness._(this.server, this.sdk, this.logs);

  static Future<SdkHarness> start({
    Duration remoteConfigRetryDelay = const Duration(milliseconds: 150),
    Duration remoteConfigFetchTimeout = const Duration(seconds: 10),
  }) async {
    final server = await LocalServer.start();
    addTearDown(server.close);
    final logs = <String>[];
    final sdk = MoveoOne.forTesting(
      eventServiceEndpoint: server.eventEndpoint,
      dolphinBaseUrl: server.baseUrl,
      remoteConfigRetryDelay: remoteConfigRetryDelay,
      remoteConfigFetchTimeout: remoteConfigFetchTimeout,
      logSink: logs.add,
    );
    return SdkHarness._(server, sdk, logs);
  }

  /// Makes the server answer every Remote Config request with [fields].
  void remoteConfigIs(Map<String, dynamic> fields) {
    server.remoteConfigReply = (_, __) => Reply.json(fields);
  }

  /// Initializes the SDK and waits until the Remote Config answer has been
  /// taken in.
  Future<void> initializeAndFetch([String withToken = token]) async {
    final answeredBefore = server.remoteConfigAnswered;
    sdk.initialize(withToken);
    await until(
      () => server.remoteConfigAnswered > answeredBefore,
      reason: "Remote Config request answered",
    );
    await settle();
  }

  /// Tracks [count] events.
  void track(int count) {
    for (var i = 0; i < count; i++) {
      sdk.track("screen", event("e$i"));
    }
  }

  /// The lines stating each value in effect and its source, as logged most
  /// recently, without the log prefix. Needs logging to be on.
  List<String> get effectiveValues {
    const names = [
      "predict timeout: ",
      "max buffer size: ",
      "flush interval: ",
      "logging: ",
      "latency tracking: ",
    ];
    return [
      for (final name in names)
        logs
            .map(withoutPrefix)
            .lastWhere(
              (line) => line.startsWith(name) && !line.contains("requested"),
              orElse: () => "$name(not logged)",
            ),
    ];
  }

  /// The log lines without the `[MOVEO_ONE] ` prefix.
  List<String> get logLines => logs.map(withoutPrefix).toList();

  static String withoutPrefix(String line) =>
      line.replaceFirst("[${MoveoOne.tag}] ", "");
}

MoveoOneData event(String id) => MoveoOneData(
  semanticGroup: "group",
  id: id,
  type: MoveoOneType.button,
  action: MoveoOneAction.tap,
  value: "value",
);

/// Waits until [condition] holds, failing the test if it does not in time.
Future<void> until(
  bool Function() condition, {
  Duration within = const Duration(seconds: 5),
  String reason = "condition",
}) async {
  final deadline = DateTime.now().add(within);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail("Timed out after $within waiting for: $reason");
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// Lets requests in flight arrive and be answered.
Future<void> settle([Duration time = const Duration(milliseconds: 100)]) =>
    Future<void>.delayed(time);

/// How long [action] took, in milliseconds.
Future<int> millisecondsFor(Future<void> Function() action) async {
  final watch = Stopwatch()..start();
  await action();
  return watch.elapsedMilliseconds;
}
