import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/shared_route.dart';
import '../models/vehicle_animation.dart';
import '../services/geocoding_service.dart';
import '../services/map_tiles.dart';
import '../services/route_trace.dart';
import '../theme/app_theme.dart';
import '../theme/app_icons.dart';

/// A vehicle position to draw on the map.
class MapVehicle {
  final String id;
  final double lat;
  final double lng;
  final String? label;

  const MapVehicle({
    required this.id,
    required this.lat,
    required this.lng,
    this.label,
  });
}

/// Interactive map with road geometry, stop markers and live vehicles.
class LiveMap extends StatefulWidget {
  const LiveMap({
    super.key,
    this.pickup,
    this.destination,
    this.route = const [],
    this.routeSegments,
    this.segmentsMode = false,
    this.routeStops = const [],
    this.mySegmentIndices = const [],
    this.nextStopSequence,
    this.onToggleSegments,
    this.bottomControlsInset = 0,
    this.vehicles = const [],
    this.onPick,
    this.onLocate,
    this.locating = false,
    this.height,
    this.interactive = true,
    this.initialCenter = const GeoPoint(12.9716, 77.5946),
    this.initialZoom = 12.5,
    this.attribution = true,
    this.fullBleed = false,
    this.cameraPadding = const EdgeInsets.all(48),
    this.followPoint,
    this.followZoom = 15.5,
    this.tileSource,
    this.vehicleAnimation,
    this.followVehicle = false,
    this.walkRoute = const [],
    this.driverView = false,
  });

  final GeoPoint? pickup;
  final GeoPoint? destination;

  /// Ordered route polyline.
  final List<GeoPoint> route;

  /// The pooled route's legs, drawn one by one when [segmentsMode] is on.
  final List<List<GeoPoint>>? routeSegments;

  /// Draw the shared route leg by leg rather than as one line.
  final bool segmentsMode;

  /// Stops of the pooled route, numbered in the order the vehicle visits them.
  final List<RouteStop> routeStops;

  /// Legs the signed-in passenger actually rides (highlighted in segments mode).
  final List<int> mySegmentIndices;

  /// Stop the client still has to serve — the driver's next stop. Drawn in the
  /// accent like the passenger's own stops, so whoever is driving can see where
  /// to head at a glance.
  final int? nextStopSequence;

  /// Shows the single-line/segments control on the map. Null hides it — the
  /// ride has no pooled route to switch to.
  final VoidCallback? onToggleSegments;

  /// Bottom space the map's own controls must clear. A full-bleed map is
  /// overlaid by a floating sheet, so its bottom edge is hidden: callers pass
  /// the sheet's height here and the route-mode chip is anchored just above the
  /// sheet instead of behind it. Zero for embedded maps (the driver console).
  final double bottomControlsInset;

  final List<MapVehicle> vehicles;

  /// Fires when the user taps the map (used for "Choose on map").
  final ValueChanged<GeoPoint>? onPick;
  final VoidCallback? onLocate;
  final bool locating;
  final double? height;
  final bool interactive;
  final GeoPoint initialCenter;
  final double initialZoom;
  final bool attribution;

  /// Edge-to-edge map with no card border/radius — the map-first layout where
  /// the map is the screen and a sheet floats over its lower half.
  final bool fullBleed;

  /// Padding used when fitting the camera to pickup/drop-off/route. Widen the
  /// bottom inset on map-first screens so markers never sit behind the sheet.
  final EdgeInsets cameraPadding;

  /// When set, the camera follows this moving point (the site's `followCamera`
  /// during a live trip) instead of staying where the user left it.
  final GeoPoint? followPoint;
  final double followZoom;

  /// Overrides basemap resolution — used by callers that have already resolved
  /// one, and by tests so no network probe is needed.
  final MapTileSource? tileSource;

  /// A path for the ride's own vehicle to walk, derived from the ride status by
  /// `RideVehicleAnimation`. The walk continues from wherever the vehicle is
  /// already drawn, so a status change, a new route or a fresh GPS fix retargets
  /// the motion instead of restarting it. Null means no vehicle is under ride
  /// control (nothing is assigned yet, or the ride has finished).
  final VehicleAnimation? vehicleAnimation;

  /// Track the animated vehicle with the camera — the site's `followCamera`,
  /// which it enables only while the trip is in progress.
  final bool followVehicle;

