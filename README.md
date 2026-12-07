# Moveo Analytics Flutter

<div align="center">
  <img src="https://www.moveo.one/assets/og_white.png" alt="Moveo Analytics Logo" width="200" />
</div>

**Current version: 1.1.0**

## Table of Contents
- [Introduction](#introduction)
- [Quick Start Guide](#quick-start-guide)
  - [Prerequisites](#prerequisites)
  - [Installation](#installation)
  - [Library Initialization](#library-initialization)
  - [Optional Settings](#optional-settings)
  - [Setup](#setup)
  - [Metadata and Additional Metadata](#metadata-and-additional-metadata)
  - [Track Data](#track-data)
- [Remote Config](#remote-config)
- [Event Types and Actions](#event-types-and-actions)
- [Comprehensive Example Usage](#comprehensive-example-usage)
- [Upgrading to 1.1.0](#upgrading-to-110)
- [Prediction API](#prediction-api)
- [Obtain API Key](#obtain-api-key)
- [Dashboard Access](#dashboard-access)
- [Contributing](#contributing)
- [Support](#support)

## Introduction

Welcome to the official Moveo One Flutter library.

Moveo One Analytics is a **user cognitive-behavioral analytics** tool that provides deep insights into user behavior and interaction patterns. The `moveo-analytics-flutter` SDK enables Flutter applications to leverage Moveo One's advanced analytics capabilities.

### **Key Features**
- **Semantic grouping of user actions**
- **Component-level analytics**
- **Non-intrusive integration**
- **Privacy-focused design**
- **Automatic data batching and transmission**

---

## Quick Start Guide

### Prerequisites

- Flutter SDK (2.0.0 or higher)
- Dart SDK (2.12.0 or higher)
- A Moveo One API key

### Installation

Add the Moveo One Analytics Flutter SDK to your `pubspec.yaml`:

```yaml
dependencies:
  moveoone_flutter: ^1.1.0
```

Then, install the dependency:

```sh
flutter pub get
```

### Library Initialization

Initialize MoveoOne early in your application lifecycle, typically in the `main.dart` file.

```dart
import 'package:moveoone_flutter/moveo_one.dart';

void main() {
  // Initialize with your API key
  MoveoOne().initialize("your_api_key");
  
  runApp(const MyApp());
}
```

`initialize` returns at once. It also starts fetching your organization's [Remote Config](#remote-config) in the background, unless you turn that off.

### Optional Settings

Configure optional parameters for your tracking needs. Every setter is optional:

```dart
// Flush interval, in whole seconds: how long buffered events wait before they are sent.
// A value set in Remote Config overrides this one.
MoveoOne().setFlushInterval(20);

// Logging to the console, for debugging.
// A value set in Remote Config overrides this one.
MoveoOne().setLogging(true);

// Latency tracking for predictions.
// A value set in Remote Config overrides this one.
MoveoOne().calculateLatency(true);

// Predict timeout, in milliseconds.
// A value set in Remote Config overrides this one.
MoveoOne().setPredictTimeout(800);

// Max buffer size: the number of buffered events at which a flush is forced.
// A value set in Remote Config overrides this one.
MoveoOne().setMaxBufferSize(200);
```

| Setter | Unit | Default | Allowed range |
|--------|------|---------|---------------|
| `setFlushInterval(int)` | whole seconds | 10 | not limited |
| `setLogging(bool)` | `true` / `false` | `false` | |
| `calculateLatency(bool)` | `true` / `false` | `true` | |
| `setPredictTimeout(int)` | milliseconds | 500 | 100 to 5000 |
| `setMaxBufferSize(int)` | events | 500 | 10 to 5000 |

`setFlushInterval(int)`, `setLogging(bool)`, `setPredictTimeout(int)` and `setMaxBufferSize(int)` are new in version 1.1.0. A predict timeout or max buffer size outside the allowed range is not rejected: it is clamped to the nearest limit, and the library logs that it did so when logging is enabled. For example, `setPredictTimeout(50)` applies 100 ms.

A new predict timeout applies from the next `predict` call, a new max buffer size from the next tracked event, and a new flush interval from the next time the flush timer is scheduled.

Each of these five settings can also be set in [Remote Config](#remote-config), and a value set there overrides the one set in code.

Buffered events are sent when the flush interval has passed or the max buffer size is reached. The library does not send them when the app is closed, so events tracked in the last moments before that can be lost; a shorter flush interval narrows that window.

### Setup

Start a tracking session before tracking any events. This should be called **before any track() or tick() calls**.

```dart
// Start tracking session with context
MoveoOne().start("your_context_eg_onboarding-app-settings");

// Or with metadata
MoveoOne().start(
  "checkout_flow",
  metadata: {
    "app_version": "1.0.0",
    "platform": "mobile",
  }
);
```

### Metadata and Additional Metadata

#### **updateSessionMetadata()**

Updates current session metadata. Session metadata should split sessions by information that influences content or creates visually different variations of the same application. Sessions split by these parameters will be analyzed separately by our UX analyzer.

```dart
MoveoOne().updateSessionMetadata({
  "test": "a",
  "locale": "eng",
});
```

**When to Call This Method:**
- When important information about the user or session changes during the app's lifecycle
- **Don't call before session starts**
- Use for parameters that create different visual or content variations
- **Session metadata examples:**
  - `sessionMetadata.put("test", "a");`
  - `sessionMetadata.put("locale", "eng");`
  - `sessionMetadata.put("app_version", "2.1.0");`


#### **updateAdditionalMetadata()**

Updates additional metadata for the session. This is used as data enrichment and enables specific queries or analysis by the defined split.

```dart
MoveoOne().updateAdditionalMetadata({
  "user_country": "US",
  "company": "example_company",
  "user_role": "admin", // or "user", "manager", "viewer"
  "acquisition_channel": "organic", // or "paid", "referral", "direct"
  "device_category": "mobile", // or "desktop", "tablet"
  "subscription_plan": "pro", // or "basic", "enterprise"
  "has_purchased": "true", // or "false"
});
```

**When to Call This Method:**
- For secondary or experimental data
- When you want to track data separately from main session metadata
- **Don't call before session starts**
- Use for data enrichment and specific analysis queries
- **Additional metadata examples:**
  - `additionalMetadata.put("app_version", "2.1.0");`
  - `additionalMetadata.put("user_country", "US");`
  - `additionalMetadata.put("company", "example_company");`
  - `additionalMetadata.put("user_role", "admin"); // or "user", "manager", "viewer"`
  - `additionalMetadata.put("acquisition_channel", "organic"); // or "paid", "referral", "direct"`
  - `additionalMetadata.put("device_category", "mobile"); // or "desktop", "tablet"`
  - `additionalMetadata.put("subscription_plan", "pro"); // or "basic", "enterprise"`
  - `additionalMetadata.put("has_purchased", "true"); // or "false"`

### Track Data

#### **track() Method**

Tracks events with explicit context specification.

```dart
MoveoOne().track(
  "home_screen", // Context
  MoveoOneData(
    semanticGroup: "navigation",
    id: "btn_submit",
    type: MoveoOneType.button,
    action: MoveoOneAction.tap,
    value: "Submit button clicked",
  ),
);
```

**When to Use track():**
- When you want to explicitly specify the event context
- When you need to change context between events
- When you want to use a different context than the one specified in start()

#### **tick() Method**

Tracks events using the context from the start() method.

```dart
MoveoOne().tick(
  MoveoOneData(
    semanticGroup: "user_interactions",
    id: "main_button",
    type: MoveoOneType.button,
    action: MoveoOneAction.appear,
    value: "primary_action",
  ),
);
```

**When to Use tick():**
- When tracking events within the same context
- When you want tracking without explicitly defining context
- When you want to track events in the same context specified in start()

#### **Understanding Context and Semantic Groups**

**Context:**
- Represents large, independent parts of the application
- Serves to divide the app into functional units that can exist independently
- Examples: `onboarding`, `main_app_flow`, `checkout_process`

**Semantic Groups:**
- Logical units within a context that group related elements
- Could be a group of elements or an entire screen (most common)
- Examples: `navigation`, `user_input`, `content_interaction`

#### **Method Call Order**

1. **initialize()** - Set up the library with API key
2. **start()** - Begin tracking session (required before any tracking)
3. **updateSessionMetadata()** / **updateAdditionalMetadata()** - Set metadata (optional)
4. **track()** / **tick()** - Track user interactions
5. **updateSessionMetadata()** / **updateAdditionalMetadata()** - Update metadata as needed

---

## Remote Config

Remote Config lets you change how the library behaves in apps that are already installed, without an app release. It is a set of values held in Moveo One for your organization. There is one Remote Config per organization, so it applies to every app that uses that organization's API key and to no other.

### Where to set it

Remote Config is set in the [Moveo One App](https://app.moveo.one/), in the settings of your organization. Changing it requires the admin role on the organization; other members can see the current values. No change to your app's code is needed: the library picks up whatever is set there.

### What it controls

Remote Config can set the same five settings you can set in code:

| Setting | Setter in code | Remote Config range |
|---------|----------------|---------------------|
| Predict timeout | `setPredictTimeout(int)` | 100 to 5000 ms |
| Max buffer size | `setMaxBufferSize(int)` | 10 to 5000 events |
| Flush interval | `setFlushInterval(int)` | 1 to 300 seconds |
| Logging | `setLogging(bool)` | on / off |
| Latency tracking | `calculateLatency(bool)` | on / off |

Each setting is independent: your organization can set one remotely and leave the others unset. Nothing else is remotely configurable.

### Precedence

For each setting, the library uses the first of these that is set:

1. the value in **Remote Config**,
2. the value **set in code** with the setter,
3. the **default**.

A remote value overrides the setter in both directions. Logging enabled in code can be switched off remotely, and latency tracking disabled in code can be switched on remotely. If your organization sets nothing in Remote Config, the library behaves exactly as your code and the defaults say.

Remotely enabled logging prints to the console exactly the lines `setLogging(true)` prints. It is intended for short diagnostic periods and should be switched off again afterwards.

### When it is fetched

- The library fetches Remote Config when you call `initialize` with a non-empty API key, and at no other time. There is no periodic refresh and no refresh when the app returns to the foreground.
- The fetch runs in the background. `initialize` returns immediately, and tracking, flushing and `predict` never wait for it.
- The library fetches once per API key per launch: once the fetch has succeeded, calling `initialize` again with the same API key makes no further request during that launch. Calling it with a different API key discards the values fetched for the previous one and fetches for the new one.
- If the fetch fails, the app carries on with the values set in code or the defaults. A failure that may be momentary (no connection, a timeout, a server error) is retried once, 5 seconds later.

A change made to Remote Config therefore reaches each device the next time the app is launched on it.

### When a fetched value takes effect

A fetched value is used from the moment it arrives, in the current launch:

| Setting | Takes effect |
|---------|--------------|
| Predict timeout | at the next `predict` call |
| Max buffer size | at the next tracked event |
| Flush interval | the next time the flush timer is scheduled; a timer already running is left to fire |
| Logging | immediately |
| Latency tracking | immediately |

### Nothing is stored on the device

Remote Config is held in memory only. The library writes nothing to your app's storage for it. Each launch therefore uses the values set in code or the defaults until the fetch returns, and for the whole launch when the device is offline.

### Turning Remote Config off

Remote Config is on by default. To turn it off, pass `remoteConfigEnabled: false` when you initialize the library:

```dart
MoveoOne().initialize("your_api_key", remoteConfigEnabled: false);
```

When it is off, the library makes no Remote Config request at all, and only the values set in code and the defaults apply. `initialize("your_api_key")` without the second argument leaves Remote Config on.

---

## Event Types and Actions

### **Event Types (MoveoOneType)**

| Type | Description | Use Case |
|------|-------------|----------|
| `button` | Clickable buttons, action triggers | Submit buttons, navigation buttons |
| `text` | Text labels, descriptions | Headers, labels, descriptions |
| `textEdit` | Input fields | Text inputs, search bars |
| `image` | Image components | Product images, avatars |
| `images` | Multiple images | Image galleries |
| `imageScrollHorizontal` | Horizontal image scrolling | Image carousels |
| `imageScrollVertical` | Vertical image scrolling | Image lists |
| `picker` | Selection components | Date pickers, dropdowns |
| `slider` | Slider controls | Volume controls, range selectors |
| `switchControl` | Toggle switches | Settings toggles |
| `progressBar` | Progress indicators | Loading bars, upload progress |
| `checkbox` | Checkbox controls | Multi-select options |
| `radioButton` | Radio button controls | Single-select options |
| `table` | Tabular data | Data tables, lists |
| `collection` | Collection views | Grid layouts, lists |
| `segmentedControl` | Segmented controls | Tab bars, segmented buttons |
| `stepper` | Step indicators | Multi-step forms |
| `datePicker` | Date selection | Calendar pickers |
| `timePicker` | Time selection | Clock pickers |
| `searchBar` | Search functionality | Search inputs |
| `webView` | Web content | Embedded web pages |
| `scrollView` | Scrollable content | Scrollable lists, pages |
| `activityIndicator` | Loading indicators | Spinners, loading states |
| `video` | Video content | Video players |
| `videoPlayer` | Video player controls | Play, pause, seek controls |
| `audioPlayer` | Audio player controls | Music players |
| `map` | Map components | Location maps |
| `tabBar` | Tab navigation | Bottom tabs, top tabs |
| `tabBarPage` | Tab page content | Individual tab content |
| `tabBarPageTitle` | Tab page titles | Tab headers |
| `tabBarPageSubtitle` | Tab page subtitles | Tab subheaders |
| `toolbar` | Toolbar components | Action bars |
| `alert` | Alert dialogs | Popup alerts |
| `alertTitle` | Alert titles | Alert headers |
| `alertSubtitle` | Alert subtitles | Alert descriptions |
| `modal` | Modal dialogs | Popup modals |
| `toast` | Toast notifications | Brief notifications |
| `badge` | Badge indicators | Notification badges |
| `dropdown` | Dropdown menus | Selection menus |
| `card` | Card components | Content cards |
| `chip` | Chip components | Tags, filters |
| `grid` | Grid layouts | Grid views |
| `custom` | Custom components | Any other UI element |

### **Event Actions (MoveoOneAction)**

| Action | Description | Use Case |
|--------|-------------|----------|
| `appear` | Component becomes visible | Screen loads, element appears |
| `disappear` | Component becomes hidden | Screen unloads, element hides |
| `swipe` | Swipe gesture | Swipe navigation, dismiss |
| `scroll` | Scrolling events | List scrolling, page scrolling |
| `drag` | Drag gesture | Dragging elements |
| `drop` | Drop gesture | Dropping elements |
| `tap` | Single tap | Button clicks, navigation |
| `doubleTap` | Double tap | Zoom in, quick actions |
| `longPress` | Long press | Context menus, options |
| `pinch` | Pinch gesture | Zoom in/out |
| `zoom` | Zoom action | Image zoom, map zoom |
| `rotate` | Rotation gesture | Image rotation |
| `submit` | Form submission | Form submits, data saves |
| `select` | Selection action | Item selection |
| `deselect` | Deselection action | Item deselection |
| `hover` | Hover state | Mouse hover (web) |
| `focus` | Component focus | Input focus |
| `blur` | Component blur | Input blur |
| `input` | Text input | Typing, text entry |
| `valueChange` | Value changes | Slider changes, toggle switches |
| `dragStart` | Drag begins | Drag initiation |
| `dragEnd` | Drag ends | Drag completion |
| `refresh` | Refresh action | Pull to refresh |
| `play` | Play action | Video/audio play |
| `pause` | Pause action | Video/audio pause |
| `stop` | Stop action | Video/audio stop |
| `seek` | Seek action | Video/audio seeking |
| `error` | Error state | Error handling |
| `success` | Success state | Success feedback |
| `cancel` | Cancel action | Cancel operations |
| `retry` | Retry action | Retry operations |
| `share` | Share action | Content sharing |
| `expand` | Expand action | Expandable content |
| `collapse` | Collapse action | Collapsible content |
| `edit` | Edit action | Edit operations |
| `custom` | Custom action | Any other interaction |

---

## Comprehensive Example Usage

Here's a complete example showing how to integrate Moveo One Analytics in a Flutter app:

```dart
import 'package:flutter/material.dart';
import 'package:moveoone_flutter/moveo_one.dart';
import 'package:moveoone_flutter/models/moveo_one_data.dart';
import 'package:moveoone_flutter/models/constants.dart';

void main() {
  // Initialize MoveoOne with your API key
  MoveoOne().initialize("your_api_key_here");
  
  // Start tracking session
  MoveoOne().start(
    "main_app_flow",
    metadata: {
      "app_version": "1.0.0",
      "platform": "mobile",
      "user_type": "new_user",
    }
  );
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Moveo Analytics Demo',
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  double _sliderValue = 50.0;

  @override
  void initState() {
    super.initState();
    
    // Track screen appearance
    MoveoOne().tick(
      MoveoOneData(
        semanticGroup: "screen_interaction",
        id: "home_screen",
        type: MoveoOneType.text,
        action: MoveoOneAction.appear,
        value: "Home screen loaded",
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              // Track settings button tap
              MoveoOne().track(
                "settings_screen",
                MoveoOneData(
                  semanticGroup: "navigation",
                  id: "settings_button",
                  type: MoveoOneType.button,
                  action: MoveoOneAction.tap,
                  value: "Settings button clicked",
                ),
              );
              // Navigate to settings
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Search bar
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Search',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) {
                // Track search input
                MoveoOne().tick(
                  MoveoOneData(
                    semanticGroup: "user_input",
                    id: "search_field",
                    type: MoveoOneType.textEdit,
                    action: MoveoOneAction.input,
                    value: value,
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            
            // Slider
            Text('Volume: ${_sliderValue.round()}%'),
            Slider(
              value: _sliderValue,
              min: 0,
              max: 100,
              onChanged: (value) {
                setState(() {
                  _sliderValue = value;
                });
                
                // Track slider change
                MoveoOne().tick(
                  MoveoOneData(
                    semanticGroup: "settings",
                    id: "volume_slider",
                    type: MoveoOneType.slider,
                    action: MoveoOneAction.valueChange,
                    value: value.toString(),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            
            // Action buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      // Track primary action
                      MoveoOne().tick(
                        MoveoOneData(
                          semanticGroup: "user_actions",
                          id: "primary_button",
                          type: MoveoOneType.button,
                          action: MoveoOneAction.tap,
                          value: "Primary action executed",
                        ),
                      );
                    },
                    child: const Text('Primary Action'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      // Track secondary action
                      MoveoOne().tick(
                        MoveoOneData(
                          semanticGroup: "user_actions",
                          id: "secondary_button",
                          type: MoveoOneType.button,
                          action: MoveoOneAction.tap,
                          value: "Secondary action executed",
                        ),
                      );
                    },
                    child: const Text('Secondary Action'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            
            // Image example
            Container(
              height: 200,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
              ),
              child: GestureDetector(
                onTap: () {
                  // Track image tap
                  MoveoOne().tick(
                    MoveoOneData(
                      semanticGroup: "content_interaction",
                      id: "sample_image",
                      type: MoveoOneType.image,
                      action: MoveoOneAction.tap,
                      value: "Sample image clicked",
                    ),
                  );
                },
                child: const Center(
                  child: Text('Sample Image (Tap to track)'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    // Track screen disappearance
    MoveoOne().tick(
      MoveoOneData(
        semanticGroup: "screen_interaction",
        id: "home_screen",
        type: MoveoOneType.text,
        action: MoveoOneAction.disappear,
        value: "Home screen unloaded",
      ),
    );
    
    _searchController.dispose();
    super.dispose();
  }
}
```

---

## Upgrading to 1.1.0

Version 1.1.0 needs no code changes: every existing method keeps its name and signature. An app that changes nothing can observe three things after upgrading:

- **The default predict timeout is 500 ms.** It was fixed at 5 seconds in earlier versions, so a `predict` call that sets nothing now reports a timeout much sooner. Call `setPredictTimeout(5000)` to keep the earlier value. See [Predict Timeout](#predict-timeout).
- **The default flush interval is 10 seconds.** Earlier versions sent buffered events about 150 ms after they were tracked. From 1.1.0 they are sent every 10 seconds, or as soon as the max buffer size is reached, as in the Moveo One iOS and Android libraries. Events arrive later, and events tracked in the last seconds before the app is closed can be lost. Call `setFlushInterval(1)` for the shortest interval the setter allows.
- **The library reports version 1.1.0.** This is the `libVersion` sent with the session start event. The version number now matches the Moveo One iOS and Android libraries that support Remote Config.

Both defaults can also be changed for installed apps in [Remote Config](#remote-config).

---

## Prediction API

The MoveoOne library includes a prediction method that allows you to get real-time predictions from your trained models using the current user's session data.

### Basic Usage

```dart
// Make sure to start a session first
MoveoOne().start("app_context", metadata: {
  "version": "1.0.0",
  "environment": "production"
});

// Get prediction from a model
final result = await MoveoOne().predict("your-model-id");

if (result.success) {
  print("Prediction probability: ${result.predictionProbability}");
  print("Binary result: ${result.predictionBinary}");
} else {
  print("Error: ${result.message}");
}
```

### Latency Calculation

The MoveoOne library automatically tracks prediction latency and sends performance data to the Dolphin service for monitoring and analytics. This feature is enabled by default but can be controlled programmatically.

#### Enable/Disable Latency Tracking

```dart
// Enable latency calculation (default behavior)
MoveoOne().calculateLatency(true);

// Disable latency calculation
MoveoOne().calculateLatency(false);
```

A value set in [Remote Config](#remote-config) overrides this setter: latency tracking disabled here can be switched on remotely, and the other way round.

#### How It Works

When latency calculation is enabled:
1. **Start time tracking**: Records the timestamp when the prediction request begins
2. **End time tracking**: Records the timestamp when the prediction response is received
3. **Async reporting**: Sends latency data to `/api/prediction-latency` endpoint asynchronously after returning the prediction result
4. **No performance impact**: The latency tracking runs in the background and doesn't affect the prediction response time

### Prerequisites

Before using the predict method, ensure:

1. **Session is started**: Call `MoveoOne().start()` before making predictions
2. **Valid token**: The MoveoOne instance must be initialized with a valid API token
3. **Model access**: Your token must have access to the specified model

### Method Signature

```dart
Future<PredictionResult> predict(String modelId)
```

**Parameters:**
- `modelId` (String, required): The ID of the model to use for prediction

**Returns:** Future that resolves to a PredictionResult object with the following properties:

### Response Examples

#### Successful Prediction

```dart
PredictionResult(
  success: true,
  status: 'success',
  predictionProbability: 0.85,
  predictionBinary: true,
)
```

#### Pending Model Loading

```dart
PredictionResult(
  success: false,
  status: 'pending',
  message: 'Model is loading',
)
```

#### Error Responses

**Invalid Model ID**
```dart
PredictionResult(
  success: false,
  status: 'invalid_model_id',
  message: 'Model ID is required and must be a non-empty string',
)
```

**Not Initialized**
```dart
PredictionResult(
  success: false,
  status: 'not_initialized',
  message: 'MoveoOne must be initialized with a valid token before using predict method',
)
```

**No Session Started**
```dart
PredictionResult(
  success: false,
  status: 'no_session',
  message: 'Session must be started before making predictions. Call start() method first.',
)
```

**Model Not Found**
```dart
PredictionResult(
  success: false,
  status: 'not_found',
  message: 'Model not found or not accessible',
)
```

**Conflict - Conditional Event Not Found**
```dart
PredictionResult(
  success: false,
  status: 'conflict',
  message: 'Conditional event not found',
)
```

**Target Already Reached**
```dart
PredictionResult(
  success: false,
  status: 'target_already_reached',
  message: 'Completion target already reached - prediction not applicable',
)
```

**Server Error**
```dart
PredictionResult(
  success: false,
  status: 'server_error',
  message: 'Server error processing prediction request',
)
```

**Network Error**
```dart
PredictionResult(
  success: false,
  status: 'network_error',
  message: 'Network error - please check your connection',
)
```

**Request Timeout**
```dart
PredictionResult(
  success: false,
  status: 'timeout',
  message: 'Request timed out after 500 milliseconds',
)
```

The message states the predict timeout that applied to that call, so it shows a different number when the timeout has been set in code or in Remote Config.

### Predict Timeout

The predict timeout is configurable and defaults to **500 milliseconds**. In versions before 1.1.0 it was fixed at 5 seconds, so an app that sets nothing gets a timeout much sooner after upgrading.

```dart
// Predict timeout, in milliseconds. Allowed range: 100 to 5000.
// A value set in Remote Config overrides this one.
MoveoOne().setPredictTimeout(800);
```

The timeout is measured as in earlier versions: it is the longest the library waits for the prediction request as a whole, from sending it to receiving the full response.

### Advanced Usage Example

```dart
Future<Map<String, dynamic>?> getPersonalizedRecommendations(String userId) async {
  try {
    final prediction = await MoveoOne().predict("recommendation-model-$userId");
    
    if (prediction.success) {
      // Prediction completed successfully
      if (prediction.predictionBinary) {
        return {
          "showRecommendations": true,
          "confidence": prediction.predictionProbability
        };
      } else {
        return {
          "showRecommendations": false,
          "reason": "Low confidence prediction"
        };
      }
    } else {
      // Handle all error states (including pending)
      print("Prediction failed: ${prediction.message}");
      return null;
    }
  } catch (error) {
    print("Unexpected error during prediction: $error");
    return null;
  }
}
```

### Notes

- The `predict` method is **non-blocking** and won't affect your application's performance
- Every prediction request has a timeout to prevent hanging: **500 milliseconds** by default (5 seconds in versions before 1.1.0), configurable with `setPredictTimeout(int)` or in Remote Config. See [Predict Timeout](#predict-timeout)
- The method automatically uses the current session ID from the MoveoOne instance
- The method returns a Future, so you can use `async/await` or `.then()`

---

## Obtain API Key

To obtain an API key:

1. Visit [Moveo One App](https://app.moveo.one/)
2. Sign up for an account
3. Create a new project
4. Get your unique API token from the project settings
5. Contact us at **info@moveo.one** for integration support

---

## Dashboard Access

Once your data is being tracked, you can access your analytics through the Moveo One Dashboard at [https://app.moveo.one/](https://app.moveo.one/)

The dashboard provides:
- **Analytics viewing**
- **User behavior patterns**
- **Interaction flow visualization**
- **Custom report generation**
- **Data export capabilities**

---

## Contributing

### Running the tests

The library's tests drive the real SDK against an HTTP server that runs inside the test process, so they need no device, no simulator and no network access to Moveo One.

```sh
flutter test
```

---

## Support

For any issues or support, feel free to:
- Open an **issue** on our [GitHub repository](https://github.com/divstechnologydev/moveoone-flutter/issues)
- Email us at [**info@moveo.one**](mailto:info@moveo.one)

