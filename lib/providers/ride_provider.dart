import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/assigned_vehicle.dart';
import '../models/carpool_stage.dart';
import '../models/ride_option.dart';
import '../models/ride_request_record.dart';
import '../models/ride_stage.dart';
import '../models/shared_route.dart';
import '../models/vehicle_animation.dart';
import '../services/api_client.dart';
import '../services/carpool_service.dart';
import '../services/geocoding_service.dart';
import '../services/map_tiles.dart';
import '../services/razorpay_service.dart';
import '../services/ride_vehicle_animation.dart';
import '../services/routing_service.dart';

enum BookingStage { matching, found, arriving, completed, cancelled }

/// Payment state machine for the active ride's fare (website's
/// RazorpayPayment phases: idle → creating → paying → verifying → paid |
/// pending | reconciliationRequired | failed). Success comes only from the
/// backend's verification response or its persisted payment status.
enum PaymentPhase {
  idle,
  creating,
  paying,
  verifying,
  paid,
  pending,
  reconciliationRequired,
  failed,
}

/// A checkout started from the app.
class PaymentFlowException implements Exception {
  PaymentFlowException(this.message);
  final String message;
}

class RideProvider extends ChangeNotifier {
  RideProvider({
    ApiClient? api,
    CarpoolService? carpool,
    Future<bool> Function(Map<String, dynamic>)? checkout,
  }) : _api = api ?? ApiClient.instance,
       _carpool = carpool ?? CarpoolService.instance,
       _checkout =
           checkout ?? ((order) => RazorpayService.pay(checkout: order));

  final ApiClient _api;
  final CarpoolService _carpool;
  final Future<bool> Function(Map<String, dynamic>) _checkout;

  String? _destination;
  GeoPoint? _destinationPoint;
  bool _isResolvingDestination = false;
  RideOption? _selectedOption;

  // ── Pickup (site: pickup field + GPS + "Choose on map") ──────────────────
  // The website never books from a fabricated pickup: the user either picks a
  // suggestion, uses GPS, or taps the map. Map centering is not consent.
  GeoPoint? _pickupPoint;
  String _pickupLabel = 'Current location';
  bool _pickupConfirmed = false;

  /// Site's "Use live traffic for route and ETA" switch.
  bool _trafficEnabled = false;

  /// Whether this booking may be pooled with other riders (carpool) or is a
  /// private ride for this passenger alone. Sent as `is_shared` on the request.
  bool _isShared = true;

  /// Road route for the currently selected pickup → destination pair.
  RouteEstimate? _routeEstimate;
  bool _isLoadingRoute = false;
  String _routeKey = '';

  /// Ride whose pickup → destination geometry has already been requested for an
  /// active ride, so the status poll does not re-request it on every tick.
  String? _activeRideRouteKey;
  BookingStage _stage = BookingStage.matching;
  bool _isBooking = false;
  int _session = 0;
  String? _bookingSignature;
  String? _bookingId;
  bool _isLoadingRides = false;
  String? _error;
  final List<RideRequestRecord> _myRides = [];

  // Vehicle assignment (F2/F3) — the ride just booked, and whichever real
  // vehicle the backend's route optimizer eventually assigns to it.
  int? _currentRideId;
  AssignedVehicle? _assignedVehicle;
  Timer? _vehiclePollTimer;
  int _vehiclePollAttempts = 0;
  bool _vehicleAssignmentTimedOut = false;
  bool _isFetchingVehicle = false;
  int _trackingRevision = 0;
  int _statusRevision = 0;
  WebSocketChannel? _trackingChannel;
  StreamSubscription? _trackingSubscription;
  int _trackingReconnectAttempts = 0;
  Timer? _trackingReconnectTimer;
  Timer? _vehicleFallbackTimer;
  bool _disposed = false;

  // ── Fare payment (website's RazorpayPayment on the active-ride card) ────
  PaymentPhase _paymentPhase = PaymentPhase.idle;
  String? _paymentError;
  int _paymentRevision = 0;
  bool _paymentOperationInFlight = false;
  int? _paymentTargetRideId;
  RideRequestRecord? _explicitPaymentRide;
  PaymentPhase get paymentPhase => _paymentPhase;
  String? get paymentError => _paymentError;
  int? get paymentTargetRideId => _paymentTargetRideId ?? _currentRideId;
  RideRequestRecord? get paymentTargetRide {
    final targetId = paymentTargetRideId;
    if (targetId == null) return null;
    for (final ride in _myRides) {
      if (ride.id == targetId) return ride;
    }
    return _explicitPaymentRide?.id == targetId ? _explicitPaymentRide : null;
  }
  bool get isPaying =>
      _paymentOperationInFlight ||
      _paymentPhase == PaymentPhase.creating ||
      _paymentPhase == PaymentPhase.paying ||
      _paymentPhase == PaymentPhase.verifying;

  bool get paymentNeedsStatusCheck =>
      _paymentPhase == PaymentPhase.pending ||
      _paymentPhase == PaymentPhase.reconciliationRequired;

  String? fareUnavailableReasonFor(RideRequestRecord? ride) {
    if (ride == null) return 'No booking is selected.';
    if (ride.status == 'cancelled') return 'Cancelled rides cannot be paid.';
    if (ride.status != 'completed') {
      return 'Fare payment unlocks once the ride is completed.';
    }
    if (ride.rideOptionId?.trim().isNotEmpty != true) {
      return 'This booking has no stored fare option. Contact support before paying.';
    }
    return null;
  }

  String? get fareUnavailableReason =>
      fareUnavailableReasonFor(paymentTargetRide ?? activeRideRecord);

  bool get canResumePayment =>
      _paymentPhase == PaymentPhase.pending &&
      !isPaying &&
      fareUnavailableReason == null;

  String get paymentActionLabel => switch (_paymentPhase) {
    PaymentPhase.paid => 'Fare paid — thank you',
    PaymentPhase.pending ||
    PaymentPhase.reconciliationRequired => 'Check payment status',
    PaymentPhase.verifying => 'Checking payment status…',
    _ => 'Pay fare · Razorpay',
  };

  bool _paymentContextMatches(int rideId, int revision) =>
      !_disposed && paymentTargetRideId == rideId && _paymentRevision == revision;

  /// Full website checkout flow: create-order → native checkout → verify.
  /// Pending/blocked payments check history instead of reopening checkout.
  /// Resuming is explicit; the server decides whether an order can be reused.
  Future<bool> payActiveRideFare({bool resumePending = false}) async {
    final ride = activeRideRecord;
    if (_currentRideId == null || ride == null) return false;
    if (_paymentTargetRideId != null && _paymentTargetRideId != _currentRideId) {
      _clearPaymentState();
    }
    _paymentTargetRideId = _currentRideId;
    _explicitPaymentRide = ride;
    return _runPaymentForRide(ride, resumePending: resumePending);
  }

  /// Pay or reconcile any completed ride (e.g. from Trips or Payment Hub)
  /// without disturbing the active ride pointer.
  Future<bool> payRideFare(
    RideRequestRecord ride, {
    bool resumePending = false,
  }) async {
    if (isPaying) return false;
    if (paymentTargetRideId != ride.id) {
      _clearPaymentState();
    }
    _paymentTargetRideId = ride.id;
    _explicitPaymentRide = ride;
    return _runPaymentForRide(ride, resumePending: resumePending);
  }