  /// Walking path from the rider's original pickup to the assigned carpool
  /// stop, drawn thinner and in the accent so it reads as walking, not driving.
  final List<GeoPoint> walkRoute;

  /// Driver overview: load the street map immediately, show every stop, and fit
  /// the camera to the trip and the reported vehicle position.
  final bool driverView;

  @override
  State<LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<LiveMap> with SingleTickerProviderStateMixin {
  final MapController _controller = MapController();
  bool _ready = false;

  /// Basemap + its tile provider. The provider is created once per source so
  /// its HTTP client is reused rather than rebuilt on every camera update.
  MapTileSource? _source;
  NetworkTileProvider? _tileProvider;
  String? _providerForSource;
  // flutter_map only closes clients it created itself; this one is ours.
  http.Client? _ownedTileClient;
  final _resetStreetTiles = StreamController<void>.broadcast();
  bool _streetTilesFailed = false;
  bool _followingDriver = false;

  // ── Vehicle motion ────────────────────────────────────────────────────────
  //
  // Two mechanisms, both ported from the website's `AppMap`:
  //
  //  * a path *walk* for the ride's own vehicle — `RideVehicleAnimation` turns
  //    the ride status into a polyline, and the car advances along it at a
  //    constant ground rate, rotated to the segment heading;
  //  * a smooth *retarget* for every other position update (a real fix arriving
  //    over `/tracking/ws` or the 4 s poll) — the marker eases from where it is
  //    drawn right now to the new point over 1200 ms, so an update never
  //    teleports it and an update landing mid-flight retargets the motion
  //    rather than restarting it from the old point.
  //
  // One ticker drives both, runs only while something is actually moving, and
  // only the vehicle marker layer listens to [_motionFrame] — a moving car
  // never rebuilds the tiles, the route or the rest of the screen.
  final Map<String, _VehicleMotion> _motions = <String, _VehicleMotion>{};

  /// Road geometry of [LiveMap.route], built once and reused until the route
  /// itself changes — the projection surface for live fixes.
  RouteTrace? _routeTrace;

  final Map<String, String> _vehicleLabels = <String, String>{};
  final ValueNotifier<int> _motionFrame = ValueNotifier<int>(0);

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  /// Vehicle currently walking [LiveMap.vehicleAnimation], and that animation's
  /// key, so an unchanged animation leaves the in-flight walk alone.
  String? _walkVehicleId;
  String? _walkKey;

  /// Movement below this is GPS jitter, not travel — animating it would make
  /// the marker jiggle in place at every poll.
  static const double _jitterMeters = 2;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);

    // Seed from the state the backend already reports: opening or reopening the
    // screen paints the vehicle where it is now rather than animating it in
    // from a previous session's stale point.
    _syncVehicles(widget.vehicles, seed: true);
    _applyAnimation(widget.vehicleAnimation);
    _syncTicker();

    final override = widget.tileSource;
    if (override != null) {
      _applySource(override);
    } else {
      MapTiles.resolve().then((source) {
        if (mounted) setState(() => _applySource(source));
      });
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _motionFrame.dispose();
    _controller.dispose();
    _resetStreetTiles.close();
    _ownedTileClient?.close();
    super.dispose();
  }

  /// Reconciles the drawn vehicles with a new list from the ride provider.
  ///
  /// [seed] adopts positions without animating, for first paint.
  void _syncVehicles(List<MapVehicle> vehicles, {bool seed = false}) {
    final present = <String>{};

    for (final vehicle in vehicles) {
      if (!GeoPoint(vehicle.lat, vehicle.lng).isValid) continue;
      present.add(vehicle.id);
      final label = vehicle.label;
      if (label != null) _vehicleLabels[vehicle.id] = label;

      final target = _snapToRoute(GeoPoint(vehicle.lat, vehicle.lng));
      final motion = _motions[vehicle.id];
      if (motion == null) {
        _motions[vehicle.id] = _VehicleMotion(target);
        continue;
      }
      // While a path animation owns this marker, the ride drives it; a polled
      // coordinate must not yank it off the route.
      if (vehicle.id == _walkVehicleId) continue;

      if (seed || distanceMeters(motion.rendered, target) <= _jitterMeters) {
        motion.rendered = target;
        continue;
      }
      motion.retargetTo(target);
    }

    // Withdrawn GPS markers must leave immediately on reassignment, even
    // mid-glide. Only a separately owned path animation may finish its walk.
    _vehicleLabels.removeWhere((id, _) => !present.contains(id));
    _motions.removeWhere(
      (id, motion) =>
          !present.contains(id) && id != _walkVehicleId &&
          !(motion.finishOnly && motion.isAnimating && present.isEmpty),
    );
  }

