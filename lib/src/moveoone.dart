import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'constants.dart';
import 'effective_values.dart';
import 'moveo_one_entity.dart';
import 'moveo_one_data.dart';
import 'prediction_result.dart';
import 'remote_config.dart';

class MoveoOne {
  static const String tag = "MOVEO_ONE";
  static const String apiEndpoint = "https://api.moveo.one/api/analytic/event";

  static final MoveoOne _instance = MoveoOne._internal();
  factory MoveoOne() => _instance;

  /// Builds a separate instance that sends its requests to the given
  /// addresses, for the library's own tests. Apps use `MoveoOne()`.
  @visibleForTesting
  MoveoOne.forTesting({
    required String eventServiceEndpoint,
    required String dolphinBaseUrl,
    Duration remoteConfigRetryDelay = _defaultRemoteConfigRetryDelay,
    Duration remoteConfigFetchTimeout = _defaultRemoteConfigFetchTimeout,
    void Function(String line)? logSink,
  }) : this._internal(
         eventServiceEndpoint: eventServiceEndpoint,
         dolphinUrl: dolphinBaseUrl,
         remoteConfigRetryDelay: remoteConfigRetryDelay,
         remoteConfigFetchTimeout: remoteConfigFetchTimeout,
         logSink: logSink,
       );

  static const Duration _defaultRemoteConfigRetryDelay = Duration(seconds: 5);
  static const Duration _defaultRemoteConfigFetchTimeout = Duration(
    seconds: 10,
  );

  final String _eventServiceEndpoint;
  final String _dolphinBaseUrl;
  final Duration _remoteConfigRetryDelay;
  final Duration _remoteConfigFetchTimeout;
  final void Function(String line)? _logSink;

  final List<MoveoOneEntity> _buffer = [];
  Timer? _flushTimer;

  // The token, the values set in code and the fetched Remote Config.
  final EffectiveValues _values = EffectiveValues();

  bool _started = false;
  String _context = "";
  String _sessionId = "";
  bool _customPush = false;
  Map<String, String> _metadata = {};
  Map<String, String> _additionalMeta = {};

  MoveoOne._internal({
    String eventServiceEndpoint = apiEndpoint,
    String dolphinUrl = dolphinBaseUrl,
    Duration remoteConfigRetryDelay = _defaultRemoteConfigRetryDelay,
    Duration remoteConfigFetchTimeout = _defaultRemoteConfigFetchTimeout,
    void Function(String line)? logSink,
  }) : _eventServiceEndpoint = eventServiceEndpoint,
       _dolphinBaseUrl = dolphinUrl,
       _remoteConfigRetryDelay = remoteConfigRetryDelay,
       _remoteConfigFetchTimeout = remoteConfigFetchTimeout,
       _logSink = logSink;

  /// Initializes MoveoOne with an API token.
  ///
  /// Unless [remoteConfigEnabled] is false, the library fetches the
  /// organization's Remote Config in the background and obeys it. This call
  /// never waits for that request.
  void initialize(String token, {bool remoteConfigEnabled = true}) {
    final dropped = _values.use(token, remoteConfigEnabled);
    _log("Initialized");
    if (!remoteConfigEnabled) {
      _log("Remote Config is off");
    }
    if (dropped) {
      _log("Remote Config dropped");
      _logEffectiveValues();
    }
    if (token.trim().isNotEmpty && _values.awaitsRemoteConfig(token)) {
      _fetchRemoteConfig(token, mayRetry: true);
    }
  }

  // Fetches the Remote Config for [token] without anything waiting for it.
  // Never throws, now or later.
  Future<void> _fetchRemoteConfig(String token, {required bool mayRetry}) async {
    try {
      final result = await fetchRemoteConfig(
        _eventServiceEndpoint,
        token,
        _remoteConfigFetchTimeout,
      );
      final remoteConfig = result.remoteConfig;
      if (remoteConfig == null) {
        _log("Remote Config fetch failed: ${result.failure}");
        if (mayRetry && result.mayPassOnRetry) {
          Timer(_remoteConfigRetryDelay, () {
            // Not if the token changed, Remote Config was turned off, or the
            // values arrived meanwhile. The retry is not itself retried.
            if (_values.awaitsRemoteConfig(token)) {
              _fetchRemoteConfig(token, mayRetry: false);
            }
          });
        }
        return;
      }
      // One fetched for a token no longer in use is discarded.
      if (_values.apply(remoteConfig, token)) {
        _log("Remote Config version ${remoteConfig.version} received");
        _logEffectiveValues();
      }
    } catch (e) {
      _log("Remote Config fetch failed: $e");
    }
  }