  Future<bool> _runPaymentForRide(
    RideRequestRecord ride, {
    required bool resumePending,
  }) async {
    final rideId = ride.id;
    if (isPaying) return false;
    if (_paymentPhase == PaymentPhase.paid) return true;
    if (paymentNeedsStatusCheck &&
        (!resumePending ||
            _paymentPhase == PaymentPhase.reconciliationRequired)) {
      return checkRidePayment(rideId);
    }
    final unavailable = fareUnavailableReasonFor(ride);
    if (unavailable != null) {
      _paymentPhase = PaymentPhase.failed;
      _paymentError = unavailable;
      notifyListeners();
      return false;
    }
    final revision = _paymentRevision;
    var checkoutOpened = false;

    _paymentOperationInFlight = true;
    _paymentError = null;
    _paymentPhase = PaymentPhase.creating;
    notifyListeners();

    try {
      final checkout = await _api.postJson(
        '/payments/create-order',
        body: <String, dynamic>{
          'ride_request_id': rideId,
          'ride_option_id': ride.rideOptionId,
          'ride_option_name': ride.rideOptionName ?? 'ride fare',
        },
      );
      if (checkout is! Map<String, dynamic>) {
        throw PaymentFlowException('Unexpected payment response from server.');
      }

      if (!_paymentContextMatches(rideId, revision)) return false;
      _paymentPhase = PaymentPhase.paying;
      notifyListeners();

      // Opens native Checkout; completes only after /payments/verify.
      checkoutOpened = true;
      final verified = await _checkout(checkout);
      if (!_paymentContextMatches(rideId, revision)) return false;

      _paymentPhase = verified ? PaymentPhase.paid : PaymentPhase.pending;
      if (!verified) {
        _paymentError =
            'Payment verification is pending. Check its status '
            'before resuming the existing checkout.';
        return await _tryReconcilePayment(rideId, revision);
      }
      return verified;
    } on ApiException catch (error) {
      if (!_paymentContextMatches(rideId, revision)) return false;
      _paymentPhase = error.statusCode == 409
          ? PaymentPhase.reconciliationRequired
          : (checkoutOpened || error.statusCode == 0 || error.statusCode >= 500)
          ? PaymentPhase.pending
          : PaymentPhase.failed;
      _paymentError = error.message;
      if (paymentNeedsStatusCheck) {
        return await _tryReconcilePayment(rideId, revision);
      }
      return false;
    } on PaymentFlowException catch (error) {
      if (!_paymentContextMatches(rideId, revision)) return false;
      _paymentPhase = PaymentPhase.pending;
      _paymentError = error.message;
      return await _tryReconcilePayment(rideId, revision);
    } catch (_) {
      if (!_paymentContextMatches(rideId, revision)) return false;
      _paymentPhase = PaymentPhase.pending;
      _paymentError =
          'Payment status is uncertain. Check its status before retrying.';
      return await _tryReconcilePayment(rideId, revision);
    } finally {
      if (_paymentContextMatches(rideId, revision)) {
        _paymentOperationInFlight = false;
        notifyListeners();
      }
    }
  }

  Future<bool> _tryReconcilePayment(int rideId, int revision) async {
    try {
      return await _readPaymentStatus(rideId, revision);
    } catch (_) {
      // A failed status read is not proof of financial failure.
      return false;
    }
  }

  /// Reconcile with persisted server records, including delayed webhook updates.
  Future<bool> checkActiveRidePayment() async {
    final rideId = paymentTargetRideId;
    if (rideId == null) return false;
    return checkRidePayment(rideId);
  }

  Future<bool> checkRidePayment(int rideId) async {
    if (isPaying) return false;
    if (paymentTargetRideId != rideId) {
      _clearPaymentState();
      _paymentTargetRideId = rideId;
    }
    final revision = _paymentRevision;
    final previous = _paymentPhase;
    _paymentOperationInFlight = true;
    _paymentPhase = PaymentPhase.verifying;
    notifyListeners();
    try {
      return await _readPaymentStatus(
        rideId,
        revision,
        blocked: previous == PaymentPhase.reconciliationRequired,
      );
    } catch (_) {
      if (_paymentContextMatches(rideId, revision)) {
        _paymentPhase = previous == PaymentPhase.reconciliationRequired
            ? previous
            : PaymentPhase.pending;
        _paymentError ??=
            'Could not check payment status. Try the status check again.';
      }
      return false;
    } finally {
      if (_paymentContextMatches(rideId, revision)) {
        _paymentOperationInFlight = false;
        notifyListeners();
      }
    }
  }

  Future<bool> _readPaymentStatus(
    int rideId,
    int revision, {
    bool? blocked,
  }) async {
    final keepBlocked =
        blocked ?? (_paymentPhase == PaymentPhase.reconciliationRequired);
    final response = await _api.getJson(
      '/payments/mine',
      queryParameters: {'ride_request_id': rideId},
    );
    if (!_paymentContextMatches(rideId, revision)) return false;
    if (response is! List) {
      throw PaymentFlowException('Invalid payment history');
    }
    final records =
        response
            .whereType<Map<String, dynamic>>()
            .where((row) => int.tryParse('${row['ride_request_id']}') == rideId)
            .toList()
          ..sort(
            (a, b) => (int.tryParse('${b['id']}') ?? 0).compareTo(
              int.tryParse('${a['id']}') ?? 0,
            ),
          );
    final status = records.isEmpty ? null : records.first['status']?.toString();
    if (status == 'paid') {
      _paymentPhase = PaymentPhase.paid;
      _paymentError = null;
      return true;
    }
    if (status == 'refunded') {
      _paymentPhase = PaymentPhase.reconciliationRequired;
      _paymentError =
          'This payment was refunded. Contact support before paying again.';
    } else if (keepBlocked) {
      _paymentPhase = PaymentPhase.reconciliationRequired;
    } else if (status == 'failed') {
      _paymentPhase = PaymentPhase.failed;
      _paymentError = 'The payment attempt failed. You can retry checkout.';
    } else {
      _paymentPhase = PaymentPhase.pending;
      _paymentError =
          'Payment is not yet confirmed. Check its status or '
          'explicitly resume the existing checkout. Contact support if you were charged.';
    }
    return false;
  }

  void _clearPaymentState() {
    _paymentRevision++;
    _paymentOperationInFlight = false;
    _paymentTargetRideId = null;
    _explicitPaymentRide = null;
    _paymentPhase = PaymentPhase.idle;
    _paymentError = null;
  }

  void resetPaymentState() {
    _clearPaymentState();
    notifyListeners();
  }

  Timer? _statusPollTimer;
  bool _isPollingStatus = false;
  String? _lastPolledBackendStatus;

  // ── Pooled (shared) route ───────────────────────────────────────────────
  // `GET /rides/{id}/route` resolves the ride's place on an optimized shared
  // route. It is only there for rides that went through the pooling pipeline,
  // and it can appear a few seconds after booking (clustering runs first), so
  // this is retried on the status tick — not on a timer of its own.
  String? _sharedRouteRideKey;
  SharedRoute? _sharedRoute;
  String? _liveGpsRouteId;
  RouteDisplayMode _routeDisplay = RouteDisplayMode.single;
  bool _isFetchingSharedRoute = false;
  int _sharedRouteAttempts = 0;
  static const int _maxSharedRouteAttempts = 30;

  /// True while the passenger's "I'm at the pickup stop" call is in flight.
  bool _isConfirmingPickup = false;