  /// Fixes within this distance of the route polyline snap onto it, so a
  /// vehicle glides along the road instead of drifting with GPS noise; the
  /// website's `routeProgress` uses the same 65 m gate. Farther fixes are
  /// drawn raw — a real detour must never be snapped onto a stale route.
  static const double _snapToleranceMeters = 65;

  /// Projects [fix] onto the route polyline when it runs within
  /// [_snapToleranceMeters] of it; returned unchanged otherwise.
  GeoPoint _snapToRoute(GeoPoint fix) {
    final route = widget.route;
    if (route.length < 2) return fix;
    final trace = _routeTrace ??= RouteTrace.build(route);
    final along = trace.project(fix);
    final onRoute = trace.pointAtDistance(along).position;
    return distanceMeters(onRoute, fix) <= _snapToleranceMeters ? onRoute : fix;
  }

  /// Starts, retargets or stops the ride's path walk.
  void _applyAnimation(VehicleAnimation? animation) {
    final usable = (animation != null && animation.isUsable) ? animation : null;

    if (usable == null) {
      // The ride finished, was cancelled, or lost its vehicle. A walk already
      // in flight is allowed to run to the end of its path so the car settles
      // at the destination instead of freezing mid-street; nothing new starts.
      final walking = _walkVehicleId;
      if (walking != null) {
        final motion = _motions[walking];
        if (motion != null && motion.walking && widget.vehicles.isEmpty &&
            !motion.boundedLeg) {
          motion.finishOnly = true;
        } else {
          _motions.remove(walking);
        }
      }
      _walkVehicleId = null;
      _walkKey = null;
      return;
    }

    // Same motion — leave the walk exactly where it is (site: `animationKey`).
    if (usable.key == _walkKey) return;

    final previousGoal = _walkVehicleId == null
        ? null
        : _motions[_walkVehicleId!]?.path?.last;
    final bounded = usable.stopSequence != null;
    final path = bounded
        ? usable.path
        : usable.retargetPath(
            current: _motions[usable.vehicleId]?.rendered,
            previousGoal: previousGoal,
          );
    if (!bounded && path.length < 2) return;

    // A different vehicle took over (a real one replacing the simulated
    // stand-in) — drop the old marker so two cars can't share the screen.
    if (_walkVehicleId != null && _walkVehicleId != usable.vehicleId) {
      _motions.remove(_walkVehicleId);
    }

    final motion = _motions.putIfAbsent(
      usable.vehicleId,
      () => _VehicleMotion(path.first),
    );
    motion
      ..clearTween()
      ..boundedLeg = bounded
      ..rendered = path.first
      ..path = path.length == 1 ? null : path
      ..elapsedMs = usable.elapsed.inMilliseconds.toDouble()
      ..durationMs = (bounded ? usable.duration : usable.scaledDuration(path))
          .inMilliseconds.toDouble()
      ..loop = usable.loop
      ..finishOnly = false;
    if (bounded) motion.advance(0);

    _walkVehicleId = usable.vehicleId;
    _walkKey = usable.key;
  }

