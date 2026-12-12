import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/ride_request_record.dart';
import '../../models/shared_route.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_provider.dart';
import '../../services/geocoding_service.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/driver_route_map.dart';
import '../../widgets/ui_kit.dart';

/// Driver console — vehicle command card, live telemetry, pooled/active trip
/// map, carpool run entry, and filterable dispatch board.
class DriverConsoleScreen extends StatefulWidget {
  const DriverConsoleScreen({super.key});

  @override
  State<DriverConsoleScreen> createState() => _DriverConsoleScreenState();
}

class _DriverConsoleScreenState extends State<DriverConsoleScreen> {
  DriverProvider? _driverProvider;
  int _boardTab = 0;
  static const _boardTabs = ['All', 'Active', 'Pending', 'Done'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<DriverProvider>();
      _driverProvider = provider;
      provider.onNewPendingRide = (ride) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'New ride request #${ride.id} · '
                '${ride.pickupLabel} → ${ride.destinationLabel}',
              ),
            ),
          );
      };
      provider.load();
    });
  }

  @override
  void dispose() {
    _driverProvider?.stopBoardPolling();
    super.dispose();
  }

  Future<void> _pushLocation() async {
    final provider = context.read<DriverProvider>();
    final ok = await provider.pushMyLocation();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Position shared with dispatch'
                : (provider.error ?? 'Could not get a GPS fix'),
          ),
        ),
      );
  }

  Future<void> _toggleDuty() async {
    final provider = context.read<DriverProvider>();
    final vehicle = provider.myVehicle;
    if (vehicle == null) return;
    final goingOnDuty = vehicle.status != 'active';
    final ok = await provider.setDuty(goingOnDuty);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            goingOnDuty
                ? (ok ? "You're on duty" : (provider.error ?? 'Update failed'))
                : (ok
                    ? "You're off duty"
                    : (provider.error ?? 'Update failed')),
          ),
        ),
      );
  }

  Future<void> _accept(RideRequestRecord ride) async {
    final provider = context.read<DriverProvider>();
    final ok = await provider.acceptRide(ride);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Ride #${ride.id} accepted'
                : (provider.error ?? 'Could not accept ride'),
          ),
        ),
      );
  }

  Future<void> _advance(RideRequestRecord ride, String next) async {
    final labels = {
      'arriving': 'Mark arriving',
      'in_progress': 'Start trip',
      'completed': 'Complete trip',
    };
    final provider = context.read<DriverProvider>();
    final ok = await provider.advanceRide(ride, next);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Ride #${ride.id} · ${labels[next] ?? next}'
                : (provider.error ?? 'Update failed'),
          ),
        ),
      );
  }

  void _openVehiclePicker() {
    final provider = context.read<DriverProvider>();
    if (provider.vehicles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No vehicles registered yet')),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      builder: (sheetContext) => SheetPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              eyebrow: 'Dispatch',
              title: 'Choose your vehicle',
              subtitle: 'Select the vehicle you are driving today.',
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final v in provider.vehicles)
              ListRow(
                title: v.licensePlate,
                subtitle: 'Capacity ${v.capacity} seats · ${v.status}',
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: v.id == provider.myVehicle?.id
                        ? AppColors.action
                        : AppColors.surfaceAlt,
                    borderRadius: AppRadius.all(AppRadius.md),
                  ),
                  child: Icon(
                    AppIcons.vehicle,
                    size: 18,
                    color: v.id == provider.myVehicle?.id
                        ? AppColors.onAction
                        : AppColors.textSecondary,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusBadge(status: v.status),
                    if (v.id == provider.myVehicle?.id) ...[
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(
                        AppIcons.checkCircle,
                        size: 18,
                        color: AppColors.action,
                      ),
                    ],
                  ],
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.read<DriverProvider>().selectVehicle(v);
                },
              ),
          ],
        ),
      ),
    );
  }

  static String _gpsSubtitle(DriverProvider provider) {
    final v = provider.myVehicle;
    if (v == null) return 'Select a vehicle to enable GPS';
    if (v.lat == null || v.lng == null) return 'No GPS fix pushed yet';
    final coords = '${v.lat!.toStringAsFixed(4)}, ${v.lng!.toStringAsFixed(4)}';
    final updated = provider.lastLocationUpdatedAt;
    if (updated == null) return 'Last fix · $coords';
    final secs = DateTime.now().difference(updated).inSeconds;
    final age = secs < 5 ? 'just now' : '${secs}s ago';
    return 'Synced $age · $coords';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DriverProvider>();
    final driverName = context.select<AuthProvider, String?>(
      (a) => a.currentUser?.firstName,
    );
    final vehicle = provider.myVehicle;
    final onDuty = vehicle?.status == 'active';

    final activeRides = provider.normalActiveRides;
    final pendingRides = provider.normalPendingRides;
    final completedRides = provider.normalCompletedRides;
    final privateTrip =
        activeRides
            .where(
              (ride) => vehicle != null && ride.assignedVehicleId == vehicle.id,
            )
            .firstOrNull ??
        activeRides.where((ride) => ride.assignedVehicleId == null).firstOrNull;

    final visibleBoard = switch (_boardTab) {
      1 => activeRides,
      2 => pendingRides,
      3 => completedRides,
      _ => [...activeRides, ...pendingRides],
    };

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.action,
          backgroundColor: AppColors.surface,
          onRefresh: () => provider.load(),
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
                title: 'Driver console',
                description: driverName == null
                    ? 'Dispatch command & route board'
                    : 'On shift · $driverName',
                onBack: () => Navigator.maybePop(context),
                actions: StatusBadge(status: onDuty ? 'active' : 'idle'),
              ),
              const SizedBox(height: AppSpacing.lg),

              // ── Vehicle & Duty Command Card ────────────────────────────
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: AppRadius.card,
                  boxShadow: AppShadows.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: AppRadius.all(AppRadius.md),
                          ),
                          child: const Icon(
                            AppIcons.vehicle,
                            size: 20,
                            color: AppColors.signal,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ASSIGNED VEHICLE',
                                style: AppType.eyebrow.copyWith(
                                  color: AppColors.canvas.withValues(alpha: 0.68),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                vehicle?.licensePlate ?? 'No vehicle selected',
                                style: AppType.data.copyWith(
                                  fontSize: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconSquareButton(
                          icon: AppIcons.swap,
                          tooltip: 'Change vehicle',
                          onTap: _openVehiclePicker,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (vehicle != null)
                      Text(
                        'Capacity ${vehicle.capacity} seats · ${_gpsSubtitle(provider)}',
                        style: AppType.caption.copyWith(
                          color: AppColors.canvas.withValues(alpha: 0.78),
                        ),
                      )
                    else if (!provider.isLoading)
                      Text(
                        provider.vehicles.isEmpty
                            ? 'No vehicles registered on this account yet. Contact dispatch.'
                            : 'Select a vehicle using the switch button before going on duty.',
                        style: AppType.caption.copyWith(
                          color: AppColors.canvas.withValues(alpha: 0.78),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: vehicle == null || provider.isBusy
                                ? null
                                : _toggleDuty,
                            icon: provider.isBusy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    onDuty ? AppIcons.close : AppIcons.play,
                                    size: 18,
                                  ),
                            label: Text(
                              onDuty ? 'Go off duty' : 'Go on duty',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: onDuty
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : AppColors.action,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 48),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        IconSquareButton(
                          icon: AppIcons.locate,
                          tooltip: 'Push GPS location',
                          size: 48,
                          loading: provider.isUpdatingLocation,
                          onTap: vehicle == null || provider.isUpdatingLocation
                              ? null
                              : _pushLocation,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // ── Live Workload Stats ────────────────────────────────────
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Active',
                      value: '${activeRides.length}',
                      icon: AppIcons.navigation,
                      accent: AppColors.action,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: MetricTile(
                      label: 'Pending',
                      value: '${pendingRides.length}',
                      icon: AppIcons.clock,
                      accent: pendingRides.isNotEmpty
                          ? AppColors.warning
                          : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: MetricTile(
                      label: 'Done',
                      value: '${completedRides.length}',
                      icon: AppIcons.checkCircle,
                      accent: AppColors.success,
                    ),
                  ),
                ],
              ),

              if (provider.error != null && provider.board.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                StatusBanner(
                  message: provider.error!,
                  tone: AppColors.error,
                  icon: AppIcons.info,
                  trailing: IconSquareButton(
                    icon: AppIcons.close,
                    size: 28,
                    tooltip: 'Dismiss',
                    onTap: provider.clearError,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xl),

              // ── Carpool / Assigned Route / Active Trip Map ─────────────
              if (provider.hasCarpoolRun) ...[
                _CarpoolRunEntry(provider: provider),
                const SizedBox(height: AppSpacing.xl),
              ] else if (provider.assignedRoute != null) ...[
                _AssignedRoutePanel(provider: provider),
                const SizedBox(height: AppSpacing.xl),
              ] else if (privateTrip != null) ...[
                _PrivateTripMapPanel(
                  key: ValueKey(privateTrip.id),
                  ride: privateTrip,
                  provider: provider,
                ),
                const SizedBox(height: AppSpacing.xl),
              ] else if (!provider.isLoading && provider.error == null) ...[
                const SheetHeader(
                  eyebrow: 'Map overview',
                  title: 'Vehicle map',
                  subtitle: 'No route assigned. New trips will appear here.',
                ),
                const SizedBox(height: AppSpacing.sm),
                DriverRouteMap(vehicle: vehicle),
                const SizedBox(height: AppSpacing.xl),
              ],

              // ── Dispatch Board ─────────────────────────────────────────
              SheetHeader(
                eyebrow: 'Dispatch board',
                title: 'Rides to run',
                subtitle: 'Refreshes automatically every 6s',
                trailing: StatusBadge(status: onDuty ? 'active' : 'idle'),
              ),
              const SizedBox(height: AppSpacing.sm),
              SegmentedTabs(
                tabs: _boardTabs,
                activeIndex: _boardTab,
                onChanged: (i) => setState(() => _boardTab = i),
              ),
              const SizedBox(height: AppSpacing.sm),

              if (provider.isLoading && provider.board.isEmpty)
                const SkeletonRows(count: 3, height: 84)
              else if (provider.error != null && provider.board.isEmpty) ...[
                ErrorBanner(message: provider.error!),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Retry',
                  variant: AppButtonVariant.secondary,
                  onPressed: provider.load,
                ),
              ] else if (visibleBoard.isEmpty)
                EmptyState(
                  icon: AppIcons.assignment,
                  title: _boardTab == 0
                      ? 'No rides right now'
                      : 'No ${_boardTabs[_boardTab].toLowerCase()} rides',
                  hint: _boardTab == 0
                      ? 'New bookings appear here. Go on duty and share your position so dispatch can route you.'
                      : 'Switch filter tabs to view other dispatch rides.',
                )
              else
                for (final ride in visibleBoard)
                  _DriverRideCard(
                    ride: ride,
                    busy: provider.isBusy,
                    onAccept: ride.status == 'pending' || ride.status == 'clustered'
                        ? () => _accept(ride)
                        : null,
                    onAdvance: _nextStatus(ride.status) == null
                        ? null
                        : () => _advance(ride, _nextStatus(ride.status)!),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  static String? _nextStatus(String status) {
    switch (status) {
      case 'assigned':
        return 'arriving';
      case 'arriving':
      case 'ready_for_pickup':
        return 'in_progress';
      case 'in_progress':
        return 'completed';
      default:
        return null;
    }
  }
}

class _PrivateTripMapPanel extends StatefulWidget {
  const _PrivateTripMapPanel({
    super.key,
    required this.ride,
    required this.provider,
  });

  final RideRequestRecord ride;
  final DriverProvider provider;

  @override
  State<_PrivateTripMapPanel> createState() => _PrivateTripMapPanelState();
}

class _PrivateTripMapPanelState extends State<_PrivateTripMapPanel> {
  late Future<List<GeoPoint>> _geometry;

  GeoPoint get _pickup => GeoPoint(widget.ride.pickupLat, widget.ride.pickupLng);
  GeoPoint get _dropOff => GeoPoint(widget.ride.destLat, widget.ride.destLng);

  @override
  void initState() {
    super.initState();
    _geometry = _loadGeometry();
  }

  @override
  void didUpdateWidget(covariant _PrivateTripMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.ride;
    final ride = widget.ride;
    if (previous.pickupLat != ride.pickupLat ||
        previous.pickupLng != ride.pickupLng ||
        previous.destLat != ride.destLat ||
        previous.destLng != ride.destLng) {
      _geometry = _loadGeometry();
    }
  }

  Future<List<GeoPoint>> _loadGeometry() =>
      widget.provider.fetchPrivateTripGeometry(_pickup, _dropOff);

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          eyebrow: 'Active private trip',
          title: 'Ride #${ride.id}',
          subtitle: '${ride.pickupLabel} → ${ride.destinationLabel}',
          trailing: StatusBadge(status: ride.status),
        ),
        const SizedBox(height: AppSpacing.sm),
        FutureBuilder<List<GeoPoint>>(
          future: _geometry,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState != ConnectionState.done;
            final points = loading
                ? const <GeoPoint>[]
                : snapshot.data ?? const [];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DriverRouteMap(
                  pickup: _pickup,
                  destination: _dropOff,
                  privateRoute: points,
                  vehicle: widget.provider.myVehicle,
                ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.only(top: AppSpacing.xs),
                    child: Text('Loading road route…'),
                  )
                else if (points.length < 2)
                  TextButton.icon(
                    onPressed: () => setState(() => _geometry = _loadGeometry()),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(AppIcons.refresh, size: 16),
                    label: const Text('Road route unavailable · Retry'),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _AssignedRoutePanel extends StatelessWidget {
  const _AssignedRoutePanel({required this.provider});

  final DriverProvider provider;

  @override
  Widget build(BuildContext context) {
    final route = provider.assignedRoute!;
    final next = provider.nextStop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          eyebrow: 'Assigned route',
          title: 'Your pooled stops',
          subtitle:
              '${route.stops.length} stops · '
              '${(route.distanceMeters / 1000).toStringAsFixed(1)} km pooled',
          trailing: StatusBadge(status: route.problem),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (route.needsReoptimization) ...[
          const ErrorBanner(message: SharedRoute.recalculationWarning),
          const SizedBox(height: AppSpacing.sm),
        ],
        DriverRouteMap(
          key: ValueKey(route.routeId),
          pooledRoute: route,
          vehicle: provider.myVehicle,
          segmentsMode: provider.routeDisplay == RouteDisplayMode.segments,
          nextStopSequence: next?.stop.sequence,
          onToggleSegments: provider.hasSegmentedRoute
              ? provider.toggleRouteDisplay
              : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (route.needsReoptimization)
          const InfoRow(label: 'Navigation', value: 'Waiting for updated route')
        else if (next == null)
          const InfoRow(
            icon: AppIcons.checkCircle,
            label: 'No stops left',
            value: 'Every ride on this route is done.',
          )
        else
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: AppDecor.cardEmphasis(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoRow(
                  icon: AppIcons.navigation,
                  label: 'Next stop',
                  value:
                      'Stop ${next.stop.sequence + 1} · '
                      '${_stopKind(next.stop)} · ${_rideCount(next.stop)}',
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  provider.pendingStopCount > 1
                      ? '${_distanceLabel(next)} · '
                            '${provider.pendingStopCount} stops to go'
                      : '${_distanceLabel(next)} · last stop',
                  style: AppType.small.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _distanceLabel(RouteNextStop next) {
    final metres = next.distanceMeters;
    if (metres == null) return 'Waiting for your position';
    final distance = metres >= 1000
        ? '${(metres / 1000).toStringAsFixed(1)} km'
        : '${(metres / 10).round() * 10} m';
    final minutes = next.minutes;
    return minutes == null ? distance : '$distance · ~$minutes min';
  }

  static String _stopKind(RouteStop stop) => switch (stop.waypointType) {
    'pickup' => 'Pickup',
    'destination' => 'Drop-off',
    'depot' => 'Depot',
    _ => 'Stop',
  };

  static String _rideCount(RouteStop stop) => stop.passengerIds.length == 1
      ? '1 ride'
      : '${stop.passengerIds.length} rides';
}

class _CarpoolRunEntry extends StatelessWidget {
  const _CarpoolRunEntry({required this.provider});

  final DriverProvider provider;

  @override
  Widget build(BuildContext context) {
    final route = provider.assignedRoute!;
    final accepted = provider.carpoolAccepted;
    void open() => Navigator.pushNamed(context, '/carpool-run');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          eyebrow: 'Carpool run',
          title: accepted ? 'Carpool run in progress' : 'New carpool run ready',
          subtitle:
              '${provider.carpoolRiderCount} / ${provider.carpoolCapacity} passengers · '
              '${route.stops.length} stops · '
              '${(route.distanceMeters / 1000).toStringAsFixed(1)} km',
          trailing: StatusBadge(status: accepted ? 'accepted' : 'pending'),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (route.needsReoptimization) ...[
          const ErrorBanner(message: SharedRoute.recalculationWarning),
          const SizedBox(height: AppSpacing.sm),
        ],
        DriverRouteMap(
          key: ValueKey(route.routeId),
          pooledRoute: route,
          vehicle: provider.myVehicle,
          nextStopSequence: provider.nextCarpoolStop?.stop.sequence,
          segmentsMode: provider.routeDisplay == RouteDisplayMode.segments,
          onToggleSegments: provider.hasSegmentedRoute
              ? provider.toggleRouteDisplay
              : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: accepted ? 'Open Carpool Run' : 'Review & accept run',
          icon: AppIcons.route,
          onPressed: open,
        ),
      ],
    );
  }
}

class _DriverRideCard extends StatelessWidget {
  const _DriverRideCard({
    required this.ride,
    required this.busy,
    this.onAccept,
    this.onAdvance,
  });

  final RideRequestRecord ride;
  final bool busy;
  final VoidCallback? onAccept;
  final VoidCallback? onAdvance;

  @override
  Widget build(BuildContext context) {
    final next = switch (ride.status) {
      'assigned' => 'Mark arriving',
      'arriving' || 'ready_for_pickup' => 'Start trip',
      'in_progress' => 'Complete trip',
      _ => null,
    };
    final terminal =
        ride.status == 'completed' || ride.status == 'cancelled';

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      emphasis: !terminal && ride.status != 'pending',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: AppRadius.all(AppRadius.sm),
                ),
                child: Text(
                  '#${ride.id}',
                  style: AppType.data.copyWith(fontSize: 12),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  ride.rideOptionName ?? 'Standard',
                  style: AppType.smallStrong,
                ),
              ),
              StatusBadge(status: ride.status),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          RouteLeg(
            pickup: ride.pickupLabel,
            destination: ride.destinationLabel,
          ),
          if (!terminal && (onAccept != null || (onAdvance != null && next != null))) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                if (ride.rideOptionPrice != null)
                  Expanded(
                    child: Text(
                      ride.rideOptionPrice!,
                      style: AppType.data.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                AppButton(
                  label: onAccept != null ? 'Accept ride' : next!,
                  variant: AppButtonVariant.primary,
                  loading: busy,
                  expand: false,
                  height: 44,
                  onPressed: busy ? null : (onAccept ?? onAdvance),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