  /// Walking geometry from the rider's original pickup to the assigned carpool
  /// stop. The backend exposes only a distance, so this is fetched from the
  /// router and is empty until known.
  List<GeoPoint> _pickupWalkRoute = const [];

  // Backend has no automatic job that actually runs route optimization /
  // vehicle assignment for a ride — only a timer-driven status simulation.
  // So a real vehicle may never show up. Stop polling after this many
  // attempts (~2 min at 4s/poll) rather than polling forever.
  static const int _maxVehiclePollAttempts = 30;

  // Bounded reconnect for the tracking socket (no connection storms).
  static const int _maxTrackingReconnectAttempts = 5;

  // Cadence for the REST position poll that takes over once the socket's
  // reconnect budget is gone.
  static const Duration _vehicleFallbackInterval = Duration(seconds: 10);

  // Status polling cadence while a ride is non-terminal.
  static const Duration _statusPollInterval = Duration(seconds: 5);

  String? get destination => _destination;
  GeoPoint? get destinationPoint => _destinationPoint;
  bool get isResolvingDestination => _isResolvingDestination;
  RideOption? get selectedOption => _selectedOption;
  GeoPoint? get pickupPoint => _pickupPoint;
  String get pickupLabel => _pickupLabel;
  bool get pickupConfirmed => _pickupConfirmed;
  bool get trafficEnabled => _trafficEnabled;
  bool get isShared => _isShared;
  RouteEstimate? get routeEstimate => _routeEstimate;
  bool get isLoadingRoute => _isLoadingRoute;

  /// The ride just booked, as the backend reports it (authoritative).
  RideRequestRecord? get activeRideRecord {
    final id = _currentRideId;
    if (id == null) return null;
    for (final ride in _myRides) {
      if (ride.id == id) return ride;
    }
    return null;
  }

  /// True while a booked ride has not reached a terminal state.
  bool get hasActiveRide => _currentRideId != null && !isRideTerminal;
  BookingStage get stage => _stage;
  bool get isBooking => _isBooking;
  bool get isLoadingRides => _isLoadingRides;
  String? get error => _error;
  List<RideRequestRecord> get myRides => List.unmodifiable(_myRides);
  AssignedVehicle? get assignedVehicle => _assignedVehicle;
  bool get vehicleAssignmentTimedOut => _vehicleAssignmentTimedOut;
  int? get currentRideId => _currentRideId;

  /// The pooled route this ride shares with other passengers, or null when the
  /// ride is not on an optimized shared route.
  SharedRoute? get sharedRoute => isRideTerminal ? null : _sharedRoute;

  /// True when there is more than one leg to draw — the only case where the
  /// single-line/segments toggle is offered.
  bool get routeNeedsReoptimization =>
      sharedRoute?.needsReoptimization ?? false;
  bool get hasSegmentedRoute =>
      !routeNeedsReoptimization && (sharedRoute?.isMultiStop ?? false);

  RouteDisplayMode get routeDisplay => _routeDisplay;

  /// Switches the map between the rider's own line and the pooled route's legs.
  void toggleRouteDisplay() {
    if (!hasSegmentedRoute) return;
    _routeDisplay = _routeDisplay == RouteDisplayMode.single
        ? RouteDisplayMode.segments
        : RouteDisplayMode.single;
    notifyListeners();
  }

  void _resetSharedRoute() {
    _liveGpsRouteId = null;
    _sharedRouteRideKey = null;
    _sharedRoute = null;
    _pickupWalkRoute = const [];
    _routeDisplay = RouteDisplayMode.single;
    _isFetchingSharedRoute = false;
    _sharedRouteAttempts = 0;
  }

  /// Resolves the pooled route for the active ride. Runs on the existing
  /// status tick: the ride has to be pooled first, which the backend only does
  /// after clustering, so a miss is retried for a bounded number of ticks.
  Future<void> _ensureSharedRoute({bool refresh = false}) async {
    final revision = _trackingRevision;
    final rideId = _currentRideId;
    final ride = activeRideRecord;
    if (rideId == null || ride == null) return;
    if (isRideTerminal) return;
    final key = '$rideId';
    if (!refresh && _sharedRouteRideKey == key && _sharedRoute != null) return;
    if (_sharedRoute == null &&
        _sharedRouteAttempts >= _maxSharedRouteAttempts) {
      return;
    }
    // Nothing has pooled this ride yet — the common single-passenger case.
    if (ride.virtualStopId == null) return;
    if (_isFetchingSharedRoute || _disposed) return;

    _isFetchingSharedRoute = true;
    _sharedRouteAttempts++;
    try {
      final json = await _api.getJson('/rides/$rideId/route');
      if (_disposed || revision != _trackingRevision || _currentRideId != rideId) return;
      final route = json is Map<String, dynamic>
          ? SharedRoute.fromJson(json)
          : null;
      _sharedRouteRideKey = key;
      if (route == null) {
        // The endpoint answered: this ride has no shared route. Keep the
        // rider's own line (and let a later re-route be picked up on the
        // next pooling attempt).
        _sharedRoute = null;
        _pickupWalkRoute = const [];
      } else {
        final routeChanged = _sharedRoute?.routeId != route.routeId ||
            _sharedRoute?.revision != route.revision;
        if (routeChanged) _pickupWalkRoute = const [];
        if (route.vehicleId > 0 && _assignedVehicle?.id != route.vehicleId) {
          _assignedVehicle = null;
        }
        _sharedRoute = route;
        _sharedRouteAttempts = 0;
        if (routeChanged || !route.isMultiStop || route.needsReoptimization) {
          _routeDisplay = RouteDisplayMode.single;
        }
      }
      unawaited(_ensurePickupWalkRoute());
      notifyListeners();
    } on ApiException catch (e) {
      if (revision != _trackingRevision) return;
      // 404 also covers a backend that predates this endpoint; 403/404 mean
      // there is nothing more to ask for on this ride.
      if (e.statusCode == 404 || e.statusCode == 403) {
        _sharedRouteRideKey = key;
        _sharedRouteAttempts = _maxSharedRouteAttempts;
      }
    } catch (_) {
      // Transient failure: the next status tick retries.
    } finally {
      if (revision == _trackingRevision) _isFetchingSharedRoute = false;
    }
  }

  /// The passenger's fine carpool stage for the active ride, or null when the
  /// ride is private / there is no active ride. Backend-authoritative: prefers
  /// the ride's `carpool_status`, falling back to the coarse status plus the
  /// pooled route only for older records.
  CarpoolStage? get carpoolStage {
    final ride = activeRideRecord;
    if (ride == null || !ride.isShared) return null;
    return CarpoolStage.fromRide(
      status: ride.status,
      carpoolStatus: ride.carpoolStatus,
      route: _sharedRoute,
    );
  }

  /// True when the passenger may confirm they reached the pickup stop — the
  /// driver is at (or approaching) it.
  bool get canConfirmPickupStop => carpoolStage?.canConfirmPickupStop ?? false;

  bool get isConfirmingPickupStop => _isConfirmingPickup;

  /// The stop this passenger walks to, from the pooled route.
  RouteStop? get myPickupStop => sharedRoute?.myPickupStop;

  /// Walk distance to that stop, as the backend measured it.
  double? get pickupWalkMeters => sharedRoute?.myPickupStop?.walkMeters;

  /// Walking geometry from the rider's original pickup to the assigned stop,
  /// or empty until resolved.
  List<GeoPoint> get pickupWalkRoute => List.unmodifiable(_pickupWalkRoute);