  /// Runs the ticker only while something is moving, so an idle map (and an
  /// idle phone battery) is untouched.
  void _syncTicker() {
    final moving = _motions.values.any((motion) => motion.isAnimating);
    if (moving && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final deltaMs = (elapsed - _lastTick).inMicroseconds / 1000.0;
    _lastTick = elapsed;
    if (deltaMs <= 0) return;

    var moving = false;
    for (final motion in _motions.values) {
      if (motion.advance(deltaMs)) moving = true;
    }

    _motionFrame.value++; // repaints the vehicle layer only
    if (!moving) _ticker.stop();

    if (_followingDriver && _ready) _centerDriver();
    final walking = _walkVehicleId;
    if (widget.followVehicle && _ready && walking != null) {
      final position = _motions[walking]?.rendered;
      if (position != null) {
        // Match the site: follow at least the tracking zoom, never zoom out.
        _controller.move(
          LatLng(position.lat, position.lng),
          math.max(widget.followZoom, _controller.camera.zoom),
          offset: _trackingOffset,
        );
      }
    }
  }

  List<Marker> _vehicleMarkers() {
    final markers = <Marker>[];
    for (final entry in _motions.entries) {
      final motion = entry.value;
      final position = motion.rendered;
      final bearing = motion.bearingDegrees;
      final marker = _VehicleMarker(label: _vehicleLabels[entry.key]);
      markers.add(
        Marker(
          point: LatLng(position.lat, position.lng),
          width: 44,
          height: 44,
          // `Marker.rotate` only counter-rotates against the map; a heading is
          // applied to the child, as flutter_map's own docs direct.
          child: bearing == null
              ? marker
              : Transform.rotate(angle: bearing * math.pi / 180, child: marker),
        ),
      );
    }
    return markers;
  }

  void _applySource(MapTileSource source) {
    _source = source;
    // Keyed by source identity only. The session token is resolved per tile
    // request by MapTiles.tileHttpClient, so a refreshed token no longer needs
    // the provider to be rebuilt (and can't leave it holding a stale one).
    final key = '${source.id}|${source.headers['Authorization'] ?? ''}';
    if (_providerForSource != key) {
      _ownedTileClient?.close();
      _ownedTileClient = MapTiles.tileHttpClient(source);
      _tileProvider = NetworkTileProvider(
        headers: Map.of(source.headers),
        httpClient: _ownedTileClient,
      );
      _providerForSource = key;
    }
  }

  /// Signature of the last camera fit, so we re-fit only when the geometry
  /// actually changes (never fighting the user's own panning).
  int? _lastFitSignature;

  // Fit once when a vehicle first reports in. Subsequent GPS fixes move its
  // marker without taking the camera away from a driver who has panned.
  Iterable<MapVehicle> get _locatedVehicles => widget.vehicles.where(
    (vehicle) => GeoPoint(vehicle.lat, vehicle.lng).isValid,
  );

  int get _fitSignature => Object.hash(
    Object.hashAll(_tripPoints),
    widget.driverView ? Object.hashAll(_locatedVehicles.map((v) => v.id)) : 0,
    widget.cameraPadding,
  );

  Iterable<LatLng> get _tripPoints sync* {
    for (final line in _routeLines) {
      yield* line;
    }
    final pickup = widget.pickup;
    final destination = widget.destination;
    if (pickup != null && pickup.isValid) {
      yield LatLng(pickup.lat, pickup.lng);
    }
    if (destination != null && destination.isValid) {
      yield LatLng(destination.lat, destination.lng);
    }
    if (widget.driverView) {
      for (final stop in widget.routeStops) {
        if (stop.point.isValid) yield LatLng(stop.point.lat, stop.point.lng);
      }
    }
  }

  CameraFit? _cameraFit() {
    final points = {
      ..._tripPoints,
      if (widget.driverView)
        for (final vehicle in _locatedVehicles)
          LatLng(vehicle.lat, vehicle.lng),
    };
    if (points.isEmpty || (!widget.driverView && points.length < 2)) {
      return null;
    }
    return CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points.toList()),
      padding: widget.cameraPadding,
      maxZoom: widget.driverView ? 16 : null,
    );
  }

  Offset get _trackingOffset =>
      Offset(0, (widget.cameraPadding.top - widget.cameraPadding.bottom) / 2);

  void _centerDriver() {
    final car = _locatedVehicles.firstOrNull;
    if (car == null || !_ready) return;
    final position = _motions[car.id]?.rendered;
    _controller.move(
      LatLng(position?.lat ?? car.lat, position?.lng ?? car.lng),
      math.max(widget.followZoom, _controller.camera.zoom),
      offset: _trackingOffset,
    );
  }

  void _fitToContent() {
    if (!mounted || !_ready) return;
    if (_followingDriver) {
      _centerDriver();
      return;
    }
    final fit = _cameraFit();
    if (fit != null) {
      _controller.fitCamera(fit);
    } else if (widget.driverView) {
      final center = widget.initialCenter;
      _controller.move(LatLng(center.lat, center.lng), widget.initialZoom);
    }
  }

  @override
  void didUpdateWidget(covariant LiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Motion first: a new GPS fix retargets the marker, a new ride animation
    // (status change, route arriving late, real vehicle replacing the stand-in)
    // starts a continuous walk from where the car is currently drawn.
    if (!identical(oldWidget.route, widget.route)) _routeTrace = null;
    _syncVehicles(widget.vehicles);
    if (_locatedVehicles.isEmpty || !widget.driverView) {
      _followingDriver = false;
    }
    _applyAnimation(widget.vehicleAnimation);
    _syncTicker();

    // Follow mode takes precedence over fitting: while a trip is in progress
    // the camera tracks the vehicle rather than the whole route. Ignored while
    // the ticker is driving the camera, so the two can't fight each other.
    final follow = widget.followPoint;
    if (follow != null) {
      if (widget.followVehicle) return;
      final previous = oldWidget.followPoint;
      final moved =
          previous == null ||
          previous.lat != follow.lat ||
          previous.lng != follow.lng;
      if (moved && _ready) {
        _lastFitSignature = _fitSignature;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.followPoint == null) return;
          _controller.move(
            LatLng(follow.lat, follow.lng),
            widget.followZoom,
            offset: _trackingOffset,
          );
        });
      }
      return;
    }

    final signature = _fitSignature;
    if (signature != _lastFitSignature) {
      _lastFitSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitToContent());
    }
  }

  @override
  Widget build(BuildContext context) {
    final routeLines = _routeLines;
    final segmented =
        widget.segmentsMode && (widget.routeSegments?.length ?? 0) > 1;
    final showStops = widget.driverView || (segmented && routeLines.isNotEmpty);
    final walkPoints = widget.walkRoute
        .map((p) => LatLng(p.lat, p.lng))
        .toList(growable: false);

    final source = _source;
    final usesOsmTiles = source?.id == MapTiles.fallback.id;

    final map = FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: LatLng(
          widget.initialCenter.lat,
          widget.initialCenter.lng,
        ),
        initialZoom: widget.initialZoom,
        initialCameraFit: _ready ? null : _cameraFit(),
        minZoom: 3,
        maxZoom: 19,
        backgroundColor: AppColors.surfaceAlt,
        onMapReady: () {
          _ready = true;
          _lastFitSignature = _fitSignature;
        },
        onPositionChanged: (_, gesture) {
          if (gesture && _followingDriver) {
            setState(() => _followingDriver = false);
          }
        },
        onTap: widget.onPick == null
            ? null
            : (tapPosition, point) =>
                  widget.onPick!(GeoPoint(point.latitude, point.longitude)),
        interactionOptions: InteractionOptions(
          flags: widget.interactive
              ? InteractiveFlag.all & ~InteractiveFlag.rotate
              : InteractiveFlag.none,
        ),
      ),
      children: [
        if (source != null)
          TileLayer(
            urlTemplate: source.urlTemplate,
            subdomains: source.subdomains,
            tileProvider: _tileProvider,
            userAgentPackageName: 'com.example.finalyr_app',
            maxNativeZoom: 19,
            retinaMode: source.retina,
            panBuffer: usesOsmTiles ? 0 : 1,
            reset: widget.driverView ? _resetStreetTiles.stream : null,
            evictErrorTileStrategy: widget.driverView
                ? EvictErrorTileStrategy.dispose
                : EvictErrorTileStrategy.none,
            errorTileCallback: widget.driverView
                ? (_, _, _) {
                    if (mounted && !_streetTilesFailed) {
                      setState(() => _streetTilesFailed = true);
                    }
                  }
                : null,
          ),

        // Carpool walk from the original pickup to the assigned stop.
        if (walkPoints.length >= 2) ...[
          PolylineLayer(
            polylines: [
              Polyline(points: walkPoints, strokeWidth: 7, color: AppColors.bg),
            ],
          ),
          PolylineLayer(
            polylines: [
              Polyline(
                points: walkPoints,
                strokeWidth: 3,
                color: AppColors.route,
              ),
            ],
          ),
        ],

        // Route: soft casing under a solid line (site recipe). A pooled ride in
        // segments mode applies the same recipe leg by leg, so the boardings
        // and drop-offs read in the order the vehicle serves them.
        if (routeLines.isNotEmpty) ...[
          PolylineLayer(
            polylines: [
              for (final line in routeLines)
                Polyline(points: line, strokeWidth: 9, color: AppColors.bg),
            ],
          ),
          PolylineLayer(
            polylines: [
              for (var index = 0; index < routeLines.length; index++)
                Polyline(
                  points: routeLines[index],
                  strokeWidth: 5,
                  color: segmented ? _segmentColor(index) : AppColors.route,
                ),
            ],
          ),
        ],

        if (showStops && widget.routeStops.isNotEmpty)
          MarkerLayer(
            markers: [
              for (final stop in widget.routeStops)
                if (stop.point.isValid)
                  Marker(
                    point: LatLng(stop.point.lat, stop.point.lng),
                    width: 28,
                    height: 28,
                    child: _StopMarker(
                      label: '${stop.sequence + 1}',
                      rounded: !stop.isDestination,
                      isMine:
                          stop.isMine ||
                          stop.sequence == widget.nextStopSequence,
                    ),
                  ),
            ],
          ),

        // Pickup and drop-off never move, so they stay outside the motion
        // listener and are not rebuilt on every animation frame.
        MarkerLayer(
          markers: [
            if (widget.destination?.isValid ?? false)
              Marker(
                point: LatLng(widget.destination!.lat, widget.destination!.lng),
                width: 26,
                height: 26,
                child: const _DestinationMarker(),
              ),
            if (widget.pickup?.isValid ?? false)
              Marker(
                point: LatLng(widget.pickup!.lat, widget.pickup!.lng),
                width: 42,
                height: 42,
                child: const _PickupMarker(),
              ),
          ],
        ),

        // The only layer that repaints while a vehicle moves.
        ListenableBuilder(
          listenable: _motionFrame,
          builder: (context, _) => MarkerLayer(markers: _vehicleMarkers()),
        ),

        if (widget.attribution &&
            source != null &&
            !usesOsmTiles &&
            widget.bottomControlsInset == 0)
          RichAttributionWidget(
            attributions: [
              for (final credit in source.attributions)
                TextSourceAttribution(credit),
            ],
            alignment: AttributionAlignment.bottomLeft,
          ),
      ],
    );

    final surface = Stack(
      children: [
        Positioned.fill(child: map),
        if (source != null &&
            (widget.bottomControlsInset > 0 ||
                (usesOsmTiles && widget.attribution)))
          Positioned(
            left: 0,
            right: 68,
            bottom: widget.bottomControlsInset,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ColoredBox(
                color: AppColors.surface,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    source.attributions.join(' · '),
                    style: AppType.caption.copyWith(fontSize: 10, height: 1.15),
                  ),
                ),
              ),
            ),
          ),
        if (widget.driverView)
          Positioned(
            bottom: widget.bottomControlsInset + AppSpacing.sm,
            right: AppSpacing.sm,
            child: IconButton.filled(
              tooltip:
                  widget.pickup == null &&
                      widget.routeStops.isEmpty &&
                      widget.route.isEmpty
                  ? 'Center map'
                  : 'Fit map to trip',
              onPressed: () {
                setState(() => _followingDriver = false);
                _fitToContent();
              },
              style: IconButton.styleFrom(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.action,
                minimumSize: const Size.square(48),
                side: const BorderSide(color: AppColors.border),
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadius.button,
                ),
              ),
              icon: const Icon(Icons.fit_screen_rounded, size: 22),
            ),
          ),
        if (widget.driverView &&
            _locatedVehicles.isNotEmpty &&
            widget.bottomControlsInset > 0)
          Positioned(
            right: AppSpacing.sm,
            bottom: widget.bottomControlsInset + 68,
            child: IconButton.filled(
              tooltip: _followingDriver
                  ? 'Stop following vehicle'
                  : 'Follow vehicle',
              style: IconButton.styleFrom(
                minimumSize: const Size.square(48),
                backgroundColor: _followingDriver
                    ? AppColors.action
                    : AppColors.surface,
                foregroundColor: _followingDriver
                    ? AppColors.onAction
                    : AppColors.action,
              ),
              icon: const Icon(AppIcons.navigation, size: 21),
              onPressed: () {
                setState(() => _followingDriver = !_followingDriver);
                if (_followingDriver) _centerDriver();
              },
            ),
          ),
        if (widget.driverView && _streetTilesFailed)
          Positioned(
            bottom: widget.bottomControlsInset + 40,
            left: AppSpacing.xs,
            right: AppSpacing.huge,
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  minimumSize: const Size(0, 48),
                  side: const BorderSide(color: AppColors.border),
                ),
                icon: const Icon(AppIcons.refresh, size: 16),
                label: const Text('Retry street map'),
                onPressed: () {
                  setState(() => _streetTilesFailed = false);
                  _resetStreetTiles.add(null);
                },
              ),
            ),
          ),
        if (widget.onToggleSegments != null &&
            (widget.routeSegments?.length ?? 0) > 1)
          Positioned(
            right: widget.driverView ? 72 : AppSpacing.sm,
            bottom: widget.bottomControlsInset + (widget.driverView ? 36 : 66),
            child: Material(
              color: AppColors.bg,
              borderRadius: AppRadius.all(AppRadius.md),
              child: InkWell(
                onTap: widget.onToggleSegments,
                borderRadius: AppRadius.all(AppRadius.md),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.all(AppRadius.md),
                    border: Border.all(
                      color: widget.segmentsMode
                          ? AppColors.paper
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.segmentsMode
                            ? AppIcons.timeline
                            : AppIcons.route,
                        size: 16,
                        color: AppColors.paper,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.segmentsMode ? 'Legs' : 'Route',
                        style: AppType.badge.copyWith(color: AppColors.paper),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (widget.onLocate != null)
          Positioned(
            right: AppSpacing.sm,
            bottom: AppSpacing.sm + widget.bottomControlsInset,
            child: Material(
              color: AppColors.bg,
              borderRadius: AppRadius.all(AppRadius.md),
              child: InkWell(
                onTap: widget.locating ? null : widget.onLocate,
                borderRadius: AppRadius.all(AppRadius.md),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.all(AppRadius.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: widget.locating
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.paper,
                          ),
                        )
                      : const Icon(
                          AppIcons.locate,
                          size: 18,
                          color: AppColors.paper,
                        ),
                ),
              ),
            ),
          ),
      ],
    );

    if (widget.fullBleed) {
      return SizedBox(height: widget.height, child: surface);
    }

    return ClipRRect(
      borderRadius: AppRadius.all(AppRadius.lg),
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: AppRadius.all(AppRadius.lg),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: surface,
      ),
    );
  }

  /// Fit the same lines we draw. Some driver plans contain separate legs but
  /// no overview geometry; keep the legs separate rather than bridging gaps.
  List<List<LatLng>> get _routeLines {
    final route = widget.route.where((point) => point.isValid).toList();
    final legs = widget.routeSegments ?? const [];
    final showLegs =
        (widget.segmentsMode && legs.length > 1) ||
        (widget.driverView && route.length < 2);
    final lines = showLegs ? legs : [route];
    return [
      for (final line in lines)
        if (line.length >= 2)
          [
            for (final point in line)
              if (point.isValid) LatLng(point.lat, point.lng),
          ],
    ].where((line) => line.length >= 2).toList();
  }

  /// Consecutive legs alternate blue and muted blue so they read as separate
  /// stretches of the same trip. The signed-in passenger's legs use amber,
  /// answering "where am I on this route?" without a second colour language.
  Color _segmentColor(int index) {
    if (widget.mySegmentIndices.contains(index)) return AppColors.signal;
    return index.isEven ? AppColors.route : AppColors.lineStrong;
  }
}

