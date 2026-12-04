import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moveoone_flutter/moveoone_flutter.dart';
import 'package:moveoone_flutter/src/constants.dart';
import 'package:moveoone_flutter/src/moveo_one_data.dart';

/// The public members of version 0.0.15, used exactly as an app written
/// against it uses them. This file compiling is most of the test.
void main() {
  test('MoveoOne() is still the one shared instance', () {
    expect(identical(MoveoOne(), MoveoOne()), isTrue);
  });

  test('the constants keep their names and values', () {
    expect(MoveoOne.tag, "MOVEO_ONE");
    expect(MoveoOne.apiEndpoint, "https://api.moveo.one/api/analytic/event");
    expect(
      dolphinBaseUrl,
      "https://dolphin-prod-229920351162.europe-west1.run.app",
    );
  });

  test('every 0.0.15 method keeps its signature', () {
    final sdk = MoveoOne();
    // initialize is still callable with the token alone, also as a tear-off.
    final void Function(String) initialize = sdk.initialize;
    final void Function(bool) calculateLatency = sdk.calculateLatency;
    final bool Function() isCustomFlush = sdk.isCustomFlush;
    final void Function(String, {Map<String, String> metadata}) start = sdk.start;
    final void Function(String, MoveoOneData) track = sdk.track;
    final void Function(MoveoOneData) tick = sdk.tick;
    final void Function(Map<String, String>) updateSessionMetadata =
        sdk.updateSessionMetadata;
    final void Function(Map<String, String>) updateAdditionalMetadata =
        sdk.updateAdditionalMetadata;
    final Future<PredictionResult> Function(String) predict = sdk.predict;

    expect(
      [
        initialize,
        calculateLatency,
        isCustomFlush,
        start,
        track,
        tick,
        updateSessionMetadata,
        updateAdditionalMetadata,
        predict,
      ],
      everyElement(isNotNull),
    );
    expect(sdk.isCustomFlush(), isFalse);
  });

  test('the data and result classes are built as before', () {
    final data = MoveoOneData(
      semanticGroup: "group",
      id: "id",
      type: MoveoOneType.button,
      action: MoveoOneAction.tap,
      value: "value",
      metadata: {"k": "v"},
    );
    expect(MoveoOneData.fromJson(data.toJson()).id, "id");

    const result = PredictionResult(
      success: false,
      status: "timeout",
      message: "m",
    );
    expect(PredictionResult.fromMap(result.toMap()).status, "timeout");
  });

  test('the new setters exist with the documented signatures', () {
    final sdk = MoveoOne();
    final void Function(int) setPredictTimeout = sdk.setPredictTimeout;
    final void Function(int) setMaxBufferSize = sdk.setMaxBufferSize;
    final void Function(int) setFlushInterval = sdk.setFlushInterval;
    final void Function(bool) setLogging = sdk.setLogging;
    final void Function(String, {bool remoteConfigEnabled}) initialize =
        sdk.initialize;
    expect(
      [setPredictTimeout, setMaxBufferSize, setFlushInterval, setLogging, initialize],
      everyElement(isNotNull),
    );
  });

  test('the library version is 1.1.0 everywhere it appears', () {
    expect(libVersion, "1.1.0");
    expect(File("pubspec.yaml").readAsStringSync(), contains("\nversion: 1.1.0\n"));
    expect(File("CHANGELOG.md").readAsStringSync(), startsWith("## 1.1.0\n"));
    final readme = File("README.md").readAsStringSync();
    expect(readme, contains("moveoone_flutter: ^1.1.0"));
    expect(readme, isNot(contains("0.0.15")));
  });
}
