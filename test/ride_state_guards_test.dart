// Regression guards for ride-state integrity: a stale status poll must never
// write onto a rebooked ride, and logout must clear the confirmed pickup so one
// account's trip cannot leak into the next.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finalyr_app/models/assigned_vehicle.dart';
import 'package:finalyr_app/models/mock_data.dart';
import 'package:finalyr_app/models/ride_request_record.dart';
import 'package:finalyr_app/providers/ride_provider.dart';
import 'package:finalyr_app/services/api_client.dart';
import 'package:finalyr_app/services/geocoding_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  ApiClient clientReturning(Future<http.Response> Function(http.Request) handler) =>
      ApiClient.withHttpClient(MockClient(handler), baseUrl: 'http://test.local');

  Map<String, dynamic> rideJson(int id, String status) => {
        'id': id,
        'status': status,
        'pickup_lat': 12.9716,
        'pickup_lng': 77.5946,
        'dest_lat': 12.9352,
        'dest_lng': 77.6245,
      };

  test('booking needs a real pickup and retries retain the booking ID', () async {
    final ids = <String>[];
    final provider = RideProvider(api: clientReturning((request) async {
      if (request.url.path == '/rides/request') {
        ids.add(jsonDecode(request.body)['booking_id'] as String);
        return http.Response('{"detail":"response lost"}', 503);
      }
      return http.Response('null', 200);
    }));
    addTearDown(provider.dispose);
    provider.selectOption(MockData.rideOptions.first);
    provider.setDestinationPoint(
      const PlaceSuggestion(lat: 12.94, lng: 77.6, label: 'College'),
    );
    expect(await provider.confirmBooking(), isFalse);
    expect(provider.error, contains('pickup'));
    expect(ids, isEmpty);
    provider.setPickup(point: const GeoPoint(12.97, 77.59), label: 'Home');
    final first = provider.confirmBooking();
    expect(await provider.confirmBooking(), isFalse);
    await first;
    await provider.confirmBooking();
    expect(ids, hasLength(2));
    expect(ids.first, isNotEmpty);
    expect(ids.last, ids.first);
    provider.setPickup(point: const GeoPoint(12.98, 77.59), label: 'Office');
    await provider.confirmBooking();
    expect(ids.last, isNot(ids.first));
  });

  test('same-status replacement and return to matching clear old GPS', () async {
    var status = 'assigned';
    final provider = RideProvider(api: clientReturning((request) async {
      final body = switch (request.url.path) {
        '/rides/44' => {...rideJson(44, status), 'is_shared': false},
        '/rides/44/vehicle' when status == 'assigned' =>
          {'id': 8, 'license_plate': 'NEW', 'status': 'active'},
        _ => null,
      };
      return http.Response(jsonEncode(body), 200);
    }));
    addTearDown(provider.dispose);
    provider.debugSetRides([
      RideRequestRecord.fromJson({...rideJson(44, 'assigned'), 'is_shared': false}),
    ], currentRideId: 44);
    provider.debugSetVehicle(AssignedVehicle(id: 7, licensePlate: 'OLD', status: 'active'));
    await provider.debugPollStatusOnce();
    expect(provider.assignedVehicle?.id, 8);
    status = 'clustered';
    await provider.debugPollStatusOnce();
    expect(provider.assignedVehicle, isNull);
    expect(provider.stage, BookingStage.matching);
    status = 'assigned';
    await provider.refreshActiveRide();
    expect(provider.assignedVehicle?.id, 8);
  });

  test('an old vehicle read cannot overwrite a refreshed assignment', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final provider = RideProvider(api: clientReturning((request) async {
      if (request.url.path == '/rides/44/vehicle') {
        if (!started.isCompleted) {
          started.complete();
          await release.future;
          return http.Response('{"id":7,"license_plate":"OLD"}', 200);
        }
        return http.Response('{"id":8,"license_plate":"NEW"}', 200);
      }
      if (request.url.path == '/rides/44') {
        return http.Response(jsonEncode(rideJson(44, 'assigned')), 200);
      }
      return http.Response('null', 200);
    }));
    addTearDown(provider.dispose);
    provider.debugSetRides([
      RideRequestRecord.fromJson(rideJson(44, 'assigned')),
    ], currentRideId: 44);
    final oldRead = provider.debugPollVehiclePositionFallback();
    await started.future;
    await provider.refreshActiveRide();
    release.complete();
    await oldRead;
    expect(provider.assignedVehicle?.id, 8);
    provider.handleRideStatusUpdate('cancelled', 44);
    expect(provider.assignedVehicle, isNull);
  });

  test('logout discards an earlier account’s late ride history', () async {
    final gate = Completer<void>();
    final provider = RideProvider(api: clientReturning((request) async {
      await gate.future;
      return http.Response(jsonEncode([rideJson(44, 'assigned')]), 200);
    }));
    addTearDown(provider.dispose);
    final load = provider.loadMyRides();
    provider.clearForLogout();
    gate.complete();
    await load;
    expect(provider.myRides, isEmpty);
    expect(provider.currentRideId, isNull);
  });

  test('a status poll never writes a stale ride onto the rebooked one', () async {
    final gate = Completer<void>();
    final client = clientReturning((request) async {
      if (request.url.path == '/rides/44') {
        await gate.future;
        return http.Response(jsonEncode(rideJson(44, 'completed')), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('', 404);
    });
    final provider = RideProvider(api: client);
    provider.debugSetRides(
      [RideRequestRecord.fromJson(rideJson(44, 'arriving'))],
      currentRideId: 44,
    );

    final poll = provider.debugPollStatusOnce();
    // Dismiss + rebook while the old ride's poll is still in flight.
    provider.debugSetRides(
      [RideRequestRecord.fromJson(rideJson(55, 'arriving'))],
      currentRideId: 55,
    );
    gate.complete();
    await poll;

    expect(provider.currentRideId, 55);
    expect(provider.activeRideRecord?.status, 'arriving');
    expect(provider.stage, isNot(BookingStage.completed));
  });

  test('reset clears the confirmed pickup so the next account starts clean', () {
    final provider = RideProvider(
      api: clientReturning((_) async => http.Response('', 404)),
    );
    provider.setPickup(point: const GeoPoint(12.9716, 77.5946), label: 'Home');
    expect(provider.pickupConfirmed, isTrue);

    provider.reset();

    expect(provider.pickupPoint, isNull);
    expect(provider.pickupLabel, 'Current location');
    expect(provider.pickupConfirmed, isFalse);
  });
}