/// Numbered stop pin for a pooled route. The number is the stop's position on
/// the vehicle's route; boarding stops are round and drop-offs squared, the same
/// language the rider's own pickup and drop-off markers use.
class _StopMarker extends StatelessWidget {
  const _StopMarker({
    required this.label,
    required this.rounded,
    required this.isMine,
  });

  final String label;
  final bool rounded;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final background = isMine ? AppColors.signal : AppColors.route;
    final foreground = isMine ? AppColors.onSignal : AppColors.onAction;
    final decoration = rounded
        ? BoxDecoration(
            color: background,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.bg, width: 2),
            boxShadow: AppShadows.sm,
          )
        : BoxDecoration(
            color: background,
            borderRadius: AppRadius.all(AppRadius.sm),
            border: Border.all(color: AppColors.bg, width: 2),
            boxShadow: AppShadows.sm,
          );
    return Center(
      child: Container(
        width: 22,
        height: 22,
        decoration: decoration,
        alignment: Alignment.center,
        child: Text(label, style: AppType.badge.copyWith(color: foreground)),
      ),
    );
  }
}

/// Pickup: white dot with a translucent aura (site's pulsing pickup marker).
class _PickupMarker extends StatelessWidget {
  const _PickupMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppColors.tint(AppColors.route, 0.28),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Container(
          width: 15,
          height: 15,
          decoration: BoxDecoration(
            color: AppColors.route,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.paper, width: 3),
          ),
        ),
      ),
    );
  }
}

