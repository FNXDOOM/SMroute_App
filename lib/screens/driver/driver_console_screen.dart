import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/ride_request_record.dart';
import '../../models/shared_route.dart';
import '../../providers/driver_provider.dart';
import '../../services/geocoding_service.dart';
import '../../services/routing_service.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/driver_route_map.dart';
import '../../widgets/ui_kit.dart';

class DriverConsoleScreen extends StatefulWidget {
  const DriverConsoleScreen({super.key});

  @override
  State<DriverConsoleScreen> createState() => _DriverConsoleScreenState();
}

class _DriverConsoleScreenState extends State<DriverConsoleScreen> {
  DriverProvider? _driver;
  int _tab = 0;
  static const _tabs = ['All', 'Active', 'Pending', 'Done'];
  // GPS polling must not restart the road request or replace the map.
  (int, double, double, double, double)? _routeKey;
  Future<RouteEstimate?>? _estimate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final driver = _driver = context.read<DriverProvider>();
      driver.onNewPendingRide = (ride) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          _message('New request · ${ride.pickupLabel}');
        }
      };
      driver.load();
    });
  }

  @override
  void dispose() {
    _driver?.onNewPendingRide = null;
    _driver?.stopBoardPolling();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<bool> action, String success) async {
    final ok = await action;
    if (mounted) {
      _message(ok ? success : (_driver?.error ?? 'Could not update dispatch'));
    }
  }

  void _pickVehicle(DriverProvider driver) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('Choose your vehicle', style: AppType.sectionTitle),
            if (driver.vehicles.isEmpty)
              const Text(
                'No registered vehicles. Contact dispatch to add one.',
              ),
            for (final car in driver.vehicles)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.vehicle),
                title: Text(car.licensePlate, style: AppType.bodyStrong),
                subtitle: Text('${car.capacity} seats · ${car.status}'),
                trailing: car.id == driver.myVehicle?.id
                    ? const Icon(AppIcons.checkCircle, color: AppColors.action)
                    : null,
                onTap: () {
                  Navigator.pop(sheet);
                  driver.selectVehicle(car);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final driver = context.watch<DriverProvider>();
    final car = driver.myVehicle;
    final route = driver.assignedRoute;
    final active = driver.normalActiveRides;
    final trip = driver.hasCarpoolRun
        ? null
        : active
              .where(
                (r) => r.assignedVehicleId != null
                    ? r.assignedVehicleId == car?.id
                    : route == null ||
                          route.stops.any((s) => s.passengerIds.contains(r.id)),
              )
              .firstOrNull;
    final pickup = trip == null
        ? null
        : GeoPoint(trip.pickupLat, trip.pickupLng);
    final drop = trip == null ? null : GeoPoint(trip.destLat, trip.destLng);
    final key = trip == null || route != null
        ? null
        : (trip.id, trip.pickupLat, trip.pickupLng, trip.destLat, trip.destLng);
    if (_routeKey != key) {
      _routeKey = key;
      _estimate = key == null ? null : driver.fetchPrivateRoute(pickup!, drop!);
    }

    return FutureBuilder<RouteEstimate?>(
      future: _estimate,
      builder: (context, snapshot) {
        final complete = snapshot.connectionState == ConnectionState.done;
        final estimate = complete ? snapshot.data : null;
        final pending = driver.normalPendingRides;
        final done = driver.normalCompletedRides;
        final visible = switch (_tab) {
          1 => active,
          2 => pending,
          3 => done,
          _ => [...active, ...pending],
        };
        final busy = driver.isBusy || driver.isLoading;
        final available = car?.onDuty == true;
        final offer = trip == null && route == null && car != null && available
            ? pending.firstOrNull
            : null;
        final featured = trip ?? offer;
        final onboard = trip?.status == 'in_progress';
        final next = driver.hasCarpoolRun
            ? driver.nextCarpoolStop
            : driver.nextStop;
        final pooled = driver.hasCarpoolRun;
        final changing = route?.needsReoptimization ?? false;
        final destination = featured == null
            ? null
            : onboard
            ? featured.destinationLabel
            : featured.pickupLabel;
        final heading = pooled
            ? driver.carpoolAccepted
                  ? 'Carpool in progress'
                  : 'New carpool run ready'
            : destination ??
                  (route != null
                      ? 'Assigned route'
                      : driver.isLoading
                      ? 'Checking dispatch…'
                      : driver.error != null
                      ? 'Dispatch unavailable'
                      : car == null
                      ? 'Choose your vehicle'
                      : available
                      ? 'Looking for requests'
                      : 'Ready to drive?');
        final detail = pooled
            ? '${driver.carpoolRiderCount} riders · ${route!.stops.where((s) => !s.isDepot).length} stops'
            : featured != null
            ? (onboard
                  ? 'From ${featured.pickupLabel}'
                  : 'To ${featured.destinationLabel}')
            : route != null
            ? '${driver.pendingStopCount} stops remaining'
            : car == null
            ? 'Select a registered vehicle to start your shift.'
            : available
            ? 'Private rides and carpools appear here.'
            : 'Go on duty to receive ride requests.';
        final distance = route?.distanceMeters ?? estimate?.distanceMeters;
        final duration = route?.durationSeconds ?? estimate?.durationSeconds;
        final step = pooled || route != null && trip == null
            ? changing
                  ? 'Route updating'
                  : next == null
                  ? 'Route overview'
                  : 'Stop ${next.stop.sequence + 1} · ${next.stop.waypointType == 'pickup' ? 'Pickup' : 'Drop-off'}'
            : trip != null
            ? onboard
                  ? 'Drop-off'
                  : trip.status == 'assigned'
                  ? 'Next pickup'
                  : 'At pickup'
            : offer != null
            ? 'New request'
            : available
            ? 'On duty'
            : 'Off duty';
        return DriverRouteMap(
          provider: driver,
          title: 'Driver console',
          onVehicle: () => _pickVehicle(driver),
          pickup: pickup,
          destination: drop,
          geometry: estimate?.geometry ?? const [],
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      onboard
                          ? Icons.square_rounded
                          : Icons.radio_button_checked,
                      size: 16,
                      color: onboard ? AppColors.warning : AppColors.action,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      step,
                      style: AppType.smallStrong.copyWith(
                        color: AppColors.action,
                      ),
                    ),
                  ],
                ),
                if (!changing && next?.distanceMeters != null)
                  Text(
                    '${next!.minutes == null ? '' : '~${next.minutes} min · '}${(next.distanceMeters! / 1000).toStringAsFixed(1)} km',
                    style: AppType.label,
                  )
                else if (!changing &&
                    distance != null &&
                    duration != null &&
                    duration > 0)
                  Text(
                    'Trip · ${(duration / 60).ceil()} min · ${(distance / 1000).toStringAsFixed(1)} km',
                    style: AppType.label,
                  )
                else if (featured != null)
                  Text('Ride #${featured.id}', style: AppType.caption),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              heading,
              style: AppType.sectionTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              style: AppType.small.copyWith(color: AppColors.muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            if (pooled)
              AppButton(
                label: driver.carpoolAccepted
                    ? 'Open carpool run'
                    : 'Review & accept run',
                icon: AppIcons.route,
                onPressed: () => Navigator.pushNamed(context, '/carpool-run'),
              )
            else if (featured != null)
              _rideAction(driver, featured)
            else if (route != null || driver.error != null || driver.isLoading)
              AppButton(
                label: 'Refresh dispatch',
                loading: driver.isLoading,
                onPressed: driver.load,
              )
            else if (car == null)
              AppButton(
                label: 'Choose vehicle',
                icon: AppIcons.vehicle,
                onPressed: () => _pickVehicle(driver),
              )
            else
              AppButton(
                label: available ? 'Go off duty' : 'Go on duty',
                variant: available
                    ? AppButtonVariant.secondary
                    : AppButtonVariant.primary,
                loading: busy,
                onPressed: () => _run(
                  driver.setDuty(!available),
                  available ? 'Off duty' : 'On duty',
                ),
              ),
            if (changing)
              const ErrorBanner(message: SharedRoute.recalculationWarning),
            if (driver.error != null)
              StatusBanner(
                message: driver.error!,
                tone: AppColors.error,
                icon: AppIcons.info,
                trailing: IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(AppIcons.close),
                  onPressed: driver.clearError,
                ),
              ),
            if (key != null && complete && estimate == null)
              TextButton.icon(
                icon: const Icon(AppIcons.refresh),
                label: const Text('Road route unavailable · Retry'),
                onPressed: () => setState(() => _routeKey = null),
              ),
            if (car != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.locate, color: AppColors.action),
                title: Text(
                  driver.vehiclePoint == null
                      ? 'Share your location'
                      : 'Update location',
                  style: AppType.smallStrong,
                ),
                subtitle: Text(
                  '${car.capacity} seats · ${car.licensePlate}',
                  style: AppType.caption,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: driver.isUpdatingLocation
                    ? null
                    : () => _run(
                        driver.pushMyLocation(),
                        'Location shared with dispatch',
                      ),
              ),
            if (offer != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () => _run(driver.setDuty(false), 'Off duty'),
                child: const Text('Go off duty'),
              ),
            const Divider(),
            const SizedBox(height: 12),
            Text('Dispatch board', style: AppType.cardTitle),
            Text(
              '${active.length} active · ${pending.length} pending · ${done.length} recent',
              style: AppType.caption,
            ),
            const SizedBox(height: 12),
            SegmentedTabs(
              tabs: _tabs,
              activeIndex: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
            if (driver.isLoading && visible.isEmpty)
              const SkeletonRows(count: 2, height: 74)
            else if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No rides in this view.'),
              )
            else
              for (final ride in visible)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ride #${ride.id}',
                              style: AppType.smallStrong,
                            ),
                          ),
                          StatusBadge(status: ride.status),
                        ],
                      ),
                      const SizedBox(height: 8),
                      RouteLeg(
                        pickup: ride.pickupLabel,
                        destination: ride.destinationLabel,
                      ),
                      const SizedBox(height: 10),
                      if (ride.id != featured?.id &&
                          !pooled &&
                          ((active.contains(ride) &&
                                  car != null &&
                                  (ride.assignedVehicleId == null ||
                                      ride.assignedVehicleId == car.id)) ||
                              (available &&
                                  route == null &&
                                  trip == null &&
                                  pending.contains(ride))))
                        _rideAction(driver, ride),
                      const Divider(),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }

  Widget _rideAction(DriverProvider driver, RideRequestRecord ride) {
    final (label, next) = switch (ride.status) {
      'assigned' => ('Arrived at pickup', 'arriving'),
      'arriving' || 'ready_for_pickup' => ('Start trip', 'in_progress'),
      'in_progress' => ('Complete trip', 'completed'),
      _ => ('Accept ride', 'assigned'),
    };
    return AppButton(
      label: label,
      loading: driver.isBusy,
      icon: AppIcons.navigation,
      onPressed: driver.myVehicle == null
          ? null
          : () => _run(
              next == 'assigned'
                  ? driver.acceptRide(ride)
                  : driver.advanceRide(ride, next),
              'Ride #${ride.id} updated',
            ),
    );
  }
}
