// Driver presence: the dispatch availability signal. The backend only
// auto-assigns routes to drivers seen within its 90 s presence window, so the
// console must beat POST /auth/driver/presence while it is open (site: 30 s).

import 'package:fake_async/fake_async.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finalyr_app/providers/auth_provider.dart';
import 'package:finalyr_app/providers/driver_provider.dart';
import 'package:finalyr_app/services/api_client.dart';
import 'package:finalyr_app/services/driver_service.dart';
import 'package:finalyr_app/screens/driver/driver_console_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> calls;
  late DriverService service;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      return http.Response('{}', 200);
    });
    service = DriverService.withClient(
      ApiClient.withHttpClient(client, baseUrl: 'http://test.local'),
    );
  });

  int presenceBeats() =>
      calls.where((c) => c == 'POST /auth/driver/presence').length;

  test('presence hits POST /auth/driver/presence', () async {
    await service.sendPresence();
    expect(calls, ['POST /auth/driver/presence']);
  });

  testWidgets('closing the console safely stops its polling', (tester) async {
    final auth = AuthProvider();
    final driver = DriverProvider(auth, service: service);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DriverProvider>.value(value: driver),
        ],
        child: const MaterialApp(home: DriverConsoleScreen()),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
    driver.dispose();
    auth.dispose();
  });

  test('closing during a pending load does not restart presence', () async {
    final gate = Completer<void>();
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/vehicle/' || request.url.path == '/rides/') {
        await gate.future;
      }
      return http.Response('[]', 200);
    });
    final delayedService = DriverService.withClient(
      ApiClient.withHttpClient(client, baseUrl: 'http://test.local'),
    );
    final auth = AuthProvider();
    final driver = DriverProvider(auth, service: delayedService);
    final load = driver.load();
    driver.stopBoardPolling();
    gate.complete();
    await load;
    await Future<void>.delayed(Duration.zero);
    expect(presenceBeats(), 0);
    driver.dispose();
    auth.dispose();
  });

  test('the console beats on open, every 30 s, and stops when it closes', () {
    fakeAsync((async) {
      final provider = DriverProvider(AuthProvider(), service: service);
      provider.load();
      async.flushMicrotasks();
      expect(presenceBeats(), 1, reason: 'the website beats immediately on mount');

      async.elapse(const Duration(seconds: 30));
      async.flushMicrotasks();
      expect(presenceBeats(), 2);

      provider.stopBoardPolling();
      async.elapse(const Duration(seconds: 60));
      async.flushMicrotasks();
      expect(presenceBeats(), 2, reason: 'a closed console must stop beating');
    });
  });
}