/// Drop-off: white rounded square (site's square drop-off marker).
class _DestinationMarker extends StatelessWidget {
  const _DestinationMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.signal,
        borderRadius: AppRadius.all(AppRadius.sm),
        border: Border.all(color: AppColors.paper, width: 2.5),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: AppColors.onSignal,
          borderRadius: AppRadius.all(2),
        ),
      ),
    );
  }
}

/// Vehicle: white tile with a line icon (site's 44px vehicle marker).
class _VehicleMarker extends StatelessWidget {
  const _VehicleMarker({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.all(AppRadius.md),
          border: Border.all(color: AppColors.route, width: 2),
          boxShadow: AppShadows.sm,
        ),
        child: const Icon(AppIcons.car, size: 18, color: AppColors.route),
      ),
    );
  }
}

/// How one vehicle marker is moving.
///
/// The key invariant: this holds where the marker is drawn **right now**, never
/// a target it is still travelling to. That is what lets every new input — a
/// GPS fix, a status change, a route that arrived late — continue from the
/// position the user is actually looking at, instead of snapping or restarting.
class _VehicleMotion {
  _VehicleMotion(this.rendered);

  /// Discrete position updates ease over this long (site `syncMarkers`).
  static const double _retargetMs = 1200;

  /// Below this a new fix is jitter, not travel, and must not spin the marker.
  static const double _minHeadingMeters = 1;