  /// Resolves the walking route to the assigned pickup stop (best effort — the
  /// backend owns only the distance, so this is the app's own road geometry).
  Future<void> _ensurePickupWalkRoute() async {
    final ride = activeRideRecord;
    final stop = _sharedRoute?.myPickupStop;
    if (ride == null || stop == null) return;
    final estimate = await RoutingService.route(
      from: GeoPoint(ride.pickupLat, ride.pickupLng),
      to: stop.point,
      client: _api,
    );
    if (_disposed || _currentRideId != ride.id || _sharedRoute?.myPickupStop != stop) return;
    if (estimate != null && estimate.geometry.length >= 2) {
      _pickupWalkRoute = estimate.geometry;
      notifyListeners();
    }
  }

  /// Passenger confirms arrival at the assigned pickup stop, then re-reads the
  /// authoritative ride so the stage advances from the server.
  Future<bool> confirmAtPickupStop() async {
    final rideId = _currentRideId;
    final session = _session;
    bool current() => !_disposed && _session == session && _currentRideId == rideId;
    if (rideId == null || _isConfirmingPickup) return false;
    _isConfirmingPickup = true;
    _error = null;
    notifyListeners();
    try {
      await _carpool.confirmAtPickupStop(rideId);
      if (!current()) return false;
      await refreshActiveRide();
      return current();
    } catch (error) {
      if (!current()) return false;
      _error = _messageForException(error);
      return false;
    } finally {
      if (current()) {
        _isConfirmingPickup = false;
        notifyListeners();
      }
    }
  }

  /// Re-reads the active ride (and its pooled route) from the backend.
  ///
  /// Carpool notifications — driver accepted, a co-passenger boarded, the run
  /// completed — do not all change the coarse status, so the panel must refresh
  /// from the server rather than infer the new stage. Best effort: a failure
  /// leaves the status poll to recover.
  Future<void> refreshActiveRide() async {
    _sharedRouteAttempts = 0;
    await _pollStatusOnce(force: true);
  }

  /// The vehicle the map should draw, or null when none should be shown: none
  /// assigned yet, or the ride is over.
  ///
  /// A finished ride must stop feeding the map its last-known vehicle record —
  /// the backend never clears it, and the animation has already left the car at
  /// the destination, so redrawing that stale coordinate would drag it back.
  AssignedVehicle? get trackableVehicle =>
      isRideTerminal || _poolMotion != null ? null : _assignedVehicle;

  // A REST snapshot can contain coordinates from the previous trip. The
  // server stops providing motion as soon as this run gets GPS. A socket
  // update takes precedence immediately, even before the next route poll.
  VehicleAnimation? get _poolMotion {
    final route = sharedRoute;
    if (route == null || !route.driverAccepted || route.routeStatus != 'solved' ||
        _liveGpsRouteId == route.routeId ||
        (_assignedVehicle != null && _assignedVehicle!.id != route.vehicleId)) {
      return null;
    }
    return route.carpoolMotion;
  }

  /// The moving-vehicle animation for the active ride, derived from the ride
  /// status by [RideVehicleAnimation]. Null when no vehicle should be drawn —
  /// nothing assigned yet, or the ride has finished.
  ///
  /// The backend status stays the single source of truth: this only projects it
  /// onto the map, so there is no second state machine to keep in step.
  VehicleAnimation? get vehicleAnimation {
    if (routeNeedsReoptimization || isRideTerminal) return null;
    final ride = activeRideRecord;
    if (ride == null) return null;
    if (ride.isShared && (ride.virtualStopId != null || ride.carpoolStatus != null)) {
      return _poolMotion;
    }
    return RideVehicleAnimation.forRide(
      status: ride.status,
      pickup: GeoPoint(ride.pickupLat, ride.pickupLng),
      destination: GeoPoint(ride.destLat, ride.destLng),
      routeGeometry: _routeEstimate?.geometry ?? const <GeoPoint>[],
      vehicle: _assignedVehicle,
    );
  }

  /// True while the trip itself is under way (pickup → drop-off). This is the
  /// one stage whose camera follows the vehicle, matching the site's
  /// `followCamera`.
  bool get isInTransit => activeRideRecord?.status == 'in_progress' &&
      (carpoolStage == null || carpoolStage == CarpoolStage.inTransit);

  /// Terminal states stop vehicle polling/tracking; UI can show receipt.
  bool get isRideTerminal =>
      _stage == BookingStage.completed || _stage == BookingStage.cancelled;

  void setDestination(String d) {
    // Text only — coordinates are resolved by the backend geocoder in
    // confirmBooking() (the backend rejects non-India coordinates with 422).
    if (d != _destination) _destinationPoint = null;
    _destination = d;
    _error = null;
    _resetRoute();
    notifyListeners();
  }

  /// Adopt a geocoder suggestion for the destination (site `chooseSuggestion`).
  void setDestinationPoint(PlaceSuggestion place) {
    _destination = place.label;
    _destinationPoint = GeoPoint(place.lat, place.lng);
    _error = null;
    refreshRoute();
    notifyListeners();
  }

  /// Adopt a pickup: GPS fix, geocoder suggestion, or a point tapped on the
  /// map (already snapped to a road by the backend).
  void setPickup({required GeoPoint point, required String label}) {
    _pickupPoint = point;
    _pickupLabel = label.trim().isEmpty ? 'Current location' : label.trim();
    _pickupConfirmed = true;
    _error = null;
    refreshRoute();
    notifyListeners();
  }

  /// Clears the pickup back to the backend's service default (site: typing in
  /// the pickup field invalidates the confirmed point).
  void clearPickup() {
    _pickupPoint = null;
    _pickupLabel = 'Current location';
    _pickupConfirmed = false;
    _resetRoute();
    notifyListeners();
  }

  void setTrafficEnabled(bool value) {
    if (_trafficEnabled == value) return;
    _trafficEnabled = value;
    refreshRoute();
    notifyListeners();
  }

  /// Normal (private) vs Carpool (shared). A booking-form choice, read when the
  /// ride is created — unlike traffic it does not change the route preview.
  void setIsShared(bool value) {
    if (_isShared == value) return;
    _isShared = value;
    notifyListeners();
  }

  /// Pickup suggestions biased to the confirmed pickup when we have one
  /// (site: `geocodeApi.suggest(query, pickupPoint)`), otherwise to the
  /// default service point.
  Future<List<PlaceSuggestion>> suggestPlaces(String query) async {
    final bias = _pickupPoint ?? GeocodingService.defaultPickup;
    try {
      return await GeocodingService.suggest(query, bias: bias);
    } on ApiException {
      return const [];
    }
  }

  /// Resolves free text to one place (site: Enter / search button).
  Future<PlaceSuggestion?> searchPlace(String query) async {
    try {
      return await GeocodingService.resolve(query);
    } on ApiException {
      return null;
    }
  }

  // ── Route estimate (site: "Route estimate · 4.2 km · 12 min") ──────────

