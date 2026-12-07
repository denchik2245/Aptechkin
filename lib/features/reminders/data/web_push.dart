import 'dart:async';
import 'dart:convert';

import 'package:aptechka/core/platform/push_bridge.dart';
import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/reminders/domain/notification_plan.dart';
import 'package:aptechka/features/reminders/domain/web_push_plan.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// The device as the push server knows it.
class PushDevice {
  const PushDevice(this.id, this.secret, this.endpoint);
  final String id;
  final String secret;
  final String endpoint;

  Map<String, Object?> toJson() => {
    'id': id,
    'secret': secret,
    'endpoint': endpoint,
  };

  static PushDevice? tryParse(String? source) {
    if (source == null) return null;
    try {
      final json = jsonDecode(source) as Map<String, Object?>;
      return PushDevice(
        json['id']! as String,
        json['secret']! as String,
        json['endpoint']! as String,
      );
    } catch (_) {
      return null;
    }
  }
}

/// `/api/push/*` of the account server (`server/push.py`). The device is
/// not linked to the account: no session is sent.
class PushApi {
  PushApi(this.account, {this.timeout = const Duration(seconds: 15)});

  final AccountApi account;
  final Duration timeout;

  Future<PushDevice> register(
    Map<String, Object?> subscription,
    PushDevice? known,
  ) async {
    final body = await _post('push/register', {
      'subscription': subscription,
      if (known != null) 'deviceId': known.id,
      if (known != null) 'secret': known.secret,
    });
    return PushDevice(
      body['deviceId']! as String,
      body['secret']! as String,
      subscription['endpoint']! as String,
    );
  }

  Future<void> plan(PushDevice device, List<Map<String, Object?>> items) =>
      _post('push/plan', {
        'deviceId': device.id,
        'secret': device.secret,
        'items': items,
      });

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> body,
  ) async {
    final http.Response response;
    try {
      response = await account.client
          .post(
            account.baseUri.resolve(path),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } catch (_) {
      throw const AccountApiException.network();
    }
    Map<String, Object?> json;
    try {
      json = Map<String, Object?>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      throw AccountApiException('bad_response', status: response.statusCode);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return json;
    throw AccountApiException(
      json['error'] as String? ?? 'http_${response.statusCode}',
      status: response.statusCode,
    );
  }
}

/// Web Push reminders of the web version: after every change the app sends
/// its plan ([planNotifications] → [webPushItems]) to the server, which
/// sends each push at its time. The counterpart of `SystemNotifications`
/// on Android; see `docs/progress/code.md`, «Web Push».
abstract final class WebPush {
  static const deviceKey = 'aptechka_web_push_device_v1';

  static Future<void> _queue = Future.value();

  /// The browser can receive pushes (web build, Push API present).
  static bool get available =>
      kIsWeb && pushPermission != PushPermission.unsupported;

  /// Sends the plan for [state]. Does nothing without the permission (the
  /// person turns pushes on with «Включить уведомления»). Calls run one
  /// after another; failures wait for the next change.
  static Future<void> sync(AppState state, {required AccountApi api}) {
    if (pushPermission != PushPermission.granted) return Future.value();
    return _queue = _queue.then((_) async {
      try {
        await _sync(state, PushApi(api));
      } catch (error) {
        debugPrint('Web push plan was not sent: $error');
      }
    });
  }

  static Future<void> _sync(AppState state, PushApi api) async {
    final subscription = await currentPushSubscription();
    if (subscription == null) return;
    final json = (jsonDecode(subscription) as Map).cast<String, Object?>();
    final preferences = SharedPreferencesAsync();
    var device = PushDevice.tryParse(await preferences.getString(deviceKey));
    Future<PushDevice> register() async {
      final registered = await api.register(json, device);
      await preferences.setString(deviceKey, jsonEncode(registered.toJson()));
      return registered;
    }

    if (device == null || device.endpoint != json['endpoint']) {
      device = await register();
    }
    final items = webPushItems(planNotifications(state, DateTime.now()));
    try {
      await api.plan(device, items);
    } on AccountApiException catch (error) {
      // The server dropped the device (a gone subscription, a new key).
      if (error.code != 'unknown_device') rethrow;
      device = await register();
      await api.plan(device, items);
    }
    closePushes(settledWebPushTags(state, await shownPushes()));
  }
}