  /// Where the marker is drawn.
  GeoPoint rendered;

  /// Heading in compass degrees; kept when a sample has none, so a stationary
  /// car does not snap back to north.
  double? bearingDegrees;

  GeoPoint? _tweenFrom;
  GeoPoint? _tweenTo;
  double _tweenElapsedMs = 0;
  double _tweenMs = 0;

  /// Path walk (site `animateVehicleAlongPath`). Null once finished, which is
  /// what parks the vehicle at the end of its route.
  List<GeoPoint>? path;
  double elapsedMs = 0;
  double durationMs = 0;
  bool loop = false;

  /// Set when the ride finished mid-walk: the current path may only run to its
  /// end, and must not restart.
  bool finishOnly = false;
  bool boundedLeg = false;

  bool get _tweening => _tweenFrom != null && _tweenTo != null && _tweenMs > 0;
  bool get walking => path != null && path!.length >= 2 && durationMs > 0;

  /// True while this marker is still moving.
  bool get isAnimating => _tweening || walking;

  /// Ease from the current rendered position to [target].
  ///
  /// Called again mid-flight this re-targets from the current position, so the
  /// marker never jumps back to where the previous update started.
  void retargetTo(GeoPoint target) {
    // Dragging the sheet rebuilds the overlay, not the GPS sample.
    if (_tweening &&
        _tweenTo?.lat == target.lat &&
        _tweenTo?.lng == target.lng) {
      return;
    }
    // Heading turns immediately, position eases — same split as the site.
    if (distanceMeters(rendered, target) > _minHeadingMeters) {
      bearingDegrees = bearingBetween(rendered, target);
    }
    _tweenFrom = rendered;
    _tweenTo = target;
    _tweenElapsedMs = 0;
    _tweenMs = _retargetMs;
  }

