import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:provider/provider.dart';

import '../../models/mock_data.dart';
import '../../models/ride_request_record.dart';
import '../../models/ride_stage.dart';
import '../../models/shared_route.dart';
import '../../providers/auth_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/payment_provider.dart';
import '../../providers/ride_provider.dart';
import '../../services/geocoding_service.dart';
import '../../services/location_service.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/bottom_nav_bar.dart';
import '../../widgets/carpool_passenger_panel.dart';
import '../../widgets/fare_payment_panel.dart';
import '../../widgets/live_map.dart';
import '../../widgets/ride_option_card.dart';
import '../../widgets/ui_kit.dart';

/// Home — map-first passenger booking & live-ride hub.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _destController = TextEditingController();
  final FocusNode _destFocus = FocusNode();

  DateTime? _lastBackAt;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  bool _suggesting = false;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<RideProvider>();
      if (provider.selectedOption == null) {
        provider.selectOption(MockData.rideOptions.first);
      }
      context.read<NotificationProvider>().loadNotifications(
        connectRealtime: true,
      );
      provider.loadMyRides(silent: true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _destController.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  void _snack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.error : AppColors.surface,
        ),
      );
  }

  void _onDestinationChanged(String value) {
    final provider = context.read<RideProvider>();
    provider.setDestination(value);
    _debounce?.cancel();

    if (value.trim().length < 3) {
      if (_suggestions.isNotEmpty || _suggesting) {
        setState(() {
          _suggestions = const [];
          _suggesting = false;
        });
      }
      return;
    }

    setState(() => _suggesting = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final results = await provider.suggestPlaces(value.trim());
      if (!mounted || _destController.text.trim() != value.trim()) return;
      setState(() {
        _suggestions = results;
        _suggesting = false;
      });
    });
  }

  void _chooseDestination(PlaceSuggestion place) {
    context.read<RideProvider>().setDestinationPoint(place);
    _destController.text = place.label;
    _destController.selection = TextSelection.collapsed(
      offset: place.label.length,
    );
    _destFocus.unfocus();
    setState(() => _suggestions = const []);
  }

  Future<void> _useGps() async {
    setState(() => _locating = true);
    final result = await LocationService.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);

    if (result.ok && result.point != null) {
      context.read<RideProvider>().setPickup(
        point: result.point!,
        label: result.label ?? 'Current location',
      );
      return;
    }
    _snack(
      result.error ?? 'Unable to determine your current location.',
      isError: true,
    );
  }

  Future<void> _openPicker(String field) async {
    _destFocus.unfocus();
    setState(() => _suggestions = const []);
    await Navigator.pushNamed(context, '/ride-select', arguments: field);
    if (!mounted) return;
    final destination = context.read<RideProvider>().destination;
    if (destination != null && destination != _destController.text) {
      _destController.text = destination;
      _destController.selection = TextSelection.collapsed(
        offset: destination.length,
      );
    }
  }

  Future<void> _resolveDestination() async {
    final provider = context.read<RideProvider>();
    _destFocus.unfocus();
    final text = _destController.text.trim();
    if (provider.isBooking || provider.destinationPoint != null || text.isEmpty) {
      return;
    }
    final place = await provider.searchPlace(text);
    if (!mounted || provider.isBooking || _destController.text.trim() != text) return;
    if (place == null) {
      _snack('Could not find "$text". Try a nearby landmark.', isError: true);
      return;
    }
    _chooseDestination(place);
  }

  Future<void> _requestRide() async {
    final provider = context.read<RideProvider>();
    if (provider.isBooking || provider.hasActiveRide) return;
    _destFocus.unfocus();
    if (!provider.pickupConfirmed) {
      await _openPicker('pickup');
      return;
    }
    // The provider guards submission before the first asynchronous lookup.
    final ok = await provider.confirmBooking();
    if (!mounted) return;
    if (ok) {
      setState(() => _suggestions = const []);
      _snack(
        provider.isShared
            ? 'Ride requested! Matching nearby carpool riders…'
            : 'Private ride requested! Notifying nearby drivers…',
      );
    } else {
      _snack(
        provider.error ?? 'Booking failed. Please try again.',
        isError: true,
      );
    }
  }

  Future<void> _cancelRide() async {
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
    _snack(
      ok ? 'Ride cancelled' : (provider.error ?? 'Cannot cancel this ride'),
      isError: !ok,
    );
  }

  Future<void> _payActiveRide() async {
    final provider = context.read<RideProvider>();
    final ok = await provider.payActiveRideFare();
    if (!mounted) return;
    _snack(
      ok
          ? 'Payment successful — your fare has been received.'
          : (provider.paymentError ?? 'Payment not completed'),
      isError: !ok,
    );
    if (ok) {
      context.read<PaymentProvider?>()?.loadPaymentData();
    }
  }

  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  void _go(String route) {
    Navigator.popUntil(context, (route) => route.isFirst);
    if (route != '/') {
      Navigator.pushNamed(context, route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firstName = context.select<AuthProvider, String>(
      (a) => a.currentUser?.firstName ?? 'Rider',
    );
    final canDrive = context.select<AuthProvider, bool>(
      (a) => a.currentUser?.canDrive ?? false,
    );
    final notifCount = context.select<NotificationProvider, int>(
      (n) => n.unreadCount,
    );
    final provider = context.watch<RideProvider>();
    final active = provider.activeRideRecord;
    final hasRide = provider.currentRideId != null;
    final sheetFraction = hasRide ? 0.56 : 0.52;

    final pickupPoint =
        provider.pickupPoint ??
        (active == null ? null : GeoPoint(active.pickupLat, active.pickupLng));
    final destPoint =
        provider.destinationPoint ??
        (active == null ? null : GeoPoint(active.destLat, active.destLng));
    final vehicle = provider.trackableVehicle;
    final hasVehicle = vehicle?.lat != null && vehicle?.lng != null;

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackAt == null ||
            now.difference(_lastBackAt!) > const Duration(seconds: 2)) {
          _lastBackAt = now;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Press back again to exit Smroute'),
                duration: Duration(seconds: 2),
              ),
            );
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: Column(
          children: [
            Expanded(
              child: MapFirstScaffold(
                map: LayoutBuilder(
                  builder: (context, constraints) => LiveMap(
                    fullBleed: true,
                    pickup: pickupPoint,
                    destination: destPoint,
                    route: provider.routeNeedsReoptimization
                        ? const []
                        : provider.routeEstimate?.geometry ?? const [],
                    routeSegments: provider.sharedRoute?.navigationLegPoints,
                    segmentsMode:
                        provider.routeDisplay == RouteDisplayMode.segments,
                    routeStops: provider.sharedRoute?.stops ?? const [],
                    mySegmentIndices:
                        provider.sharedRoute?.myLegIndices ?? const [],
                    walkRoute: provider.routeNeedsReoptimization
                        ? const []
                        : provider.pickupWalkRoute,
                    onToggleSegments: provider.hasSegmentedRoute
                        ? provider.toggleRouteDisplay
                        : null,
                    onLocate: hasRide ? null : _useGps,
                    locating: _locating,
                    bottomControlsInset: constraints.maxHeight * sheetFraction,
                    vehicles: hasVehicle
                        ? [
                            MapVehicle(
                              id: '${vehicle!.id}',
                              lat: vehicle.lat!,
                              lng: vehicle.lng!,
                              label: vehicle.licensePlate,
                            ),
                          ]
                        : const [],
                    vehicleAnimation: provider.vehicleAnimation,
                    initialCenter:
                        pickupPoint ?? GeocodingService.defaultPickup,
                    attribution: false,
                    cameraPadding: const EdgeInsets.fromLTRB(48, 132, 48, 300),
                  ),
                ),
                topBar: _MapTopBar(
                  greeting: _greeting(),
                  firstName: firstName.isEmpty ? 'Rider' : firstName,
                  notifCount: notifCount,
                  canDrive: canDrive,
                  onDriverConsole: () => _go('/driver'),
                  onInbox: () => _go('/inbox'),
                  onProfile: () => _go('/profile'),
                ),
                sheet: AppDraggableSheet(
                  initialSize: sheetFraction,
                  builder: (context, controller) => ListView(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      0,
                      AppSpacing.gutter,
                      AppSpacing.gutter,
                    ),
                    children: [
                      if (canDrive) ...[
                        _DriverModeStrip(onOpen: () => _go('/driver')),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (hasRide) ...[
                        _ActiveRidePanel(
                          provider: provider,
                          ride: active,
                          onTrack: () =>
                              Navigator.pushNamed(context, '/ride-confirm'),
                          onCancel: _cancelRide,
                          onDismiss: provider.dismissActiveRide,
                          onPay: _payActiveRide,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      if (!hasRide) ...[
                        const SheetHeader(
                          eyebrow: 'Request a ride',
                          title: 'Where to?',
                          subtitle: 'Upfront tiers · Pooled or private · Live GPS',
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Unified pickup → destination spine card ────────
                        _RoutePlannerCard(
                          pickupLabel: provider.pickupLabel,
                          pickupConfirmed: provider.pickupConfirmed,
                          locating: _locating,
                          destController: _destController,
                          destFocus: _destFocus,
                          onUseGps: _useGps,
                          onPickPickup: () => _openPicker('pickup'),
                          onPickDestination: () => _openPicker('destination'),
                          onDestinationChanged: _onDestinationChanged,
                          onDestinationSubmitted: _resolveDestination,
                          onClearDestination: () {
                            _destController.clear();
                            context.read<RideProvider>().setDestination('');
                            setState(() => _suggestions = const []);
                          },
                        ),

                        // Autocomplete suggestions
                        AnimatedSize(
                          duration: AppMotion.base,
                          curve: AppMotion.enter,
                          alignment: Alignment.topCenter,
                          child: _suggesting
                              ? const Padding(
                                  padding: EdgeInsets.only(top: AppSpacing.sm),
                                  child: SkeletonRows(count: 2, height: 52),
                                )
                              : _suggestions.isEmpty
                              ? const SizedBox.shrink()
                              : Container(
                                  margin: const EdgeInsets.only(
                                    top: AppSpacing.xs,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                    vertical: AppSpacing.xxs,
                                  ),
                                  decoration: AppDecor.card(),
                                  child: Column(
                                    children: [
                                      for (final place in _suggestions.take(5))
                                        PlaceSuggestionTile(
                                          title: place.label
                                              .split(',')
                                              .first
                                              .trim(),
                                          subtitle: place.label,
                                          onTap: () =>
                                              _chooseDestination(place),
                                        ),
                                    ],
                                  ),
                                ),
                        ),

                        // Route estimate + live traffic
                        AnimatedSize(
                          duration: AppMotion.base,
                          curve: AppMotion.enter,
                          alignment: Alignment.topCenter,
                          child: _routeSection(provider),
                        ),

                        const SizedBox(height: AppSpacing.md),
                        const SectionLabel('Ride mode'),
                        const SizedBox(height: AppSpacing.xs),
                        SegmentedTabs(
                          tabs: const ['Normal', 'Carpool'],
                          activeIndex: provider.isShared ? 1 : 0,
                          onChanged: (i) => provider.setIsShared(i == 1),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        StatusBanner(
                          message: provider.isShared
                              ? 'Carpool: shared virtual pickup stops, optimized route.'
                              : 'Normal: direct door-to-door private pickup.',
                          tone: provider.isShared
                              ? AppColors.action
                              : AppColors.textSecondary,
                          icon: provider.isShared
                              ? AppIcons.pool
                              : AppIcons.person,
                        ),

                        const SizedBox(height: AppSpacing.md),
                        const SectionLabel('Choose a ride'),
                        const SizedBox(height: AppSpacing.sm),
                        for (final option in MockData.rideOptions)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xs,
                            ),
                            child: RideOptionCard(
                              ride: option,
                              isSelected:
                                  provider.selectedOption?.id == option.id,
                              onTap: () => provider.selectOption(option),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.sm),
                        if (provider.error != null) ...[
                          ErrorBanner(message: provider.error!),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        AppButton(
                          label: !provider.pickupConfirmed
                              ? 'Choose pickup'
                              : provider.selectedOption == null
                              ? 'Request ride'
                              : 'Request ${provider.selectedOption!.name}',
                          icon: AppIcons.route,
                          loading: provider.isBooking,
                          onPressed: _requestRide,
                        ),
                      ],

                      const SizedBox(height: AppSpacing.xl),

                      // ── Recent rides ───────────────────────────────────
                      Row(
                        children: [
                          Expanded(
                            child: Text('Recent rides', style: AppType.title),
                          ),
                          TextButton(
                            onPressed: () => _go('/trips'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs,
                              ),
                              foregroundColor: AppColors.action,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'View all',
                                  style: AppType.caption.copyWith(
                                    color: AppColors.action,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const AppIcon(
                                  AppIcons.forward,
                                  size: 16,
                                  color: AppColors.action,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      if (provider.isLoadingRides && provider.myRides.isEmpty)
                        const SkeletonRows(count: 3, height: 58)
                      else if (provider.myRides.isEmpty)
                        const EmptyState(
                          compact: true,
                          icon: AppIcons.pickup,
                          title: 'No rides yet',
                          hint:
                              'Your recent bookings will appear here once you '
                              'request your first ride.',
                        )
                      else
                        for (final ride in provider.myRides.take(3))
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xs,
                            ),
                            child: _TripRow(
                              ride: ride,
                              onTap: () => _go('/trips'),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            BottomNavBar(
              activeTab: 'home',
              onHome: () {},
              onTrips: () => _go('/trips'),
              onInbox: () => _go('/inbox'),
              onAccount: () => _go('/profile'),
              notifCount: notifCount,
            ),
          ],
        ),
      ),
    );
  }

  Widget _routeSection(RideProvider provider) {
    final estimate = provider.routeEstimate;
    final hasDestination = provider.destinationPoint != null;

    return Column(
      children: [
        if (provider.isLoadingRoute && hasDestination)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.sm),
            child: SkeletonRows(count: 1, height: 48, gap: 0),
          )
        else if (estimate != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: MetricTile(
                    label: 'Distance',
                    value: '${estimate.distanceKm.toStringAsFixed(1)} km',
                    icon: AppIcons.route,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: MetricTile(
                    label: 'Estimated ETA',
                    value: '${estimate.durationMinutes} min',
                    icon: AppIcons.clock,
                    accent: AppColors.action,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xxs,
          ),
          decoration: AppDecor.flatRow(),
          child: Row(
            children: [
              const Icon(
                AppIcons.navigation,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Use live traffic for route and ETA',
                  style: AppType.caption.copyWith(color: AppColors.textPrimary),
                ),
              ),
              Switch(
                value: provider.trafficEnabled,
                onChanged: provider.setTrafficEnabled,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MapTopBar extends StatelessWidget {
  const _MapTopBar({
    required this.greeting,
    required this.firstName,
    required this.notifCount,
    required this.canDrive,
    required this.onDriverConsole,
    required this.onInbox,
    required this.onProfile,
  });

  final String greeting;
  final String firstName;
  final int notifCount;
  final bool canDrive;
  final VoidCallback onDriverConsole;
  final VoidCallback onInbox;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.all(AppRadius.md),
              border: Border.all(color: AppColors.border),
              boxShadow: AppShadows.sm,
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.action,
                    borderRadius: AppRadius.all(AppRadius.sm),
                  ),
                  child: const Icon(
                    AppIcons.route,
                    size: 16,
                    color: AppColors.onAction,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SectionLabel(greeting),
                      Text(
                        firstName,
                        style: AppType.title.copyWith(fontSize: 16),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (canDrive) ...[
          const SizedBox(width: AppSpacing.xs),
          IconSquareButton(
            icon: AppIcons.vehicle,
            tooltip: 'Driver console',
            color: AppColors.action,
            onTap: onDriverConsole,
          ),
        ],
        const SizedBox(width: AppSpacing.xs),
        IconSquareButton(
          icon: AppIcons.inbox,
          tooltip: 'Inbox',
          badgeCount: notifCount,
          onTap: onInbox,
        ),
        const SizedBox(width: AppSpacing.xs),
        PressableScale(
          onTap: onProfile,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.paper,
              borderRadius: AppRadius.all(AppRadius.md),
              boxShadow: AppShadows.sm,
            ),
            alignment: Alignment.center,
            child: Text(
              firstName.isEmpty ? 'R' : firstName[0].toUpperCase(),
              style: AppType.title.copyWith(color: AppColors.ink),
            ),
          ),
        ),
      ],
    );
  }
}

class _DriverModeStrip extends StatelessWidget {
  const _DriverModeStrip({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: AppDecor.infoRow(),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.action,
              borderRadius: AppRadius.all(AppRadius.md),
            ),
            child: const Icon(
              AppIcons.vehicle,
              size: 18,
              color: AppColors.onAction,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Driver mode available', style: AppType.smallStrong),
                Text(
                  'Accept rides & manage carpool runs',
                  style: AppType.caption.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          AppButton(
            label: 'Open console',
            variant: AppButtonVariant.secondary,
            expand: false,
            height: 40,
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}

class _RoutePlannerCard extends StatelessWidget {
  const _RoutePlannerCard({
    required this.pickupLabel,
    required this.pickupConfirmed,
    required this.locating,
    required this.destController,
    required this.destFocus,
    required this.onUseGps,
    required this.onPickPickup,
    required this.onPickDestination,
    required this.onDestinationChanged,
    required this.onDestinationSubmitted,
    required this.onClearDestination,
  });

  final String pickupLabel;
  final bool pickupConfirmed;
  final bool locating;
  final TextEditingController destController;
  final FocusNode destFocus;
  final VoidCallback onUseGps;
  final VoidCallback onPickPickup;
  final VoidCallback onPickDestination;
  final ValueChanged<String> onDestinationChanged;
  final VoidCallback onDestinationSubmitted;
  final VoidCallback onClearDestination;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PlaceMark(marker: PlaceMarker.dot, size: 16),
              Container(
                width: 2,
                height: 36,
                margin: const EdgeInsets.symmetric(vertical: 4),
                color: AppColors.border,
              ),
              const PlaceMark(marker: PlaceMarker.square, size: 16),
            ],
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              children: [
                // Pickup row
                InkWell(
                  onTap: onPickPickup,
                  borderRadius: AppRadius.field,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: AppRadius.field,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            pickupConfirmed
                                ? pickupLabel
                                : 'Choose pickup · $pickupLabel',
                            style: AppType.small.copyWith(
                              color: pickupConfirmed
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontWeight: pickupConfirmed
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconSquareButton(
                          icon: AppIcons.locate,
                          size: 34,
                          loading: locating,
                          tooltip: 'Use GPS',
                          color: pickupConfirmed
                              ? AppColors.action
                              : AppColors.textSecondary,
                          onTap: onUseGps,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                // Destination input row
                Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.only(left: AppSpacing.sm, right: 6),
                  decoration: AppDecor.field(),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: destController,
                          focusNode: destFocus,
                          onChanged: onDestinationChanged,
                          onSubmitted: (_) => onDestinationSubmitted(),
                          style: AppType.small.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.sm + 2,
                            ),
                            hintText: 'Where to?',
                            hintStyle: AppType.small.copyWith(
                              color: AppColors.textDisabled,
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: destController,
                        builder: (context, value, _) => value.text.isEmpty
                            ? const SizedBox.shrink()
                            : IconSquareButton(
                                icon: AppIcons.close,
                                size: 34,
                                tooltip: 'Clear',
                                onTap: onClearDestination,
                              ),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      IconSquareButton(
                        icon: AppIcons.map,
                        size: 34,
                        tooltip: 'Choose on map',
                        color: AppColors.action,
                        onTap: onPickDestination,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveRidePanel extends StatelessWidget {
  const _ActiveRidePanel({
    required this.provider,
    required this.ride,
    required this.onTrack,
    required this.onCancel,
    required this.onDismiss,
    required this.onPay,
  });

  final RideProvider provider;
  final RideRequestRecord? ride;
  final VoidCallback onTrack;
  final VoidCallback onCancel;
  final VoidCallback onDismiss;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final status = ride?.status ?? 'pending';
    final terminal = RideStages.isTerminal(status);
    final vehicle = provider.assignedVehicle;

    if (terminal) {
      final completed = status == 'completed';
      return AppCard(
        emphasis: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionLabel('Trip summary'),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        completed ? 'Ride completed' : 'Ride cancelled',
                        style: AppType.title,
                      ),
                    ],
                  ),
                ),
                StatusBadge(status: status),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              completed
                  ? 'Thanks for riding with Smroute. Settle your fare below.'
                  : 'No charge was made for this ride.',
              style: AppType.caption.copyWith(color: AppColors.textSecondary),
            ),
            if (ride != null) ...[
              const SizedBox(height: AppSpacing.md),
              RouteLeg(
                pickup: ride!.pickupLabel,
                destination: ride!.destinationLabel,
              ),
            ],
            if (completed) ...[
              const SizedBox(height: AppSpacing.md),
              FarePaymentPanel(onPay: onPay, ride: ride),
            ],
            const SizedBox(height: AppSpacing.md),
            if (completed) ...[
              AppButton(
                label: 'View live receipt & details',
                variant: AppButtonVariant.secondary,
                icon: AppIcons.trips,
                onPressed: onTrack,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            AppButton(
              label: 'Dismiss · Book new ride',
              variant: completed
                  ? AppButtonVariant.ghost
                  : AppButtonVariant.primary,
              onPressed: onDismiss,
            ),
          ],
        ),
      );
    }

    const driverAssigned = {'assigned', 'arriving', 'in_progress'};
    final vehicleLabel = vehicle != null
        ? vehicle.licensePlate
        : driverAssigned.contains(status)
        ? 'Driver assigned'
        : (provider.vehicleAssignmentTimedOut
              ? 'Not available for this ride'
              : 'Assigning a vehicle…');

    return AppCard(
      emphasis: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionLabel('Active booking'),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      ride == null
                          ? 'Your ride'
                          : 'Ride #${ride!.id} · '
                                '${ride!.rideOptionName ?? 'SwiftX'}',
                      style: AppType.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (ride != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Row(
                        children: [
                          Icon(
                            ride!.isShared
                                ? AppIcons.pool
                                : AppIcons.person,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            ride!.isShared ? 'Carpool' : 'Private ride',
                            style: AppType.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              StatusBadge(status: status),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (ride?.isShared == true)
            const CarpoolPassengerPanel()
          else
            RideStageStepper(
              stages: RideStages.keys,
              labels: RideStages.labels,
              currentIndex: RideStages.indexOf(status),
            ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: AppDecor.infoRow(),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.action,
                    borderRadius: AppRadius.all(AppRadius.md),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    vehicle == null ? AppIcons.car : AppIcons.vehicle,
                    size: 20,
                    color: AppColors.onAction,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vehicle == null ? 'Dispatch status' : vehicle.licensePlate,
                        style: vehicle == null
                            ? AppType.smallStrong
                            : AppType.data,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        vehicle == null
                            ? vehicleLabel
                            : RideStages.labelOf(status),
                        style: AppType.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (ride?.rideOptionPrice != null)
                  Text(
                    ride!.rideOptionPrice!,
                    style: AppType.data.copyWith(color: AppColors.action),
                  ),
              ],
            ),
          ),
          if (ride != null) ...[
            const SizedBox(height: AppSpacing.md),
            RouteLeg(
              pickup: ride!.pickupLabel,
              destination: ride!.destinationLabel,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          FarePaymentPanel(onPay: onPay, ride: ride),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Track live',
                  icon: AppIcons.navigation,
                  onPressed: onTrack,
                ),
              ),
              if (status != 'in_progress') ...[
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: AppButton(
                    label: 'Cancel',
                    variant: AppButtonVariant.secondary,
                    destructive: true,
                    onPressed: onCancel,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.ride, required this.onTap});

  final RideRequestRecord ride;
  final VoidCallback onTap;

  static String _time(DateTime? t) {
    if (t == null) return '';
    final local = t.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: AppRadius.all(AppRadius.md),
            ),
            child: Icon(
              ride.isShared ? AppIcons.pool : AppIcons.car,
              size: 18,
              color: AppColors.action,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ride.destinationLabel,
                  style: AppType.smallStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    ride.rideOptionName ?? 'SwiftX',
                    if (ride.requestTime != null) _time(ride.requestTime),
                  ].join(' · '),
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          StatusBadge(status: ride.status),
        ],
      ),
    );
  }
}
