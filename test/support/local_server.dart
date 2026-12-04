import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One request the SDK sent to the [LocalServer].
class RecordedRequest {
  final String method;
  final Uri uri;
  final String? authorization;
  final String body;
  final DateTime at;

  RecordedRequest(this.method, this.uri, this.authorization, this.body, this.at);

  String get path => uri.path;

  /// The body as a JSON object.
  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;

  @override
  String toString() => "$method $uri";
}

/// What the [LocalServer] answers one request with.
class Reply {
  final int status;
  final String body;
  final Map<String, String> headers;

  /// How long the server waits before it answers.
  final Duration delay;

  /// The server answers only once this completes.
  final Future<void>? heldUntil;

  /// The server closes the connection without answering.
  final bool dropsConnection;

  const Reply(
    this.status,
    this.body, {
    this.headers = const {},
    this.delay = Duration.zero,
    this.heldUntil,
    this.dropsConnection = false,
  });

  Reply.json(
    Map<String, dynamic> fields, {
    int status = 200,
    Duration delay = Duration.zero,
    Future<void>? heldUntil,
  }) : this(status, jsonEncode(fields), delay: delay, heldUntil: heldUntil);

  const Reply.status(int status) : this(status, "");

  const Reply.dropped() : this(0, "", dropsConnection: true);
}

/// An HTTP server inside the test process, standing in for the Event Service
/// and for Dolphin. It records every request and plays back configured
/// replies, so the SDK's real request code runs against it.
class LocalServer {
  final HttpServer _server;

  /// Every request received, in order of arrival.
  final List<RecordedRequest> requests = [];

  /// Chooses the reply to a Remote Config request. `nth` counts Remote Config
  /// requests from 1.
  Reply Function(RecordedRequest request, int nth) remoteConfigReply =
      (_, __) => Reply.json({"version": 0});

  Reply eventsReply = const Reply(200, "{}");
  Reply predictReply = Reply.json({
    "prediction_probability": 0.87,
    "prediction_binary": true,
  });
  Reply latencyReply = const Reply(200, "{}");

  int _remoteConfigAnswered = 0;

  LocalServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<LocalServer> start() async =>
      LocalServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  String get baseUrl => "http://127.0.0.1:${_server.port}";

  /// The address to give the SDK as its Event Service endpoint.
  String get eventEndpoint => "$baseUrl/api/analytic/event";

  Future<void> close() => _server.close(force: true);

  List<RecordedRequest> get remoteConfigRequests =>
      requests.where((r) => r.path == "/api/remote-config").toList();

  List<RecordedRequest> get eventRequests =>
      requests.where((r) => r.path == "/api/analytic/event").toList();

  List<RecordedRequest> get predictRequests =>
      requests.where((r) => r.path.endsWith("/predict")).toList();

  List<RecordedRequest> get latencyRequests =>
      requests.where((r) => r.path == "/api/prediction-latency").toList();

  /// How many Remote Config requests have been answered or dropped.
  int get remoteConfigAnswered => _remoteConfigAnswered;

  /// The number of events in each analytics request, in order.
  List<int> get eventBatchSizes =>
      eventRequests.map((r) => (r.json["events"] as List).length).toList();

  Future<void> _handle(HttpRequest request) async {
    try {
      final body = await utf8.decodeStream(request);
      final recorded = RecordedRequest(
        request.method,
        request.uri,
        request.headers.value("authorization"),
        body,
        DateTime.now(),
      );
      requests.add(recorded);

      final isRemoteConfig = recorded.path == "/api/remote-config";
      final Reply reply;
      if (isRemoteConfig) {
        reply = remoteConfigReply(recorded, remoteConfigRequests.length);
      } else if (recorded.path == "/api/analytic/event") {
        reply = eventsReply;
      } else if (recorded.path.endsWith("/predict")) {
        reply = predictReply;
      } else if (recorded.path == "/api/prediction-latency") {
        reply = latencyReply;
      } else {
        reply = const Reply.status(404);
      }

      if (reply.heldUntil != null) {
        await reply.heldUntil;
      }
      if (reply.delay > Duration.zero) {
        await Future<void>.delayed(reply.delay);
      }
      if (reply.dropsConnection) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      } else {
        request.response.statusCode = reply.status;
        reply.headers.forEach(request.response.headers.set);
        request.response.headers.contentType = ContentType.json;
        request.response.write(reply.body);
        await request.response.close();
      }
      if (isRemoteConfig) {
        _remoteConfigAnswered++;
      }
    } catch (_) {
      // The SDK gave up on the request, or the server was closed.
    }
  }
}