  void clearTween() {
    _tweenFrom = null;
    _tweenTo = null;
    _tweenElapsedMs = 0;
    _tweenMs = 0;
  }

  /// Advance by [deltaMs]; returns true while still moving.
  bool advance(double deltaMs) {
    if (_tweening) {
      _tweenElapsedMs += deltaMs;
      final t = (_tweenElapsedMs / _tweenMs).clamp(0.0, 1.0);
      final eased = t * t * (3 - 2 * t); // smoothstep — site parity
      rendered = _lerpGeo(_tweenFrom!, _tweenTo!, eased);
      if (t >= 1) clearTween();
    }

    if (walking) {
      elapsedMs += deltaMs;
      var t = elapsedMs / durationMs;
      if (t >= 1) {
        if (loop && !finishOnly) {
          elapsedMs %= durationMs;
          t = elapsedMs / durationMs;
        } else {
          t = 1;
        }
      }

      final sample = samplePath(path!, t);
      if (sample != null) {
        rendered = sample.position;
        final heading = sample.bearingDegrees;
        if (heading != null) bearingDegrees = heading;
      }

      // Walk complete: park here. This is what stops the vehicle at the pickup
      // and at the destination instead of looping back to the start.
      if (t >= 1) path = null;
    }

    return isAnimating;
  }
}

GeoPoint _lerpGeo(GeoPoint a, GeoPoint b, double ratio) =>
    GeoPoint(a.lat + (b.lat - a.lat) * ratio, a.lng + (b.lng - a.lng) * ratio);
