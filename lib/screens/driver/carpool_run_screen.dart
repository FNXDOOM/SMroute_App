import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/carpool_stage.dart';
import '../../models/ride_request_record.dart';
import '../../models/shared_route.dart';
import '../../models/vehicle_animation.dart' show distanceMeters;
import '../../providers/driver_provider.dart';
import '../../services/geocoding_service.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/carpool_stop_list.dart';
import '../../widgets/live_map.dart';
import '../../widgets/ui_kit.dart';

/// Dedicated Carpool Run screen — interactive stop-by-stop & per-rider
/// execution backed by the backend's guarded carpool endpoints.
class CarpoolRunScreen extends StatefulWidget {
  const CarpoolRunScreen({super.key});

  @override
  State<CarpoolRunScreen> createState() => _CarpoolRunScreenState();
}

class _CarpoolRunScreenState extends State<CarpoolRunScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DriverProvider>().load();
    });
  }

  Future<void> _run(Future<bool> Function() action, String success) async {
    final provider = context.read<DriverProvider>();
    final ok = await action();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(ok ? success : (provider.error ?? 'Update failed')),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DriverProvider>();
    final route = provider.assignedRoute;
    final vehicle = provider.myVehicle;
    final nextStop = provider.nextCarpoolStop ?? provider.nextStop;

    final anyBoarded = provider.carpoolRides.any(
      (ride) => provider.carpoolStageFor(ride) == CarpoolStage.boarded,
    );
    final droppedCount = provider.carpoolRides.where((ride) {
      const done = {
        CarpoolStage.droppedOff,
        CarpoolStage.completed,
        CarpoolStage.cancelled,
      };
      return done.contains(provider.carpoolStageFor(ride));
    }).length;
    final allDropped =
        provider.carpoolRides.isNotEmpty &&
        droppedCount == provider.carpoolRides.length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.action,
          backgroundColor: AppColors.surface,
          onRefresh: provider.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.md,
              AppSpacing.gutter,
              AppSpacing.xl,
            ),
            children: [
              PageHeader(
                title: 'Carpool run',
                description: vehicle == null
                    ? 'No vehicle selected'
                    : '${vehicle.licensePlate} · ${vehicle.status}',
                onBack: () => Navigator.maybePop(context),
                actions: IconSquareButton(
                  icon: AppIcons.refresh,
                  tooltip: 'Refresh run',
                  loading: provider.isLoading,
                  onTap: provider.load,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (route == null || !provider.hasCarpoolRun)
                const EmptyState(
                  icon: AppIcons.route,
                  title: 'No carpool run assigned',
                  hint:
                      'Go on duty and share your position so dispatch can '
                      'assign a pooled route to your vehicle.',
                )
              else ...[
                _runHeader(provider, route, droppedCount),
                if (route.needsReoptimization) ...[
                  const SizedBox(height: AppSpacing.sm),
                  const ErrorBanner(message: SharedRoute.recalculationWarning),
                ],
                if (!provider.carpoolAccepted) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    label: 'Accept run',
                    icon: AppIcons.checkCircle,
                    loading: provider.isBusy,
                    onPressed: provider.isBusy
                        ? null
                        : () => _run(
                            provider.acceptCarpoolRun,
                            'Carpool run accepted',
                          ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                LiveMap(
                  height: 240,
                  cameraPadding: const EdgeInsets.all(32),
                  route: route.navigationGeometry,
                  routeSegments: route.navigationLegPoints,
                  segmentsMode:
                      provider.routeDisplay == RouteDisplayMode.segments,
                  routeStops: route.stops,
                  nextStopSequence: nextStop?.stop.sequence,
                  onToggleSegments: provider.hasSegmentedRoute
                      ? provider.toggleRouteDisplay
                      : null,
                  vehicles: [
                    if (provider.vehiclePoint != null)
                      MapVehicle(
                        id: '${vehicle?.id ?? 'me'}',
                        lat: provider.vehiclePoint!.lat,
                        lng: provider.vehiclePoint!.lng,
                        label: vehicle?.licensePlate ?? 'You',
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),

                // ── Next Stop Command Card + single Depart button ──────────
                if (provider.carpoolAccepted) ...[
                  if (nextStop != null && !route.needsReoptimization)
                    _NextStopCommandCard(
                      nextStop: nextStop,
                      provider: provider,
                      onRun: _run,
                    ),
                  if (anyBoarded) ...[
                    const SizedBox(height: AppSpacing.sm),
                    AppButton(
                      label: 'Start driving (depart with boarded riders)',
                      icon: AppIcons.play,
                      loading: provider.isBusy,
                      onPressed: provider.isBusy
                          ? null
                          : () => _run(provider.departCarpoolRun, 'On the way'),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                ],

                SheetHeader(
                  eyebrow: 'Stop-by-stop itinerary',
                  title: 'Pickups and drop-offs',
                  subtitle: route.needsReoptimization
                      ? 'Route update pending'
                      : nextStop == null
                      ? 'Every stop served'
                      : 'Next: ${_kind(nextStop.stop)} · '
                            '${provider.pendingStopCount} stop(s) remaining',
                  trailing: StatusBadge(status: route.problem),
                ),
                const SizedBox(height: AppSpacing.sm),

                CarpoolStopList(
                  rows: _rows(provider, route, nextStop),
                  riderLabel: (id) => 'Rider #$id',
                  riderStatus: (id) => _stageLabel(provider, id),
                  emptyHint: 'Stops appear once this run is optimized.',
                ),

                if (provider.carpoolAccepted) ...[
                  const SizedBox(height: AppSpacing.lg),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Run completion',
                                style: AppType.smallStrong,
                              ),
                            ),
                            Text(
                              '$droppedCount / ${provider.carpoolRides.length} dropped off',
                              style: AppType.data.copyWith(
                                fontSize: 13,
                                color: allDropped
                                    ? AppColors.success
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                          label: 'Complete route',
                          icon: AppIcons.flag,
                          variant: allDropped
                              ? AppButtonVariant.primary
                              : AppButtonVariant.secondary,
                          loading: provider.isBusy,
                          onPressed: provider.isBusy || !allDropped
                              ? null
                              : () => _run(
                                  provider.completeCarpoolRun,
                                  'Carpool run completed',
                                ),
                        ),
                        if (!allDropped) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Every rider must be dropped off before the run can be completed.',
                            style: AppType.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _runHeader(
    DriverProvider provider,
    SharedRoute route,
    int droppedCount,
  ) {
    final accepted = provider.carpoolAccepted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Route ${route.routeId}',
                      style: AppType.smallStrong,
                    ),
                  ),
                  StatusBadge(
                    status: accepted
                        ? (route.carpoolRunStatus == 'completed'
                              ? 'completed'
                              : 'accepted')
                        : 'pending',
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${route.problem.toUpperCase()} · '
                '${(route.distanceMeters / 1000).toStringAsFixed(1)} km · '
                '${accepted ? 'Run active' : 'Awaiting driver acceptance'}',
                style: AppType.caption.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: MetricTile(
                label: 'Riders',
                value:
                    '${provider.carpoolRiderCount}/${provider.carpoolCapacity}',
                icon: AppIcons.people,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: MetricTile(
                label: 'Onboard',
                value: '${provider.carpoolOnboardCount}',
                icon: AppIcons.car,
                accent: AppColors.action,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: MetricTile(
                label: 'Dropped',
                value: '$droppedCount/${provider.carpoolRides.length}',
                icon: AppIcons.checkCircle,
                accent: AppColors.success,
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<CarpoolStopRow> _rows(
    DriverProvider provider,
    SharedRoute route,
    RouteNextStop? nextStop,
  ) {
    final nextSequence = nextStop?.stop.sequence;
    final rideById = {for (final ride in provider.carpoolRides) ride.id: ride};
    return [
      for (final stop in route.stops)
        CarpoolStopRow(
          sequence: stop.sequence,
          waypointType: stop.waypointType,
          riders: stop.passengerIds,
          walkMeters: stop.isPickup ? _maxWalk(stop, rideById) : null,
          isNext: stop.sequence == nextSequence,
          extraContent: !provider.carpoolAccepted || stop.passengerIds.isEmpty
              ? null
              : _stopRiderActions(provider, stop, rideById),
        ),
    ];
  }

  Widget? _stopRiderActions(
    DriverProvider provider,
    RouteStop stop,
    Map<int, RideRequestRecord> rideById,
  ) {
    final rows = <Widget>[];
    for (final rideId in stop.passengerIds) {
      final ride = rideById[rideId];
      if (ride == null) continue;
      final stage = provider.carpoolStageFor(ride);
      final action = _actionForStopRider(provider, stop, ride, stage);
      if (action == null) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Rider #$rideId · ${stage.label}',
                  style: AppType.caption.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (action.call != null)
                AppButton(
                  label: action.label,
                  icon: action.icon,
                  expand: false,
                  height: 36,
                  loading: provider.isBusy,
                  onPressed: provider.isBusy
                      ? null
                      : () => _run(action.call!, action.toast),
                )
              else
                StatusBadge(status: stage.wire),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) return null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  _RiderActionSpec? _actionForStopRider(
    DriverProvider provider,
    RouteStop stop,
    RideRequestRecord ride,
    CarpoolStage stage,
  ) {
    if (stop.isPickup) {
      return switch (stage) {
        CarpoolStage.assigned || CarpoolStage.driverAccepted => _RiderActionSpec(
          label: 'Announce',
          icon: AppIcons.navigation,
          call: () => provider.announcePickup(ride),
          toast: 'Notified rider #${ride.id} you are on the way',
        ),
        CarpoolStage.driverArriving => _RiderActionSpec(
          label: 'Arrived',
          icon: AppIcons.pin,
          call: () => provider.markArrived(ride),
          toast: 'Rider #${ride.id} told you have arrived',
        ),
        CarpoolStage.pickupReady => const _RiderActionSpec(
          label: 'Waiting',
          icon: AppIcons.hourglass,
        ),
        CarpoolStage.passengerConfirmed => _RiderActionSpec(
          label: 'Boarded',
          icon: AppIcons.personAdd,
          call: () => provider.confirmBoarded(ride),
          toast: 'Rider #${ride.id} is onboard',
        ),
        _ => null,
      };
    }

    if (stop.isDestination) {
      if (stage == CarpoolStage.boarded || stage == CarpoolStage.inTransit) {
        return _RiderActionSpec(
          label: 'Drop off',
          icon: AppIcons.personRemove,
          call: () => provider.confirmDropoff(ride),
          toast: 'Rider #${ride.id} dropped off',
        );
      }
    }
    return null;
  }

  static double? _maxWalk(RouteStop stop, Map<int, RideRequestRecord> rides) {
    double? worst;
    for (final rideId in stop.passengerIds) {
      final ride = rides[rideId];
      if (ride == null) continue;
      final metres = distanceMeters(
        GeoPoint(ride.pickupLat, ride.pickupLng),
        stop.point,
      );
      if (worst == null || metres > worst) worst = metres;
    }
    return worst;
  }

  static String _kind(RouteStop stop) => switch (stop.waypointType) {
    'pickup' => 'Pickup ${stop.sequence + 1}',
    'destination' => 'Drop-off ${stop.sequence + 1}',
    _ => 'Stop ${stop.sequence + 1}',
  };

  static String _stageLabel(DriverProvider provider, int rideId) {
    for (final ride in provider.carpoolRides) {
      if (ride.id == rideId) return provider.carpoolStageFor(ride).label;
    }
    return 'Unknown';
  }
}

class _RiderActionSpec {
  const _RiderActionSpec({
    required this.label,
    this.icon,
    this.call,
    this.toast = '',
  });

  final String label;
  final IconData? icon;
  final Future<bool> Function()? call;
  final String toast;
}

class _NextStopCommandCard extends StatelessWidget {
  const _NextStopCommandCard({
    required this.nextStop,
    required this.provider,
    required this.onRun,
  });

  final RouteNextStop nextStop;
  final DriverProvider provider;
  final Future<void> Function(Future<bool> Function(), String) onRun;

  static String _eta(RouteNextStop next) {
    final metres = next.distanceMeters;
    if (metres == null) return 'Push GPS for distance';
    final distance = metres >= 1000
        ? '${(metres / 1000).toStringAsFixed(1)} km'
        : '${(metres / 10).round() * 10} m';
    final minutes = next.minutes;
    return minutes == null ? distance : '$distance · ~$minutes min';
  }

  @override
  Widget build(BuildContext context) {
    final stop = nextStop.stop;
    final rideById = {for (final r in provider.carpoolRides) r.id: r};

    // Find the first actionable rider at this stop for a big thumb-friendly CTA.
    Widget? primaryAction;
    for (final id in stop.passengerIds) {
      final ride = rideById[id];
      if (ride == null) continue;
      final stage = provider.carpoolStageFor(ride);
      if (stop.isPickup) {
        if (stage == CarpoolStage.assigned ||
            stage == CarpoolStage.driverAccepted) {
          primaryAction = AppButton(
            label: 'Announce pickup · Rider #$id',
            icon: AppIcons.navigation,
            loading: provider.isBusy,
            onPressed: provider.isBusy
                ? null
                : () => onRun(
                    () => provider.announcePickup(ride),
                    'Notified rider #$id you are on the way',
                  ),
          );
          break;
        }
        if (stage == CarpoolStage.driverArriving) {
          primaryAction = AppButton(
            label: 'Arrived at stop · Rider #$id',
            icon: AppIcons.pin,
            loading: provider.isBusy,
            onPressed: provider.isBusy
                ? null
                : () => onRun(
                    () => provider.markArrived(ride),
                    'Rider #$id told you have arrived',
                  ),
          );
          break;
        }
        if (stage == CarpoolStage.passengerConfirmed) {
          primaryAction = AppButton(
            label: 'Confirm boarded · Rider #$id',
            icon: AppIcons.personAdd,
            loading: provider.isBusy,
            onPressed: provider.isBusy
                ? null
                : () => onRun(
                    () => provider.confirmBoarded(ride),
                    'Rider #$id is onboard',
                  ),
          );
          break;
        }
      } else if (stop.isDestination &&
          (stage == CarpoolStage.boarded || stage == CarpoolStage.inTransit)) {
        primaryAction = AppButton(
          label: 'Confirm drop-off · Rider #$id',
          icon: AppIcons.personRemove,
          loading: provider.isBusy,
          onPressed: provider.isBusy
              ? null
              : () => onRun(
                  () => provider.confirmDropoff(ride),
                  'Rider #$id dropped off',
                ),
        );
        break;
      }
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.signal, width: 1.5),
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: AppColors.signal,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${stop.sequence + 1}',
                  style: AppType.badge.copyWith(color: AppColors.onSignal),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionLabel('Next stop command'),
                    Text(
                      '${stop.isPickup ? 'Pickup' : 'Drop-off'} · '
                      '${stop.passengerIds.length} '
                      '${stop.passengerIds.length == 1 ? 'rider' : 'riders'}',
                      style: AppType.smallStrong,
                    ),
                  ],
                ),
              ),
              Text(
                _eta(nextStop),
                style: AppType.data.copyWith(
                  fontSize: 12,
                  color: AppColors.action,
                ),
              ),
            ],
          ),
          if (primaryAction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            primaryAction,
          ],
        ],
      ),
    );
  }
}