  void _logEffectiveValues() {
    if (!_values.loggingEnabled) {
      return;
    }
    for (final line in _values.logDescription()) {
      _log(line);
    }
  }

  bool isCustomFlush() => _customPush;

  /// Enables or disables latency calculation. Enabled by default.
  ///
  /// A value set in Remote Config overrides this one.
  void calculateLatency(bool enabled) {
    _values.setLatencyTrackingOption(enabled);
    _logEffectiveValues();
  }

  /// Enables or disables the library's log output. Disabled by default.
  ///
  /// A value set in Remote Config overrides this one.
  void setLogging(bool enabled) {
    _values.setLoggingOption(enabled);
    _logEffectiveValues();
  }

  /// Sets how long buffered events wait before they are sent, in whole
  /// seconds. 10 by default. Applies from the next time the flush timer is
  /// scheduled.
  ///
  /// A value set in Remote Config overrides this one.
  void setFlushInterval(int seconds) {
    _values.setFlushIntervalOption(seconds);
    _logEffectiveValues();
  }

  /// Sets how long a prediction request may take before `predict` reports a
  /// timeout, in milliseconds. 500 by default. A value outside 100 to 5000 is
  /// clamped to the nearest limit.
  ///
  /// A value set in Remote Config overrides this one.
  void setPredictTimeout(int timeoutMs) {
    final applied = _values.setPredictTimeoutOption(timeoutMs);
    if (applied != timeoutMs) {
      _log(
        "predict timeout: requested $timeoutMs ms is outside the allowed range, applied $applied ms",
      );
    }
    _logEffectiveValues();
  }

  /// Sets the number of buffered events at which a flush is forced. 500 by
  /// default. A value outside 10 to 5000 is clamped to the nearest limit.
  ///
  /// A value set in Remote Config overrides this one.
  void setMaxBufferSize(int size) {
    final applied = _values.setMaxBufferSizeOption(size);
    if (applied != size) {
      _log(
        "max buffer size: requested $size events is outside the allowed range, applied $applied events",
      );
    }
    _logEffectiveValues();
  }

  // Start tracking session
  void start(String context, {Map<String, String> metadata = const {}}) {
    _log("start");
    if (!_started) {
      _flushOrRecord(true);
      _started = true;
      _context = context;
      _sessionId = "sid_${_generateUUID()}";

      final mergedMetadata = Map<String, String>.from(metadata);
      mergedMetadata['libVersion'] = libVersion;

      // Store the initial metadata
      _metadata = Map<String, String>.from(mergedMetadata);

      _addEventToBuffer(
        context,
        MoveoOneEventType.startSession,
        {},
        _sessionId,
        mergedMetadata,
        additionalMeta: {},
      );
      _flushOrRecord(false);
    }
  }

  // Track an event
  void track(String context, MoveoOneData data) {
    _log("track");
    Map<String, String> properties = {
      'sg': data.semanticGroup,
      'eID': data.id,
      'eA': data.action.value,
      'eT': data.type.value,
      'eV': _convertValueToString(data.value),
    };

    _trackInternal(context, properties, data.metadata);
  }

  // Tick event
  void tick(MoveoOneData data) {
    _log("tick");
    Map<String, String> properties = {
      'sg': data.semanticGroup,
      'eID': data.id,
      'eA': data.action.value,
      'eT': data.type.value,
      'eV': _convertValueToString(data.value),
    };

    _tickInternal(properties, data.metadata);
  }


