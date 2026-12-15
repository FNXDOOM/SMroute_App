import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/ride_stage.dart';
import '../../models/shared_route.dart';
import '../../providers/payment_provider.dart';
import '../../providers/ride_provider.dart';
import '../../services/geocoding_service.dart';
import '../../services/routing_service.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/carpool_passenger_panel.dart';
import '../../widgets/fare_payment_panel.dart';
import '../../widgets/live_map.dart';
import '../../widgets/ui_kit.dart';

/// Live ride tracking — full-bleed map with route + assigned vehicle and a
/// structured live-status sheet.
class RideConfirmScreen extends StatefulWidget {
  const RideConfirmScreen({super.key});

  @override
  State<RideConfirmScreen> createState() => _RideConfirmScreenState();
}

class _RideConfirmScreenState extends State<RideConfirmScreen> {
  RouteEstimate? _route;
  String _loadedFor = '';
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRoute());
  }

  Future<void> _loadRoute() async {
    final provider = context.read<RideProvider>();
    final ride = provider.activeRideRecord;
    if (ride == null) return;
    final key =
        '${ride.id}:${ride.pickupLat},${ride.pickupLng}:'
        '${ride.destLat},${ride.destLng}:${provider.trafficEnabled}';
    if (key == _loadedFor) return;
    _loadedFor = key;

    final existing = provider.routeEstimate;
    if (existing != null) {
      setState(() => _route = existing);
      return;
    }
    final estimate = await RoutingService.route(
      from: GeoPoint(ride.pickupLat, ride.pickupLng),
      to: GeoPoint(ride.destLat, ride.destLng),
      traffic: provider.trafficEnabled,
    );
    if (!mounted) return;
    setState(() => _route = estimate);
  }

  Future<void> _refreshRide() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await context.read<RideProvider>().refreshActiveRide();
    if (!mounted) return;
    setState(() => _refreshing = false);
  }

  Future<void> _cancel() async {
    final confirmed = await showAppConfirm(
      context,
      title: 'Cancel this ride?',
      message: 'Your driver assignment will be released.',
      confirmLabel: 'Cancel ride',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<RideProvider>();
    final ok = await provider.cancelActiveRide();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Ride cancelled'
                : (provider.error ?? 'Cannot cancel this ride'),
          ),
        ),
      );
  }

  void _home() =>
      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);

  Future<void> _payFare(RideProvider provider) async {
    final ok = await provider.payActiveRideFare();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Payment successful — your fare has been received.'
                : (provider.paymentError ?? 'Payment not completed.'),
          ),
        ),
      );
    if (ok) {
      context.read<PaymentProvider?>()?.loadPaymentData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RideProvider>();
    final ride = provider.activeRideRecord;
    final status = ride?.status ?? '';
    final terminal = RideStages.isTerminal(status);

    if (provider.currentRideId != null && ride == null) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Live tracking',
                  description: 'Loading ride #${provider.currentRideId}…',
                  onBack: () => Navigator.maybePop(context),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SkeletonRows(count: 3, height: 72),
              ],
            ),
          ),
        ),
      );
    }

    if (provider.currentRideId == null || ride == null) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: Column(
              children: [
                PageHeader(
                  title: 'Live tracking',
                  description: 'No active ride right now',
                  onBack: () => Navigator.maybePop(context),
                ),
                const SizedBox(height: AppSpacing.lg),
                EmptyState(
                  icon: AppIcons.navigation,
                  title: 'No active ride',
                  hint: 'Start a booking from Home to track it live here.',
                  action: AppButton(label: 'Back home', onPressed: _home),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final pickup = GeoPoint(ride.pickupLat, ride.pickupLng);
    final destination = GeoPoint(ride.destLat, ride.destLng);
    final route = provider.sharedRoute?.navigationGeometry ??
        _route?.geometry ?? const <GeoPoint>[];
    final vehicle = provider.trackableVehicle;
    final vehicleLat = vehicle?.lat;
    final vehicleLng = vehicle?.lng;
    final hasVehicle = vehicleLat != null && vehicleLng != null;
    final following = provider.isInTransit;
    const sheetFraction = 0.54;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: MapFirstScaffold(
        map: LayoutBuilder(
          builder: (context, constraints) => LiveMap(
            fullBleed: true,
            pickup: pickup,
            destination: destination,
            route: provider.routeNeedsReoptimization ? const [] : route,
            routeSegments: provider.sharedRoute?.navigationLegPoints,
            segmentsMode: provider.routeDisplay == RouteDisplayMode.segments,
            routeStops: provider.sharedRoute?.stops ?? const [],
            mySegmentIndices: provider.sharedRoute?.myLegIndices ?? const [],
            walkRoute: provider.routeNeedsReoptimization
                ? const []
                : provider.pickupWalkRoute,
            onToggleSegments: provider.hasSegmentedRoute
                ? provider.toggleRouteDisplay
                : null,
            bottomControlsInset: constraints.maxHeight * sheetFraction,
            vehicles: hasVehicle
                ? [
                    MapVehicle(
                      id: '${vehicle?.id}',
                      lat: vehicleLat,
                      lng: vehicleLng,
                      label: vehicle?.licensePlate ?? '',
                    ),
                  ]
                : const [],
            vehicleAnimation: provider.vehicleAnimation,
            followVehicle: following,
            initialCenter: pickup,
            attribution: false,
            cameraPadding: EdgeInsets.fromLTRB(
              42, (MediaQuery.paddingOf(context).top + 88).clamp(0.0, constraints.maxHeight * .25),
              42, constraints.maxHeight * sheetFraction + 28,
            ),
          ),
        ),
        topBar: Row(
          children: [
            IconSquareButton(
              icon: AppIcons.back,
              round: true,
              tooltip: 'Back',
              onTap: () => Navigator.maybePop(context),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm + 2,
                  vertical: AppSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppRadius.all(28),
                  boxShadow: AppShadows.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: terminal ? AppColors.success : AppColors.signal,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        RideStages.labelOf(status),
                        style: AppType.smallStrong,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (vehicle != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: AppRadius.all(AppRadius.sm),
                        ),
                        child: Text(
                          vehicle.licensePlate,
                          style: AppType.data.copyWith(
                            fontSize: 12,
                            color: AppColors.action,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            IconSquareButton(
              icon: AppIcons.refresh,
              round: true,
              tooltip: 'Refresh status',
              loading: _refreshing,
              onTap: _refreshRide,
            ),
          ],
        ),
        sheet: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * sheetFraction,
            ),
            child: SheetPanel(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SheetHeader(
                      eyebrow: ride.isShared ? 'Live carpool' : 'Live ride',
                      title: 'Ride #${ride.id}',
                      subtitle:
                          '${ride.rideOptionName ?? 'Standard'} · '
                          '${RideStages.labelOf(status)}',
                      trailing: StatusBadge(status: status),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (ride.isShared)
                      const CarpoolPassengerPanel()
                    else
                      RideStageStepper(
                        stages: RideStages.keys,
                        labels: RideStages.labels,
                        currentIndex: RideStages.indexOf(status),
                      ),
                    const SizedBox(height: AppSpacing.md),

                    // ── Quick telemetry tiles ──────────────────────────────
                    Row(
                      children: [
                        Expanded(
                          child: MetricTile(
                            label: 'Vehicle',
                            value: vehicle != null
                                ? vehicle.licensePlate
                                : (const {
                                        'assigned',
                                        'arriving',
                                        'ready_for_pickup',
                                        'in_progress',
                                      }.contains(status)
                                      ? 'Assigned'
                                      : (provider.vehicleAssignmentTimedOut
                                            ? 'Unavailable'
                                            : 'Assigning')),
                            icon: AppIcons.car,
                            accent: vehicle != null
                                ? AppColors.action
                                : AppColors.textPrimary,
                          ),
                        ),
                        if (_route != null &&
                            !provider.routeNeedsReoptimization) ...[
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: MetricTile(
                              label: 'Distance',
                              value:
                                  '${_route!.distanceKm.toStringAsFixed(1)} km',
                              icon: AppIcons.route,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: MetricTile(
                              label: 'ETA',
                              value: '${_route!.durationMinutes} min',
                              icon: AppIcons.clock,
                              accent: AppColors.action,
                            ),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: RouteLeg(
                        pickup: ride.pickupLabel,
                        destination: ride.destinationLabel,
                      ),
                    ),

                    if (hasVehicle) ...[
                      const SizedBox(height: AppSpacing.xs),
                      InfoRow(
                        icon: AppIcons.locate,
                        label: 'Live GPS',
                        value:
                            '${vehicleLat.toStringAsFixed(4)}, '
                            '${vehicleLng.toStringAsFixed(4)}',
                      ),
                    ] else if (provider.vehicleAnimation?.stopSequence != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      InfoRow(
                        icon: AppIcons.locate,
                        label: 'Simulated location',
                        value: provider.vehicleAnimation!.path.length == 1
                            ? 'At stop' : 'En route',
                      ),
                    ],

                    const SizedBox(height: AppSpacing.lg),
                    if (terminal) ...[
                      if (status == 'completed') ...[
                        FarePaymentPanel(
                          onPay: () => _payFare(provider),
                          ride: ride,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ] else ...[
                        AppButton(
                          label: 'Book another ride',
                          onPressed: _home,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      AppButton(
                        label: 'Back to home',
                        variant: AppButtonVariant.secondary,
                        onPressed: _home,
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: 'Back to home',
                              variant: AppButtonVariant.secondary,
                              onPressed: () => Navigator.maybePop(context),
                            ),
                          ),
                          if (RideStages.isCancellable(status)) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: AppButton(
                                label: 'Cancel ride',
                                variant: AppButtonVariant.secondary,
                                destructive: true,
                                onPressed: _cancel,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
