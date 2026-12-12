import 'package:flutter/material.dart';

import '../models/shared_route.dart';
import '../services/driver_service.dart';
import '../services/geocoding_service.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'live_map.dart';

/// Street map and marker key shared by the console and the carpool run.
class DriverRouteMap extends StatefulWidget {
  const DriverRouteMap({
    super.key,
    this.vehicle,
    this.pickup,
    this.destination,
    this.privateRoute = const [],
    this.pooledRoute,
    this.nextStopSequence,
    this.segmentsMode = false,
    this.onToggleSegments,
  });

  final DriverVehicle? vehicle;
  final GeoPoint? pickup;
  final GeoPoint? destination;
  final List<GeoPoint> privateRoute;
  final SharedRoute? pooledRoute;
  final int? nextStopSequence;
  final bool segmentsMode;
  final VoidCallback? onToggleSegments;

  @override
  State<DriverRouteMap> createState() => _DriverRouteMapState();
}

class _DriverRouteMapState extends State<DriverRouteMap> {
  // A drag across the embedded preview scrolls the console until the driver
  // explicitly wants to pan. The preview and camera controls stay mounted.
  bool _exploring = false;

  @override
  Widget build(BuildContext context) {
    final selectedVehicle = widget.vehicle;
    final lat = selectedVehicle?.lat;
    final lng = selectedVehicle?.lng;
    final hasPosition =
        lat != null && lng != null && GeoPoint(lat, lng).isValid;
    final stops = widget.pooledRoute?.stops ?? const [];
    final nextStopSequence = widget.nextStopSequence;

    return Container(
      decoration: AppDecor.card(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => LiveMap(
              driverView: true,
              fullBleed: true,
              interactive: _exploring,
              height: (constraints.maxWidth * 0.8).clamp(264.0, 390.0),
              cameraPadding: const EdgeInsets.fromLTRB(30, 64, 64, 34),
              pickup: widget.pickup,
              destination: widget.destination,
              route:
                  widget.pooledRoute?.navigationGeometry ?? widget.privateRoute,
              routeSegments: widget.pooledRoute?.navigationLegPoints,
              routeStops: stops,
              nextStopSequence: nextStopSequence,
              segmentsMode: widget.segmentsMode,
              vehicles: [
                if (hasPosition)
                  MapVehicle(id: '${selectedVehicle!.id}', lat: lat, lng: lng),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.pickup?.isValid ?? false)
                  const _MapKey(AppIcons.pickup, 'Pickup', AppColors.route),
                if (widget.destination?.isValid ?? false)
                  const _MapKey(
                    Icons.square_rounded,
                    'Drop-off',
                    AppColors.warning,
                  ),
                if (stops.isNotEmpty)
                  const _MapKey(
                    AppIcons.timeline,
                    'Numbered stops',
                    AppColors.route,
                  ),
                if (nextStopSequence != null)
                  _MapKey(
                    AppIcons.navigation,
                    'Next stop: ${nextStopSequence + 1}',
                    AppColors.warning,
                  ),
                _MapKey(
                  AppIcons.car,
                  hasPosition
                      ? 'Your vehicle'
                      : selectedVehicle == null
                      ? 'No vehicle selected'
                      : 'Waiting for vehicle GPS',
                  hasPosition ? AppColors.route : AppColors.textSecondary,
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _exploring = !_exploring),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: Icon(
                    _exploring ? AppIcons.check : AppIcons.map,
                    size: 16,
                  ),
                  label: Text(_exploring ? 'Done exploring' : 'Explore map'),
                ),
                if (widget.onToggleSegments != null)
                  TextButton.icon(
                    onPressed: widget.onToggleSegments,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: Icon(
                      widget.segmentsMode ? AppIcons.route : AppIcons.timeline,
                      size: 16,
                    ),
                    label: Text(
                      widget.segmentsMode ? 'Whole route' : 'Show legs',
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

class _MapKey extends StatelessWidget {
  const _MapKey(this.icon, this.label, this.color);

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 15),
      const SizedBox(width: AppSpacing.xxs),
      Flexible(
        child: Text(
          label,
          style: AppType.caption.copyWith(color: AppColors.textSecondary),
        ),
      ),
    ],
  );
}