  /// Fetches the road route for the current pickup → destination pair.
  /// Best-effort: a failed lookup just means no ETA row, never an error
  /// state — the backend stays the authority on whether a ride is bookable.
  Future<void> refreshRoute() async {
    final session = _session;
    final destination = _destinationPoint;
    final pickup = _pickupPoint;
    if (destination == null || pickup == null || !_pickupConfirmed) {
      _resetRoute();
      return;
    }
    final key =
        '${pickup.lat},${pickup.lng}:${destination.lat},${destination.lng}:$_trafficEnabled';
    if (key == _routeKey && _routeEstimate != null) return;
    _routeKey = key;
    _isLoadingRoute = true;
    notifyListeners();
    final estimate = await RoutingService.route(
      from: pickup,
      to: destination,
      traffic: _trafficEnabled,
      client: _api,
    );
    // Ignore a stale response (the user changed something while we waited).
    if (_disposed || session != _session || key != _routeKey) return;
    _routeEstimate = estimate;
    _isLoadingRoute = false;
    notifyListeners();
  }

  void _resetRoute() {
    _routeEstimate = null;
    _routeKey = '';
    _isLoadingRoute = false;
  }

  /// Loads the pickup → destination geometry for an active ride whose
  /// booking-time estimate is gone — the provider outlives a single booking and
  /// a restored ride never ran through `confirmBooking`. The site does the same
  /// for its active ride; without it the in-transit animation would degrade to a
  /// straight line. Uses the ride record's own coordinates, so it is independent
  /// of whatever pickup/destination the booking form currently holds.
  Future<void> ensureActiveRideRoute() async {
    final session = _session;
    final ride = activeRideRecord;
    if (ride == null || _routeEstimate != null) return;

    final key = 'ride:${ride.id}';
    if (key == _activeRideRouteKey) return;
    _activeRideRouteKey = key;

    final estimate = await RoutingService.route(
      from: GeoPoint(ride.pickupLat, ride.pickupLng),
      to: GeoPoint(ride.destLat, ride.destLng),
      traffic: _trafficEnabled,
      client: _api,
    );
    if (_disposed ||
        session != _session ||
        _currentRideId != ride.id ||
        estimate == null ||
        _routeEstimate != null) {
      return;
    }
    _routeEstimate = estimate;
    notifyListeners();
  }

  void selectOption(RideOption r) {
    _selectedOption = r;
    _error = null;
    notifyListeners();
  }

  String _messageForException(Object error) {
    if (error is ApiException) return error.message;
    return 'Something went wrong. Please try again.';
  }

  static int? _parseRideId(dynamic raw) {
    if (raw is int) return raw;
    if (raw == null) return null;
    return int.tryParse(raw.toString());
  }

