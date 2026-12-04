## 1.1.0
Remote Config: the library fetches its organization's Remote Config at `initialize` and obeys it without an app release. It can be turned off with `initialize(token, remoteConfigEnabled: false)`.

New setters: `setPredictTimeout`, `setMaxBufferSize`, `setFlushInterval`, `setLogging`.

Behaviour changes for apps that set nothing: the default predict timeout is 500 ms (was 5 seconds) and the default flush interval is 10 seconds (was 150 ms). See "Upgrading to 1.1.0" in the README.

The version number jumps from 0.0.15 to 1.1.0 to match the Moveo One iOS and Android libraries that support Remote Config. No code changes are needed to upgrade.

## 0.0.15
Prediction api added

## 0.0.14
Metadata optional in track/tick, identify method removed

## 0.0.13
Additional metadata update method using update_metadata type

## 0.0.12
Additional metadata update method fixed

## 0.0.11
Additional metadata update method for additional metadata tracking

## 0.0.10
Metadata is optional in MoveoOneData object

## 0.0.9
Metadata removed from track and tick events

## 0.0.8
Http dependency change to 1.0.0

## 0.0.7
Http depenedency change

## 0.0.6
unused action types removed

## 0.0.5
libVersion added to metadata of start session

## 0.0.4
Metadata param added to start session method

## 0.0.3
Demo project and api request fix added

## 0.0.2
Added proper authorization

## 0.0.1
Initial version

