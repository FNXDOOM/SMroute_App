import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finalyr_app/models/payment_transaction.dart';
import 'package:finalyr_app/models/ride_request_record.dart';
import 'package:finalyr_app/models/shared_route.dart';
import 'package:finalyr_app/providers/auth_provider.dart';
import 'package:finalyr_app/providers/driver_provider.dart';
import 'package:finalyr_app/providers/payment_provider.dart';
import 'package:finalyr_app/providers/ride_provider.dart';
import 'package:finalyr_app/screens/driver/carpool_run_screen.dart';
import 'package:finalyr_app/screens/driver/driver_console_screen.dart';
import 'package:finalyr_app/screens/payment/payment_screen.dart';
import 'package:finalyr_app/services/api_client.dart';
import 'package:finalyr_app/services/driver_service.dart';
import 'package:finalyr_app/services/map_tiles.dart';
import 'package:finalyr_app/theme/app_theme.dart';
import 'package:finalyr_app/widgets/fare_payment_panel.dart';

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('DriverService contract fixes', () {
    test('setVehicleStatus sends only status and updateRideStatus sends vehicle_id on assign', () async {
      final recorded = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        recorded.add({
          'method': request.method,
          'path': request.url.path,
          'body': request.body.isEmpty ? null : jsonDecode(request.body),
        });
        return _json({});
      });
      final service = DriverService.withClient(
        ApiClient.withHttpClient(client, baseUrl: 'http://test.local'),
      );

      await service.setVehicleStatus(7, 'active');
      await service.updateRideStatus(rideId: 42, status: 'assigned', vehicleId: 7);

      expect(recorded[0]['path'], '/vehicle/7');
      expect(recorded[0]['body'], {'status': 'active'});
      expect(recorded[1]['path'], '/rides/42/status');
      expect(recorded[1]['body'], {'status': 'assigned', 'vehicle_id': 7});
    });

    test('pushMyLocation sets an informative error when no vehicle is selected', () async {
      final auth = AuthProvider();
      final driver = DriverProvider(auth);
      addTearDown(() {
        driver.dispose();
        auth.dispose();
      });

      final ok = await driver.pushMyLocation();
      expect(ok, isFalse);
      expect(driver.error, contains('Select a vehicle'));
    });
  });

  group('Payment purpose & pre-completion fixes', () {
    test('PaymentTransaction parses backend ride_fare purpose cleanly', () {
      final tx = PaymentTransaction.fromJson({
        'id': 15,
        'ride_request_id': 88,
        'purpose': 'ride_fare',
        'amount': 2400,
        'status': 'paid',
        'verified': true,
        'razorpay_order_id': 'order_abc',
        'razorpay_payment_id': 'pay_xyz',
      });
      expect(tx.label, 'Ride #88 payment');
      expect(tx.amount, 24.0);
      expect(tx.isPaid, isTrue);
      expect(tx.razorpayOrderId, 'order_abc');
      expect(tx.razorpayPaymentId, 'pay_xyz');
      expect(PaymentTransaction.isRidePurpose(tx.purpose), isTrue);
    });

    test('pre-completion ride blocks payment before hitting create-order', () async {
      var orderPosts = 0;
      final api = ApiClient.withHttpClient(
        MockClient((request) async {
          if (request.method == 'POST') orderPosts++;
          return _json({});
        }),
        baseUrl: 'http://test.local',
      );
      final provider = RideProvider(api: api);
      addTearDown(provider.dispose);

      provider.debugSetRides([
        const RideRequestRecord(
          id: 50,
          pickupLat: 12.97,
          pickupLng: 77.59,
          destLat: 12.98,
          destLng: 77.60,
          status: 'in_progress',
          rideOptionId: 'swift-x',
        ),
      ], currentRideId: 50);

      expect(await provider.payActiveRideFare(), isFalse);
      expect(orderPosts, 0);
      expect(provider.paymentError, contains('completed'));
    });

    test('payRideFare pays a completed historical ride without touching active ride', () async {
      final api = ApiClient.withHttpClient(
        MockClient((request) async {
          if (request.url.path == '/payments/create-order') {
            return _json({
              'payment_id': 9,
              'razorpay_order_id': 'order_9',
              'razorpay_key_id': 'rzp_test',
              'amount': 1500,
              'currency': 'INR',
            });
          }
          return _json([]);
        }),
        baseUrl: 'http://test.local',
      );
      final provider = RideProvider(
        api: api,
        checkout: (_) async => true,
      );
      addTearDown(provider.dispose);

      const active = RideRequestRecord(
        id: 100,
        pickupLat: 12.97,
        pickupLng: 77.59,
        destLat: 12.98,
        destLng: 77.60,
        status: 'in_progress',
        rideOptionId: 'swift-x',
      );
      const completedPast = RideRequestRecord(
        id: 77,
        pickupLat: 12.95,
        pickupLng: 77.58,
        destLat: 12.96,
        destLng: 77.61,
        status: 'completed',
        rideOptionId: 'swift-x',
        rideOptionName: 'SwiftX',
      );
      provider.debugSetRides([active, completedPast], currentRideId: 100);

      expect(await provider.payRideFare(completedPast), isTrue);
      expect(provider.currentRideId, 100);
      expect(provider.paymentPhase, PaymentPhase.paid);
    });
  });

  group('Redesigned UI widgets', () {
    testWidgets('FarePaymentPanel displays pre-completion lock state safely', (tester) async {
      final provider = RideProvider();
      addTearDown(provider.dispose);
      provider.debugSetRides([
        const RideRequestRecord(
          id: 12,
          pickupLat: 12.97,
          pickupLng: 77.59,
          destLat: 12.98,
          destLng: 77.60,
          status: 'arriving',
          rideOptionId: 'swift-x',
          rideOptionName: 'SwiftX',
          rideOptionPrice: '₹12–15',
        ),
      ], currentRideId: 12);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(body: FarePaymentPanel(onPay: () {})),
          ),
        ),
      );

      expect(find.textContaining('unlocks automatically'), findsOneWidget);
      expect(find.text('Pay fare · Razorpay'), findsNothing);
    });

    testWidgets('CarpoolRunScreen never renders duplicate Start driving buttons', (tester) async {
      final api = ApiClient.withHttpClient(
        MockClient((request) async {
          if (request.url.path == '/vehicle/') {
            return _json([
              {
                'id': 3,
                'license_plate': 'KA01AB1234',
                'capacity': 4,
                'status': 'active',
                'assigned_route_id': 'route-1',
              },
            ]);
          }
          if (request.url.path == '/rides/') {
            return _json([
              {
                'id': 11,
                'pickup_lat': 12.9719,
                'pickup_lng': 77.6412,
                'dest_lat': 12.9756,
                'dest_lng': 77.6066,
                'status': 'assigned',
                'is_shared': true,
                'carpool_status': 'boarded',
              },
              {
                'id': 12,
                'pickup_lat': 12.9722,
                'pickup_lng': 77.6415,
                'dest_lat': 12.9749,
                'dest_lng': 77.6080,
                'status': 'assigned',
                'is_shared': true,
                'carpool_status': 'driver_accepted',
              },
            ]);
          }
          if (request.url.path == '/route/history/route-1') {
            return _json({
              'route_id': 'route-1',
              'vehicle_id': 3,
              'status': 'solved',
              'problem': 'pdp',
              'geometry': const [
                [77.6412, 12.9719],
                [77.6066, 12.9756],
              ],
              'legs': const [],
              'route_metadata': const {
                'carpool_run': true,
                'driver_accepted': true,
                'problem': 'pdp',
              },
              'waypoints': const [
                {
                  'id': 1,
                  'sequence': 0,
                  'lat': 12.9719,
                  'lng': 77.6412,
                  'waypoint_type': 'pickup',
                  'passenger_ids': [11, 12],
                },
                {
                  'id': 2,
                  'sequence': 1,
                  'lat': 12.9756,
                  'lng': 77.6066,
                  'waypoint_type': 'destination',
                  'passenger_ids': [11, 12],
                },
              ],
            });
          }
          return _json({});
        }),
        baseUrl: 'http://test.local',
      );
      final auth = AuthProvider();
      final driver = DriverProvider(auth, service: DriverService.withClient(api));
      addTearDown(() {
        driver.stopBoardPolling();
        driver.dispose();
        auth.dispose();
      });

      final route = SharedRoute.fromRoutePlanJson({
        'route_id': 'route-1',
        'vehicle_id': 3,
        'status': 'solved',
        'problem': 'pdp',
        'geometry': const [
          [77.6412, 12.9719],
          [77.6066, 12.9756],
        ],
        'legs': const [],
        'route_metadata': const {
          'carpool_run': true,
          'driver_accepted': true,
          'problem': 'pdp',
        },
        'waypoints': const [
          {
            'id': 1,
            'sequence': 0,
            'lat': 12.9719,
            'lng': 77.6412,
            'waypoint_type': 'pickup',
            'passenger_ids': [11, 12],
          },
          {
            'id': 2,
            'sequence': 1,
            'lat': 12.9756,
            'lng': 77.6066,
            'waypoint_type': 'destination',
            'passenger_ids': [11, 12],
          },
        ],
      });
      driver.debugSetBoard([
        RideRequestRecord.fromJson({
          'id': 11,
          'pickup_lat': 12.9719,
          'pickup_lng': 77.6412,
          'dest_lat': 12.9756,
          'dest_lng': 77.6066,
          'status': 'assigned',
          'is_shared': true,
          'carpool_status': 'boarded',
        }),
        RideRequestRecord.fromJson({
          'id': 12,
          'pickup_lat': 12.9722,
          'pickup_lng': 77.6415,
          'dest_lat': 12.9749,
          'dest_lng': 77.6080,
          'status': 'assigned',
          'is_shared': true,
          'carpool_status': 'driver_accepted',
        }),
      ], vehicle: const DriverVehicle(
        id: 3,
        licensePlate: 'KA01AB1234',
        capacity: 4,
        status: 'active',
        assignedRouteId: 'route-1',
      ));
      driver.debugSetAssignedRoute(route);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DriverProvider>.value(value: driver),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const CarpoolRunScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.textContaining('Start driving'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.textContaining('Start driving'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Announce'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Announce'), findsOneWidget);
      expect(tester.takeException(), isNull);
      driver.stopBoardPolling();
      await tester.pumpWidget(const SizedBox.shrink());
      MapTiles.reset();
    });

    testWidgets('DriverConsoleScreen renders the dispatch board and previews a carpool on its map', (tester) async {
      final api = ApiClient.withHttpClient(
        MockClient((request) async => _json([])),
        baseUrl: 'http://test.local',
      );
      final auth = AuthProvider();
      final driver = DriverProvider(auth, service: DriverService.withClient(api));
      addTearDown(() {
        driver.stopBoardPolling();
        driver.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DriverProvider>.value(value: driver),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const DriverConsoleScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Driver console'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Expand or collapse trip details'));
      await tester.pumpAndSettle();
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);

      driver.debugSetAssignedRoute(SharedRoute.fromRoutePlanJson({
        'route_id': 'console-preview',
        'vehicle_id': 3,
        'status': 'needs_reoptimization',
        'geometry': const [],
        'route_metadata': const {'carpool_run': true},
        'waypoints': const [
          {
            'sequence': 0,
            'lat': 12.9719,
            'lng': 77.6412,
            'waypoint_type': 'pickup',
          },
          {
            'sequence': 1,
            'lat': 12.9756,
            'lng': 77.6066,
            'waypoint_type': 'destination',
          },
        ],
      }));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('New carpool run ready'), findsOneWidget);
      expect(find.byTooltip('Fit map to trip'), findsOneWidget);
      expect(find.text('Route updating'), findsOneWidget);
      expect(find.byType(PolylineLayer), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('private trip requests road geometry once across GPS updates', (
      tester,
    ) async {
      var routeRequests = 0;
      final api = ApiClient.withHttpClient(
        MockClient((request) async {
          if (request.url.path == '/routing/route') {
            routeRequests++;
            expect(request.url.queryParameters['from_lat'], '12.9719');
            expect(request.url.queryParameters['to_lat'], '12.9756');
            return _json({
              'distanceMeters': 4000,
              'durationSeconds': 600,
              'geometry': [
                [77.6412, 12.9719],
                [77.63, 12.98],
                [77.6066, 12.9756],
              ],
            });
          }
          return _json([]);
        }),
        baseUrl: 'http://test.local',
      );
      final auth = AuthProvider();
      final driver = DriverProvider(auth, service: DriverService.withClient(api));
      addTearDown(() {
        driver.dispose();
        auth.dispose();
      });

      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DriverProvider>.value(value: driver),
          ],
          child: MaterialApp(theme: AppTheme.dark, home: const DriverConsoleScreen()),
        ),
      );
      await tester.pump();

      const ride = RideRequestRecord(
        id: 7,
        pickupLat: 12.9719,
        pickupLng: 77.6412,
        destLat: 12.9756,
        destLng: 77.6066,
        status: 'assigned',
        isShared: false,
      );
      const vehicle = DriverVehicle(
        id: 3,
        licensePlate: 'KA01AB1234',
        capacity: 4,
        status: 'active',
        lat: 12.965,
        lng: 77.652,
      );
      driver.debugSetBoard([ride], vehicle: vehicle);
      await tester.pumpAndSettle();
      expect(routeRequests, 1);
      expect(
        tester.widgetList<PolylineLayer>(find.byType(PolylineLayer)).last
            .polylines.single.points.length,
        3,
      );

      driver.debugSetBoard(
        [ride.copyWithStatus('arriving')],
        vehicle: vehicle.copyWith(lat: 12.970),
      );
      await tester.pumpAndSettle();
      expect(routeRequests, 1);
      expect(find.text('Trip · 10 min · 4.0 km'), findsOneWidget);
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      await tester.tap(find.byTooltip('Follow vehicle'));
      await tester.pump();
      expect(find.byTooltip('Stop following vehicle'), findsOneWidget);
      expect(tester.getBottomLeft(find.byTooltip('Stop following vehicle')).dy,
          lessThan(tester.getTopLeft(find.byType(ListView).first).dy));
      await tester.drag(find.byType(FlutterMap), const Offset(60, -24));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Follow vehicle'), findsOneWidget);
      expect(find.text('Start trip'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('PaymentScreen renders hero card, metrics, and filter tabs', (tester) async {
      final pay = PaymentProvider();
      final ride = RideProvider();
      addTearDown(() {
        pay.dispose();
        ride.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PaymentProvider>.value(value: pay),
            ChangeNotifierProvider<RideProvider>.value(value: ride),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: const PaymentScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('Total spent on rides'), findsOneWidget);
      expect(find.text('TRANSACTION LEDGER'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
