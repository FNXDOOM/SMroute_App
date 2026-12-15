import 'package:flutter/material.dart';

import '../models/shared_route.dart';
import '../providers/driver_provider.dart';
import '../services/geocoding_service.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'live_map.dart';
import 'ui_kit.dart';

/// One continuous map behind the driver's next action and expandable itinerary.
class DriverRouteMap extends StatefulWidget {
  const DriverRouteMap({
    super.key,
    required this.provider,
    required this.title,
    required this.children,
    this.pickup,
    this.destination,
    this.geometry = const [],
    this.onVehicle,
    this.panelHeight = 270,
  });

  final DriverProvider provider;
  final String title;
  final List<Widget> children;
  final GeoPoint? pickup;
  final GeoPoint? destination;
  final List<GeoPoint> geometry;
  final VoidCallback? onVehicle;
  final double panelHeight;

  @override
  State<DriverRouteMap> createState() => _DriverRouteMapState();
}

class _DriverRouteMapState extends State<DriverRouteMap> {
  final _sheet = DraggableScrollableController();

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final driver = widget.provider;
    final car = driver.myVehicle;
    final position = driver.vehiclePoint;
    final route = driver.assignedRoute;
    final motion = driver.hasCarpoolRun && driver.carpoolAccepted &&
            !driver.routeNeedsReoptimization && car?.id == route?.vehicleId
        ? route?.carpoolMotion
        : null;
    final next = driver.hasCarpoolRun
        ? driver.nextCarpoolStop
        : driver.nextStop;
    final safe = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: LayoutBuilder(
        builder: (context, bounds) {
          final height = bounds.maxHeight;
          final initial = ((widget.panelHeight + safe.bottom) / height).clamp(
            .30,
            .54,
          );
          final collapsed = (100 / height).clamp(.12, .27);
          const expanded = .92;
          return MapFirstScaffold(
            map: ListenableBuilder(
              listenable: _sheet,
              builder: (context, _) {
                final size = _sheet.isAttached ? _sheet.size : initial;
                final inset = height * size;
                // A fully opened itinerary covers the map. Keep its overview
                // stable while scrolling and avoid fitting into a tiny strip.
                final fitBottom = (height * initial + 36).clamp(
                  0.0,
                  height * .57,
                );
                return LiveMap(
                  fullBleed: true,
                  driverView: true,
                  bottomControlsInset: inset,
                  cameraPadding: EdgeInsets.fromLTRB(
                    38,
                    (safe.top + 98).clamp(0.0, height * .28),
                    76,
                    fitBottom,
                  ),
                  pickup: route == null ? widget.pickup : null,
                  destination: route == null ? widget.destination : null,
                  route: route?.navigationGeometry ?? widget.geometry,
                  routeStops: route?.stops ?? const [],
                  routeSegments: route?.navigationLegPoints,
                  nextStopSequence: motion?.stopSequence ?? next?.stop.sequence,
                  vehicleAnimation: motion,
                  segmentsMode:
                      driver.routeDisplay == RouteDisplayMode.segments,
                  onToggleSegments: driver.hasSegmentedRoute
                      ? driver.toggleRouteDisplay
                      : null,
                  vehicles: [
                    if (motion == null && car != null && position != null && position.isValid)
                      MapVehicle(
                        id: '${car.id}',
                        lat: position.lat,
                        lng: position.lng,
                      ),
                  ],
                );
              },
            ),
            topBar: Row(
              children: [
                Material(
                  elevation: 3,
                  shadowColor: AppColors.overlay,
                  color: AppColors.surface,
                  shape: const CircleBorder(),
                  child: BackButton(
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Material(
                    elevation: 3,
                    shadowColor: AppColors.overlay,
                    color: AppColors.surface,
                    borderRadius: AppRadius.all(24),
                    child: InkWell(
                      borderRadius: AppRadius.all(24),
                      onTap: widget.onVehicle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              AppIcons.vehicle,
                              size: 20,
                              color: car?.status == 'active'
                                  ? AppColors.success
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    motion == null ? widget.title : '${widget.title} · Simulation',
                                    style: AppType.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    car?.licensePlate ?? 'Choose vehicle',
                                    style: AppType.data.copyWith(fontSize: 12),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            if (widget.onVehicle != null)
                              const Icon(Icons.expand_more, size: 19),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  elevation: 3,
                  shadowColor: AppColors.overlay,
                  color: AppColors.surface,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Refresh dispatch',
                    onPressed: driver.isLoading ? null : driver.load,
                    icon: const Icon(AppIcons.refresh, size: 19),
                  ),
                ),
              ],
            ),
            sheet: DraggableScrollableSheet(
              controller: _sheet,
              initialChildSize: initial,
              minChildSize: collapsed,
              maxChildSize: expanded,
              snap: true,
              snapSizes: [initial],
              builder: (context, scroll) => DecoratedBox(
                decoration: AppDecor.floating(topOnly: true),
                child: Material(
                  color: Colors.transparent,
                  child: ListView(
                    controller: scroll,
                    padding: EdgeInsets.fromLTRB(20, 0, 20, safe.bottom + 28),
                    children: [
                      Semantics(
                        button: true,
                        label: 'Expand or collapse trip details',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            final target = _sheet.size > initial + .03
                                ? initial
                                : expanded;
                            if (MediaQuery.disableAnimationsOf(context)) {
                              _sheet.jumpTo(target);
                            } else {
                              _sheet.animateTo(
                                target,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          child: const Center(child: SheetGrabber()),
                        ),
                      ),
                      ...widget.children,
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
