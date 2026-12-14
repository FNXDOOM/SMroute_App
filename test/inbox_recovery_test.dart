import 'dart:async';
import 'dart:convert';

import 'package:finalyr_app/models/shared_route.dart';
import 'package:finalyr_app/providers/notification_provider.dart';
import 'package:finalyr_app/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  final page = jsonEncode({
    'notifications': [
      {'id': 42, 'is_read': false},
    ],
    'unread_count': 125,
  });

  test('server badge counts unread rows outside the current page', () async {
    final client = MockClient(
      (request) async =>
          http.Response(request.method == 'GET' ? page : '{}', 200),
    );
    final provider = NotificationProvider(
      api: ApiClient.withHttpClient(client, baseUrl: 'http://test.local'),
    );
    addTearDown(provider.dispose);
    await provider.loadNotifications(connectRealtime: false);
    expect(provider.unreadCount, 125);
    await provider.markRead('42');
    await provider.markRead('42');
    expect(provider.unreadCount, 124);
    await provider.markAllRead();
    expect(provider.unreadCount, 0);
  });

  test('late inbox response cannot restore a signed-out account', () async {
    final pending = Completer<http.Response>();
    final provider = NotificationProvider(
      api: ApiClient.withHttpClient(
        MockClient((_) => pending.future),
        baseUrl: 'http://test.local',
      ),
    );
    addTearDown(provider.dispose);
    final loading = provider.loadNotifications(connectRealtime: false);
    provider.clear();
    pending.complete(http.Response(page, 200));
    await loading;
    expect(provider.filteredNotifications, isEmpty);
    expect(provider.unreadCount, 0);
  });

  test('same route revision restores driver and passenger geometry', () {
    final plan = <String, dynamic>{
      'route_id': 'same-run',
      'geometry': [
        [77.6, 13.0],
        [77.7, 13.1],
      ],
    };
    final rider = SharedRoute.fromJson({...plan, 'route_revision': 2})!;
    final driver = SharedRoute.fromRoutePlanJson({
      ...plan,
      'route_metadata': {'route_revision': 2},
    })!;
    expect(driver.revision, 2);
    expect(rider.revision, driver.revision);
    expect(rider.needsReoptimization, isFalse);
    expect(driver.needsReoptimization, isFalse);
  });
}