  void updateSessionMetadata(Map<String, String> newMetadata) {
    _log("update session metadata");
    if (_started) {
      // Merge new metadata with existing metadata
      _metadata.addAll(newMetadata);

      // Send the complete merged metadata object
      _addEventToBuffer(
        _context,
        MoveoOneEventType.updateMetadata,
        {},
        _sessionId,
        Map<String, String>.from(_metadata), // Send the whole metadata object
        additionalMeta: {},
      );
      _flushOrRecord(false);
    }
  }

  void updateAdditionalMetadata(Map<String, String> newAdditionalMeta) {
    _log("update additional metadata");
    if (_started) {
      // Merge new additional metadata with existing additional metadata
      _additionalMeta.addAll(newAdditionalMeta);

      // Send the complete merged additional metadata object
      _addEventToBuffer(
        _context,
        MoveoOneEventType.updateMetadata,
        {},
        _sessionId,
        {},
        additionalMeta: Map<String, String>.from(_additionalMeta), // Send the whole additional metadata object
      );
      _flushOrRecord(false);
    }
  }

  /// Makes a prediction request to the Dolphin service
  /// 
  /// Returns a PredictionResult with prediction results or error information.
  /// This method is non-blocking and follows Flutter best practices.
  /// Sends all current buffer events along with the session ID for prediction.
  /// 
  /// Parameters:
  /// - [modelId]: The model ID to use for prediction
  /// 
  /// Returns:
  /// Future<PredictionResult>: Result object with typed properties:
  /// - success: bool - whether the operation completed successfully
  /// - status: String - specific status (success, error types, etc.)
  /// - predictionProbability: double? - probability if successful
  /// - predictionBinary: bool? - binary result if successful  
  /// - message: String? - error message if not successful
  Future<PredictionResult> predict(String modelId) async {
    // Record start time for latency calculation
    final startTime = DateTime.now().millisecondsSinceEpoch;
    // The token, the timeout and the Remote Config version this call runs
    // under, taken together: a Remote Config arriving during the call changes
    // none of them.
    final forThisCall = _values.forOnePredict();
    // Validate model ID
    if (modelId.trim().isEmpty) {
      return PredictionResult(
        success: false,
        status: 'invalid_model_id',
        message: 'Model ID is required and must be a non-empty string',
      );
    }

    // Check if token is available
    if (forThisCall.token.trim().isEmpty) {
      return PredictionResult(
        success: false,
        status: 'not_initialized',
        message: 'MoveoOne must be initialized with a valid token before using predict method',
      );
    }

    // Ensure session is started
    if (!_started || _sessionId.isEmpty) {
      return PredictionResult(
        success: false,
        status: 'no_session',
        message: 'Session must be started before making predictions. Call start() method first.',
      );
    }
    
    try {
      final timeoutDuration = Duration(
        milliseconds: forThisCall.predictTimeoutMs,
      );
      final uri = Uri.parse('$_dolphinBaseUrl/api/models/${Uri.encodeComponent(modelId)}/predict');
      
      final response = await http.post(
        uri,
        headers: {
          'Authorization': forThisCall.token,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'events': _buffer.map((e) => e.toJson()).toList(),
          'session_id': _sessionId,
        }),
      ).timeout(timeoutDuration);

      _log('predict - response for model "$modelId": Status ${response.statusCode}');
      
      // Handle 202 responses (pending states)
      if (response.statusCode == 202) {
        try {
          final data = jsonDecode(response.body);
          final result = PredictionResult(
            success: false,
            status: 'pending',
            message: data['message'] ?? 'Model is loading, please try again',
          );
          
          // Send latency data for pending response
          _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'pending');
          
          return result;
        } catch (e) {
          final result = PredictionResult(
            success: false,
            status: 'pending',
            message: 'Model is loading, please try again',
          );
          
          // Send latency data for pending response
          _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'pending');
          
          return result;
        }
      }
      
      // Handle successful prediction (200)
      if (response.statusCode == 200) {
        try {
          final data = jsonDecode(response.body);
          if (data != null) {
            final result = PredictionResult(
              success: true,
              status: 'success',
              predictionProbability: data['prediction_probability']?.toDouble(),
              predictionBinary: data['prediction_binary'],
            );
            
            // Send latency data asynchronously after returning result
            _sendLatencyDataAsync(modelId, startTime, forThisCall, true, null);
            
            return result;
          }
        } catch (e) {
          _log('predict - parse error for model "$modelId": $e');
          final result = PredictionResult(
            success: false,
            status: 'server_error',
            message: 'Invalid response format from server',
          );
          
          // Send latency data for error case
          _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'parse_error');
          
          return result;
        }
      }
      
      // Handle HTTP error responses
      String errorMessage = 'Server error processing prediction request';
      try {
        if (response.body.isNotEmpty) {
          final data = jsonDecode(response.body);
          errorMessage = data['detail'] ?? data['message'] ?? errorMessage;
        }
      } catch (e) {
        // Use default error message if JSON parsing fails
      }

      PredictionResult result;
      switch (response.statusCode) {
        case 401:
          result = PredictionResult(
            success: false,
            status: 'unauthorized',
            message: 'Authentication token is invalid or expired',
          );
          break;
        case 403:
          result = PredictionResult(
            success: false,
            status: 'forbidden',
            message: 'Access denied to this model',
          );
          break;
        case 404:
          result = PredictionResult(
            success: false,
            status: 'not_found',
            message: 'Model not found or not accessible',
          );
          break;
        case 409:
          result = PredictionResult(
            success: false,
            status: 'conflict',
            message: 'Conditional event not found',
          );
          break;
        case 422:
          // Check if this is a TargetAlreadyReachedError
          if (errorMessage.contains('Completion target already reached') || 
              errorMessage.contains('TargetAlreadyReachedError')) {
            result = PredictionResult(
              success: false,
              status: 'target_already_reached',
              message: 'Completion target already reached - prediction not applicable',
            );
          } else {
            result = PredictionResult(
              success: false,
              status: 'invalid_data',
              message: errorMessage,
            );
          }
          break;
        case 500:
          result = PredictionResult(
            success: false,
            status: 'server_error',
            message: 'Server error processing prediction request',
          );
          break;
        default:
          result = PredictionResult(
            success: false,
            status: 'server_error',
            message: errorMessage,
          );
          break;
      }
      
      // Send latency data for error responses
      _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'http_error_${response.statusCode}');
      
      return result;

    } on TimeoutException {
      _log('predict - timeout for model "$modelId"');
      final result = PredictionResult(
        success: false,
        status: 'timeout',
        message: 'Request timed out after ${forThisCall.predictTimeoutMs} milliseconds',
      );
      
      // Send latency data for timeout
      _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'timeout');
      
      return result;
    } catch (error) {
      _log('predict - error for model "$modelId": $error');
      
      PredictionResult result;
      if (error.toString().contains('SocketException') || 
          error.toString().contains('NetworkException')) {
        result = PredictionResult(
          success: false,
          status: 'network_error',
          message: 'Network error - please check your connection',
        );
      } else {
        result = PredictionResult(
          success: false,
          status: 'unknown_error',
          message: 'An unexpected error occurred: ${error.toString()}',
        );
      }
      
      // Send latency data for error
      _sendLatencyDataAsync(modelId, startTime, forThisCall, false, 'network_error');
      
      return result;
    }
  }

  // Internal method to track events
  void _trackInternal(String context, Map<String, String> properties, Map<String, String> metadata) {
    if (!_started) {
      start(context);
    }
    _addEventToBuffer(context, MoveoOneEventType.track, properties, _sessionId, metadata, additionalMeta: {});
    _flushOrRecord(false);
  }

  // Internal method for ticking events
  void _tickInternal(Map<String, String> properties, Map<String, String> metadata) {
    if (_context.isEmpty) {
      start("default_ctx");
    }
    _addEventToBuffer(_context, MoveoOneEventType.track, properties, _sessionId, metadata, additionalMeta: {});
    _flushOrRecord(false);
  }

  // Add event to buffer
  void _addEventToBuffer(
    String context,
    MoveoOneEventType type,
    Map<String, String> prop,
    String sessionId,
    Map<String, String> meta,
      {Map<String, String> additionalMeta = const {}}
  ) {
    int now = DateTime.now().millisecondsSinceEpoch;
    _buffer.add(MoveoOneEntity(
      c: context,
      type: type.value,
      t: now,
      prop: prop,
      meta: meta,
      additionalMeta: additionalMeta,
      sId: sessionId,
    ));
  }

  // Flush or record events
  void _flushOrRecord(bool isStopOrStart) {
    if (!_customPush) {
      if (_buffer.length >= _values.maxBufferSize || isStopOrStart) {
        _flush();
      } else if (_flushTimer == null) {
        _setFlushTimeout();
      }
    }
  }

  // Flush the buffer (send data)
  void _flush() {
    if (!_customPush && _buffer.isNotEmpty) {
      _log("Flushing data...");

      _clearFlushTimeout();
      List<MoveoOneEntity> dataToSend = List.from(_buffer);
      _buffer.clear();

      _sendData(dataToSend);
    }
  }

  // Send data to API endpoint
  Future<void> _sendData(List<MoveoOneEntity> data) async {
    try {
      final events = data.map((e) => e.toJson()).toList();
      final body = jsonEncode({"events": events});

      final response = await http.post(
        Uri.parse(_eventServiceEndpoint),
        headers: {
          'Authorization': _values.token,
          'Content-Type': 'application/json',
        },
        body: body,
      );

      if (response.statusCode == 200) {
        _log("Data sent successfully");
      } else {
        _log("Failed to send data: ${response.statusCode}");
      }
    } catch (e) {
      _log("Error sending data: $e");
    }
  }

  // Set automatic flush timeout
  void _setFlushTimeout() {
    _log("Setting flush timeout");
    // The interval in effect now. A timer already running is left to fire.
    _flushTimer = Timer(
      Duration(milliseconds: _values.flushIntervalMs),
      () => _flush(),
    );
  }

  // Clear flush timeout
  void _clearFlushTimeout() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  // Convert various data types to string
  String _convertValueToString(dynamic value) {
    if (value is String) return value;
    if (value is List<String>) return value.join(",");
    if (value is int || value is double) return value.toString();
    return "-";
  }

  // Generate a UUID (similar to Java's UUID.randomUUID())
  String _generateUUID() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256)).map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  }

  // Send latency data asynchronously to Dolphin endpoint
  void _sendLatencyDataAsync(
    String modelId,
    int startTime,
    ForOnePredict forThisCall,
    bool success,
    String? errorType,
  ) {
    // Read as each predict call finishes, so a Remote Config that arrived
    // meanwhile already counts.
    if (!_values.latencyTrackingEnabled) {
      return;
    }
    // Run asynchronously without awaiting to not block the main response
    Future.microtask(() async {
      try {
        final endTime = DateTime.now().millisecondsSinceEpoch;
        final totalExecutionTime = endTime - startTime;
        
        final latencyData = {
          'model_id': modelId,
          'session_id': _sessionId,
          'client': 'flutter', // As specified in requirements
          'total_execution_time_ms': totalExecutionTime,
          // What this call ran under, as text holding whole numbers.
          'latency_data': <String, dynamic>{
            'predict_timeout_ms': '${forThisCall.predictTimeoutMs}',
            'remote_config_version': '${forThisCall.remoteConfigVersion}',
          },
        };
        
        final uri = Uri.parse('$_dolphinBaseUrl/api/prediction-latency');
        
        final response = await http.post(
          uri,
          headers: {
            'Authorization': forThisCall.token,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(latencyData),
        );
        
        if (response.statusCode == 200) {
          _log('Latency data sent successfully for model "$modelId"');
        } else {
          _log('Failed to send latency data: ${response.statusCode}');
        }
      } catch (e) {
        _log('Error sending latency data: $e');
      }
    });
  }

  // Logging function
  void _log(String message) {
    if (_values.loggingEnabled) {
      final line = "[$tag] $message";
      final logSink = _logSink;
      if (logSink != null) {
        logSink(line);
      } else {
        // ignore: avoid_print
        print(line);
      }
    }
  }
}