  static double? _parseCoord(dynamic raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw);
    return null;
  }

  /// Applies one ride-status transition from the backend (WebSocket
  /// notification payload). [rideId] identifies which ride changed — the
  /// backend sends one notification per status change for ANY of the user's
  /// rides, so an event for another (e.g. older) ride must not leak into the
  /// active one. The ride record the UI reads is updated too, so every
  /// screen re-renders from the same authoritative status immediately —
  /// not just after the next poll (website parity: the site's 4 s poll sets
  /// `activeRide` directly).
  void handleRideStatusUpdate(String newStatus, int? rideId) {
    final tracked = _currentRideId;
    if (rideId != null && tracked != null && rideId != tracked) {
      return; // Another ride's transition — the active ride is unaffected.
    }
    if (activeRideRecord?.isShared == false &&
        _isOlderStatus(newStatus, activeRideRecord?.status)) {
      return;
    }
    final stage = _stageForStatus(newStatus);
    if (stage == null) return;
    _stage = stage;
    if (isRideTerminal) _clearAssignment();
    _lastPolledBackendStatus = newStatus;
    _applyStatusToRideRecord(newStatus);
    // Keep the poll running while a ride is active: the WS is a hint, the
    // poll is the recovery path (e.g. socket dropped mid-ride).
    if (_currentRideId != null && !isRideTerminal) {
      _startStatusPolling();
    } else {
      _stopStatusPolling();
    }
    notifyListeners();
  }

  /// Rewrites the active ride's status in [_myRides] so the UI (which reads
  /// [activeRideRecord]) reflects the transition without a network round-trip.
  @visibleForTesting
  void debugSetRides(List<RideRequestRecord> rides, {int? currentRideId}) {
    _myRides
      ..clear()
      ..addAll(rides);
    if (currentRideId != null) _currentRideId = currentRideId;
  }

  /// Test seam for the post-[loadMyRides] restore step.
  @visibleForTesting
  void restoreFromRidesForTest() => _adoptRestorableRide();

  /// Test seam for the vehicle the backend assigned to the active ride.
  @visibleForTesting
  void debugSetVehicle(AssignedVehicle? vehicle) => _assignedVehicle = vehicle;

  /// Test seam for the pooled route the backend resolved for the active ride.
  @visibleForTesting
  void debugSetSharedRoute(SharedRoute? route) {
    _sharedRoute = route;
    _sharedRouteRideKey = route == null ? null : '$_currentRideId';
    _sharedRouteAttempts = 0;
    if (!hasSegmentedRoute) _routeDisplay = RouteDisplayMode.single;
  }

  void _applyStatusToRideRecord(String newStatus) {
    final id = _currentRideId;
    if (id == null) return;
    final index = _myRides.indexWhere((r) => r.id == id);
    if (index == -1) return;
    if (_myRides[index].status == newStatus) return;
    _myRides[index] = _myRides[index].copyWithStatus(newStatus);
  }

  Future<bool> confirmBooking() async {
    if (_disposed || _isBooking || hasActiveRide) return false;
    final session = _session;
    if (_destination == null || _destination!.trim().isEmpty) {
      _error = 'Please choose a destination first.';
      notifyListeners();
      return false;
    }
    if (_selectedOption == null) {
      _error = 'Please select a ride option first.';
      notifyListeners();
      return false;
    }

    final pickup = _pickupPoint;
    if (pickup == null || !_pickupConfirmed || !pickup.isInIndiaServiceArea) {
      _error = 'Choose a pickup point or use GPS first.';
      notifyListeners();
      return false;
    }
    final pickupLabel = _pickupLabel;
    final destination = _destination!;
    final option = _selectedOption!;
    final shared = _isShared;

    _isBooking = true;
    _currentRideId = null;
    _clearPaymentState();
    _isResolvingDestination = true;
    _error = null;
    _stage = BookingStage.matching;
    _assignedVehicle = null;
    _vehiclePollAttempts = 0;
    _vehicleAssignmentTimedOut = false;
    _isFetchingVehicle = false;
    _resetSharedRoute();
    _stopVehicleTracking();
    notifyListeners();

    try {
      // Resolve the destination text to coordinates through the backend's
      // geocoder (Stadia-backed, India-only). Coordinates must come from the
      // same authority that validates them, otherwise bookings get rejected
      // with 422 outside-India errors.
      var destinationPoint = _destinationPoint;
      if (destinationPoint == null) {
        final resolved = await GeocodingService.resolve(destination);
        if (_disposed || session != _session || destination != _destination) return false;
        if (resolved == null) {
          _error = 'Could not find "${_destination!}". Try a nearby landmark.';
          return false;
        }
        destinationPoint = GeoPoint(resolved.lat, resolved.lng);
        _destinationPoint = destinationPoint;
      }
      if (!destinationPoint.isInIndiaServiceArea) {
        // The backend would 422 this — fail fast with a clear message.
        _error = 'Destination is outside the supported India service area.';
        return false;
      }

      // Site order: resolve the road route first, then create the ride, so
      // the estimate shown in the panel matches the booked trip.
      final route = await RoutingService.route(
        from: pickup,
        to: destinationPoint,
        traffic: _trafficEnabled,
        client: _api,
      );
      if (_disposed || session != _session || hasActiveRide) return false;
      if (_pickupPoint != pickup || _destinationPoint != destinationPoint ||
          _selectedOption != option || shared != _isShared) {
        _error = 'Trip details changed. Please check them and request again.';
        return false;
      }
      if (route != null) _routeEstimate = route;

      final payload = {
        'pickup_lat': pickup.lat,
        'pickup_lng': pickup.lng,
        'dest_lat': destinationPoint.lat,
        'dest_lng': destinationPoint.lng,
        'ride_option_id': option.id,
        'ride_option_name': option.name,
        'ride_option_price': option.priceRange,
        'is_shared': shared,
        'pickup_label': pickupLabel,
        'destination_label': destination,
      };
      final signature = jsonEncode(payload);
      if (_bookingId == null || _bookingSignature != signature) {
        final random = Random.secure();
        _bookingId = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
        _bookingSignature = signature;
      }
      final response = await _api.postJson(
        '/rides/request',
        body: {...payload, 'booking_id': _bookingId},
      );
      if (_disposed || session != _session) return false;
      final created = response as Map<String, dynamic>?;
      _currentRideId = _parseRideId(created?['id']);
      if (_currentRideId == null) {
        _error = 'Booking created but no ride id was returned.';
        notifyListeners();
        return false;
      }
      _bookingId = _bookingSignature = null;
      if (created != null) {
        try {
          final immediate = RideRequestRecord.fromJson(created);
          _myRides.removeWhere((r) => r.id == immediate.id);
          _myRides.insert(0, immediate);
        } on FormatException {
          // loadMyRides below will sync the authoritative record.
        }
      }
      _startVehiclePolling();
      _startStatusPolling();
      await loadMyRides(silent: true);
      return !_disposed && session == _session;
    } catch (error) {
      if (_disposed || session != _session) return false;
      _error = _messageForException(error);
      notifyListeners();
      return false;
    } finally {
      if (!_disposed && session == _session) {
        _isBooking = false;
        _isResolvingDestination = false;
        notifyListeners();
      }
    }
  }

  /// Cancels the ride just booked (site `handleCancel` → DELETE /rides/{id}).
  /// Only the backend decides whether a ride is still cancellable.
  Future<bool> cancelActiveRide() async {
    final rideId = _currentRideId;
    final session = _session;
    if (rideId == null) return false;
    try {
      await _api.deleteJson('/rides/$rideId');
      if (_disposed || session != _session || _currentRideId != rideId) return false;
      _stage = BookingStage.cancelled;
      _applyStatusToRideRecord('cancelled');
      _clearAssignment();
      _stopStatusPolling();
      notifyListeners();
      await loadMyRides(silent: true);
      return !_disposed && session == _session;
    } catch (error) {
      if (_disposed || session != _session || _currentRideId != rideId) return false;
      _error = _messageForException(error);
      notifyListeners();
      return false;
    }
  }

  Future<void> loadMyRides({bool silent = false}) async {
    final session = _session;
    if (!silent) {
      _isLoadingRides = true;
      _error = null;
      notifyListeners();
    }

    try {
      final response = await _api.getJson('/rides/my-rides');
      if (_disposed || session != _session) return;
      final raw = response as List<dynamic>? ?? const [];
      final items = <RideRequestRecord>[];
      for (final entry in raw) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          items.add(RideRequestRecord.fromJson(entry));
        } on FormatException {
          // Skip malformed records instead of failing the whole list.
          continue;
        }
      }
      _myRides
        ..clear()
        ..addAll(items);
      // Website parity: the site restores any in-flight ride on load. If a
      // non-terminal ride exists but isn't the tracked one (fresh app start,
      // or the tracked ride went terminal), adopt the newest non-terminal
      // one and resume its pollers so status updates keep flowing.
      _adoptRestorableRide();
      // Silent loads still change data — listeners (Trips badge/history)
      // must rebuild, just without the loading spinner.
      notifyListeners();
    } catch (error) {
      if (!silent && !_disposed && session == _session) {
        _error = _messageForException(error);
        notifyListeners();
      }
    } finally {
      if (!silent && !_disposed && session == _session) {
        _isLoadingRides = false;
        notifyListeners();
      }
    }
  }

  /// Website parity: `PassengerView` re-activates an in-flight ride from
  /// history. After a fresh app start (nothing tracked yet) the newest
  /// non-terminal ride from the last 24 h is adopted and its pollers resume,
  /// so status updates keep flowing. Older abandoned rides are left alone —
  /// the site likewise never auto-revives stale requests.
  void _adoptRestorableRide() {
    if (_currentRideId != null) return;
    RideRequestRecord? candidate;
    final cutoff = DateTime.now().toUtc().subtract(const Duration(hours: 24));
    for (final ride in _myRides) {
      if (RideStages.isTerminal(ride.status)) continue;
      if (ride.requestTime != null && ride.requestTime!.isBefore(cutoff)) {
        continue;
      }
      if (candidate == null || ride.id > candidate.id) candidate = ride;
    }
    if (candidate == null) return;

    _currentRideId = candidate.id;
    _bookingId = _bookingSignature = null;
    _stage = _stageForStatus(candidate.status) ?? BookingStage.matching;
    _lastPolledBackendStatus = candidate.status;
    _vehiclePollAttempts = 0;
    _vehicleAssignmentTimedOut = false;
    _isFetchingVehicle = false;
    _trackingReconnectAttempts = 0;
    _resetSharedRoute();
    _startStatusPolling();
    _startVehiclePolling();
    unawaited(_ensureSharedRoute());
  }

  void reset() {
    _session++;
    _isLoadingRides = _isBooking = false;
    _bookingId = _bookingSignature = null;
    _activeRideRouteKey = null;
    RazorpayService.reset();
    _clearPaymentState();
    _destination = null;
    _destinationPoint = null;
    _pickupPoint = null;
    _pickupLabel = 'Current location';
    _pickupConfirmed = false;
    _isResolvingDestination = false;
    _selectedOption = null;
    _stage = BookingStage.matching;
    _error = null;
    _currentRideId = null;
    _assignedVehicle = null;
    _vehiclePollAttempts = 0;
    _vehicleAssignmentTimedOut = false;
    _isFetchingVehicle = false;
    _lastPolledBackendStatus = null;
    _isShared = true;
    _resetSharedRoute();
    _isConfirmingPickup = false;
    _resetRoute();
    _stopVehicleTracking();
    _stopStatusPolling();
    notifyListeners();
  }

  /// "Dismiss · Book new ride" (site) — drops the finished ride from the panel
  /// without touching trip history.
  void dismissActiveRide() {
    _clearPaymentState();
    _currentRideId = null;
    _assignedVehicle = null;
    _vehiclePollAttempts = 0;
    _vehicleAssignmentTimedOut = false;
    _isFetchingVehicle = false;
    _lastPolledBackendStatus = null;
    _stage = BookingStage.matching;
    _isShared = true;
    _resetSharedRoute();
    _isConfirmingPickup = false;
    if (_destinationPoint == null) _resetRoute();
    _stopVehicleTracking();
    _stopStatusPolling();
    notifyListeners();
  }

  /// Clears ride-booking state without touching destination history —
  /// used on logout to avoid leaking one account's trip into the next.
  void clearForLogout() {
    _myRides.clear();
    reset();
    RazorpayService.reset();
    MapTiles.reset();
    _paymentPhase = PaymentPhase.idle;
    _paymentError = null;
  }

  // ── Status polling fallback ─────────────────────────────────────────────
  // The backend delivers ride-status changes ONLY as WebSocket notifications.
  // If the notifications socket is disconnected (its reconnect caps at 3
  // attempts), the stage machine would freeze forever on "Finding your
  // driver". This poll re-reads the authoritative status from the backend,
  // and also restarts vehicle polling if a vehicle was assigned in the
  // meantime (routes are optimized by backend jobs at any time).

  void _startStatusPolling() {
    _stopStatusPolling();
    _statusPollTimer = Timer.periodic(
      _statusPollInterval,
      (_) => unawaited(_pollStatusOnce()),
    );
  }

  Future<void> _pollStatusOnce({bool force = false}) async {
    if (_disposed || (_isPollingStatus && !force) || _currentRideId == null) return;
    if (isRideTerminal) {
      _stopStatusPolling();
      return;
    }
    _isPollingStatus = true;
    final revision = ++_statusRevision;
    final rideId = _currentRideId;
    // The in-transit animation follows the road route; make sure we have it
    // (no-op once loaded). Runs on the existing 5 s status tick.
    unawaited(ensureActiveRideRoute());
    try {
      final response = await _api.getJson('/rides/$rideId');
      // A dismiss/rebook may have landed while the request was in flight —
      // never write the old ride's status onto the current one.
      if (_disposed || revision != _statusRevision || _currentRideId != rideId || isRideTerminal) return;
      if (response is Map<String, dynamic>) {
        final backendStatus = (response['status'] ?? '').toString();
        final matching = backendStatus == 'pending' || backendStatus == 'clustered';
        final previous = activeRideRecord;
        if (previous?.isShared == false &&
            _isOlderStatus(backendStatus, previous?.status) &&
            !matching && previous?.assignedVehicleId == response['assigned_vehicle_id']) {
          return;
        }
        final statusChanged = backendStatus != _lastPolledBackendStatus;
        _lastPolledBackendStatus = backendStatus;
        // Fine stages and pickup associations may change without changing the
        // coarse status. Keep the complete authoritative record when supplied.
        final recordIndex = _myRides.indexWhere((ride) => ride.id == rideId);
        if (response.containsKey('pickup_lat')) {
          final record = RideRequestRecord.fromJson(response);
          if (record.id != rideId) return;
          if (recordIndex == -1) {
            _myRides.insert(0, record);
          } else {
            _myRides[recordIndex] = record;
          }
        } else {
          _applyStatusToRideRecord(backendStatus);
        }
        _stage = matching ? BookingStage.matching : _stageForStatus(backendStatus) ?? _stage;
        if (isRideTerminal || matching) {
          // Only a fresh server read can move an assigned ride back to matching.
          _clearAssignment();
          if (isRideTerminal) _stopStatusPolling();
          notifyListeners();
          return;
        }
        final directId = activeRideRecord?.assignedVehicleId;
        if ((directId != null && directId != _assignedVehicle?.id) ||
            previous?.assignedVehicleId != directId ||
            previous?.virtualStopId != activeRideRecord?.virtualStopId) {
          _clearAssignment();
        } else if (force && (_isFetchingVehicle || _isFetchingSharedRoute)) {
          // Invalidate pre-notification reads, even for an unchanged stop.
          _stopVehicleTracking();
          _isFetchingSharedRoute = false;
        }
        if (statusChanged) _vehicleAssignmentTimedOut = false;
        notifyListeners();
        // Even an unchanged status can have a replacement vehicle. This also
        // recovers location when a connected socket stops delivering GPS.
        await Future.wait([
          _fetchAssignedVehicle(),
          _ensureSharedRoute(refresh: true),
        ]);
      }
    } on ApiException catch (e) {
      if (revision != _statusRevision) return;
      if (e.statusCode == 404 || e.statusCode == 403) {
        _clearAssignment();
        _stopStatusPolling();
        notifyListeners();
      }
      // Transient network/5xx: keep polling silently.
    } catch (_) {
      // Ignore one-off failures; the next tick retries.
    } finally {
      if (revision == _statusRevision) _isPollingStatus = false;
    }
  }

  /// Test seam for one authoritative status poll tick.
  @visibleForTesting
  Future<void> debugPollStatusOnce() => _pollStatusOnce();

  static BookingStage? _stageForStatus(String status) {
    switch (status) {
      case 'assigned':
        return BookingStage.found;
      case 'arriving':
      case 'ready_for_pickup':
      case 'in_progress':
        return BookingStage.arriving;
      case 'completed':
        return BookingStage.completed;
      case 'cancelled':
        return BookingStage.cancelled;
      default:
        return null; // pending/clustered keep the matching stage
    }
  }

  static bool _isOlderStatus(String incoming, String? current) {
    const ranks = {
      'pending': 0,
      'clustered': 1,
      'assigned': 2,
      'arriving': 3,
      'ready_for_pickup': 4,
      'in_progress': 5,
      'completed': 6,
      'cancelled': 6,
    };
    if (current == 'completed' || current == 'cancelled') {
      return incoming != current;
    }
    final nextRank = ranks[incoming];
    final currentRank = ranks[current];
    return nextRank != null && currentRank != null && nextRank < currentRank;
  }

  void _stopStatusPolling() {
    _statusRevision++;
    _statusPollTimer?.cancel();
    _statusPollTimer = null;
    _isPollingStatus = false;
  }

  // ── Vehicle assignment (F2) + live position (F3) ─────────────────────────

  /// Polls `GET /rides/{id}/vehicle` every few seconds until a vehicle is
  /// assigned. The backend's automatic dispatch simulation advances ride
  /// *status* on a timer regardless of whether a real vehicle/route was
  /// ever assigned (route optimization is a manual, admin/driver-only
  /// trigger) — so this polling isn't guaranteed to ever resolve. Gives up
  /// after `_maxVehiclePollAttempts` rather than polling forever, and sets
  /// `vehicleAssignmentTimedOut` so the UI can show a clear message instead
  /// of an indefinite "Assigning a vehicle…" spinner state.
  void _startVehiclePolling() {
    _vehiclePollTimer?.cancel();
    _vehiclePollAttempts = 0;
    _vehicleAssignmentTimedOut = false;
    _isFetchingVehicle = false;
    _vehiclePollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      // Guard against overlapping requests when the backend is slow.
      if (_isFetchingVehicle) return;
      await _fetchAssignedVehicle();
    });
    // Fire once immediately rather than waiting for the first tick.
    unawaited(_fetchAssignedVehicle());
  }

  Future<void> _fetchAssignedVehicle() async {
    final revision = _trackingRevision;
    final previous = _assignedVehicle;
    final rideId = _currentRideId;
    if (rideId == null || _isFetchingVehicle) return;
    // The vehicle and route may be published after the assigned status.
    if (isRideTerminal) {
      _vehiclePollTimer?.cancel();
      _vehiclePollTimer = null;
      return;
    }
    _isFetchingVehicle = true;
    try {
      final response = await _api.getJson('/rides/$rideId/vehicle');
      if (_disposed || revision != _trackingRevision || _currentRideId != rideId || isRideTerminal) return;
      if (response is Map<String, dynamic>) {
        final vehicle = AssignedVehicle.fromJson(response);
        if (vehicle.id == -1) {
          // Malformed vehicle payload — keep polling.
          _notePollAttempt();
          return;
        }
        // A socket fix received during this REST read is newer.
        if (vehicle.id != _assignedVehicle?.id || identical(previous, _assignedVehicle)) {
          _assignedVehicle = vehicle;
        }
        _vehicleAssignmentTimedOut = false;
        _vehiclePollAttempts = 0;
        _vehiclePollTimer?.cancel();
        _vehiclePollTimer = null;
        if (_vehicleFallbackTimer == null && _trackingReconnectTimer == null) {
          _connectVehicleTracking();
        }
        notifyListeners();
        return;
      }
      if (response == null && _assignedVehicle != null) {
        _assignedVehicle = null;
        notifyListeners();
      }
      _notePollAttempt();
    } catch (_) {
      if (_disposed || revision != _trackingRevision || _assignedVehicle != null) return;
      // Transient errors (e.g. backend briefly unavailable) — count toward
      // the same cap but don't surface as a user-facing error for a
      // background refresh.
      _notePollAttempt();
    } finally {
      if (revision == _trackingRevision) _isFetchingVehicle = false;
    }
  }

  void _notePollAttempt() {
    _vehiclePollAttempts++;
    if (_vehiclePollAttempts >= _maxVehiclePollAttempts) {
      _vehiclePollTimer?.cancel();
      _vehiclePollTimer = null;
      _vehicleAssignmentTimedOut = true;
      notifyListeners();
    }
  }

  /// Opens `/tracking/ws` and filters the broadcast vehicle snapshot down to
  /// just the one assigned to this ride, updating its live lat/lng.
  void _connectVehicleTracking() {
    if (_trackingChannel != null || _disposed) return;
    final revision = _trackingRevision;
    final vehicle = _assignedVehicle;
    if (vehicle == null) return;

    unawaited(() async {
      final token = await _api.liveToken();
      if (token == null || token.isEmpty) return;
      // Dispose/stop may have landed during the token mint.
      if (_disposed || _trackingChannel != null || revision != _trackingRevision || isRideTerminal) return;
      final wsUrl = _api.baseUrl
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      final uri = Uri.parse(
        '$wsUrl/tracking/ws',
      ).replace(queryParameters: {'token': token});
      _trackingChannel = WebSocketChannel.connect(uri);
      _trackingSubscription = _trackingChannel!.stream.listen(
        (message) {
          if (revision != _trackingRevision) return;
          _trackingReconnectAttempts = 0;
          try {
            final data = jsonDecode(message as String) as Map<String, dynamic>;
            List<dynamic>? vehicles;
            if (data['type'] == 'tracking_snapshot') {
              vehicles = data['vehicles'] as List<dynamic>?;
            } else if (data['type'] == 'vehicle_location_update' &&
                data['vehicle'] is Map<String, dynamic>) {
              vehicles = [data['vehicle']];
            }
            if (vehicles == null) return;
            Map<String, dynamic>? match;
            for (final v in vehicles) {
              if (v is! Map<String, dynamic>) continue;
              if (v['id']?.toString() == _assignedVehicle?.id.toString()) {
                match = v;
                break;
              }
            }
            if (match != null) {
              final current = _assignedVehicle;
              if (current == null) return;
              if (data['type'] == 'vehicle_location_update') {
                _liveGpsRouteId = match['assigned_route_id']?.toString() ??
                    _sharedRoute?.routeId;
              }
              _assignedVehicle = current.copyWithLocation(
                lat: _parseCoord(match['lat']),
                lng: _parseCoord(match['lng']),
                status: match['status']?.toString(),
              );
              notifyListeners();
            }
          } catch (_) {
            // Ignore malformed socket payloads.
          }
        },
        onError: (_) {
          if (revision == _trackingRevision) _scheduleTrackingReconnect();
        },
        onDone: () {
          if (revision != _trackingRevision) return;
          // 4403 = the server revoked tracking access for this account
          // (role or driver status changed). Reconnecting with the same
          // identity cannot succeed — stop the socket loop and let the
          // REST fallback keep the position fresh instead.
          _scheduleTrackingReconnect(
            revoked: _trackingChannel?.closeCode == 4403,
          );
        },
        cancelOnError: false,
      );
    }());
  }

  /// Bounded reconnect for the tracking socket: linear backoff (2s, 4s, 6s,
  /// 8s, 10s), capped at [_maxTrackingReconnectAttempts] so a dead backend
  /// can never cause a connection storm. Stops immediately for terminal
  /// rides or a null token (logged out). A server revocation (close code
  /// 4403) skips the socket entirely and runs the REST fallback instead —
  /// the same identity would just be refused again.
  void _scheduleTrackingReconnect({bool revoked = false}) {
    _teardownTrackingChannel();
    if (revoked) {
      _startVehiclePositionFallback();
      return;
    }
    if (_disposed || isRideTerminal) return;
    if (_trackingReconnectAttempts >= _maxTrackingReconnectAttempts) {
      _startVehiclePositionFallback();
      return;
    }
    _trackingReconnectAttempts++;
    _trackingReconnectTimer?.cancel();
    _trackingReconnectTimer = Timer(
      Duration(seconds: 2 * _trackingReconnectAttempts),
      () {
        if (_disposed || isRideTerminal) return;
        _trackingReconnectTimer = null;
        _connectVehicleTracking();
      },
    );
  }

  /// Takes over vehicle position once the socket's reconnect budget is spent.
  ///
  /// `/tracking/feed` would be the obvious REST prime for the same payload, but
  /// it is driver-only (`backend/routers/tracking.py:206`), so a passenger's
  /// remaining source is the per-ride endpoint the pre-assignment poll uses.
  void _startVehiclePositionFallback() {
    if (_vehicleFallbackTimer != null) return;
    _vehicleFallbackTimer = Timer.periodic(
      _vehicleFallbackInterval,
      (_) => unawaited(_pollVehiclePositionFallback()),
    );
    unawaited(_pollVehiclePositionFallback());
  }

  Future<void> _pollVehiclePositionFallback() async {
    // Stops itself: a socket that recovers owns the position again, and a
    // terminal ride needs no further updates.
    if (_disposed || isRideTerminal || _trackingChannel != null) {
      _vehicleFallbackTimer?.cancel();
      _vehicleFallbackTimer = null;
      return;
    }
    await _fetchAssignedVehicle();
  }

  /// Test seam for the post-exhaustion REST position poll.
  @visibleForTesting
  Future<void> debugPollVehiclePositionFallback() =>
      _pollVehiclePositionFallback();

  /// Closes the socket + subscription without touching reconnect state.
  void _teardownTrackingChannel() {
    _trackingReconnectTimer?.cancel();
    _trackingReconnectTimer = null;
    _trackingSubscription?.cancel();
    _trackingSubscription = null;
    try {
      _trackingChannel?.sink.close();
    } catch (_) {
      // Socket may already be closed.
    }
    _trackingChannel = null;
  }

  void _clearAssignment() {
    _assignedVehicle = null;
    _vehicleAssignmentTimedOut = false;
    _resetSharedRoute();
    _stopVehicleTracking();
  }

  void _stopVehicleTracking() {
    _trackingRevision++;
    _vehiclePollTimer?.cancel();
    _vehiclePollTimer = null;
    _vehicleFallbackTimer?.cancel();
    _vehicleFallbackTimer = null;
    _vehiclePollAttempts = 0;
    _isFetchingVehicle = false;
    _teardownTrackingChannel();
    _trackingReconnectAttempts = 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopVehicleTracking();
    _stopStatusPolling();
    super.dispose();
  }
}
