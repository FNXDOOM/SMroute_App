import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/carpool_stage.dart';
import '../models/shared_route.dart';
import '../providers/ride_provider.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'carpool_stage_stepper.dart';
import 'carpool_stop_list.dart';
import 'ui_kit.dart';

/// The passenger's carpool panel: where the ride sits in the carpool lifecycle,
/// the assigned pickup stop with its walking distance, and the confirm action.
///
/// Renders nothing for a private ride — the normal ride panel already covers it.
class CarpoolPassengerPanel extends StatelessWidget {
  const CarpoolPassengerPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RideProvider>();
    final stage = provider.carpoolStage;
    if (stage == null) return const SizedBox.shrink();

    final stop = provider.myPickupStop;
    final route = provider.sharedRoute;
    final pickupStops = route?.stops.where((s) => s.isPickup).length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeader(eyebrow: 'Carpool', title: 'Your carpool ride'),
        const SizedBox(height: AppSpacing.sm),
        CarpoolStageStepper(stage: stage),
        if (route?.needsReoptimization ?? false) ...[
          const SizedBox(height: AppSpacing.sm),
          const ErrorBanner(message: SharedRoute.recalculationWarning),
        ],
        if (stop != null) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: AppDecor.cardEmphasis(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.action,
                        borderRadius: AppRadius.all(AppRadius.md),
                      ),
                      child: const Icon(
                        AppIcons.walk,
                        size: 18,
                        color: AppColors.onAction,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionLabel('Assigned pickup stop'),
                          const SizedBox(height: 2),
                          Text(
                            provider.pickupWalkMeters == null
                                ? '${stop.point.lat.toStringAsFixed(4)}, '
                                      '${stop.point.lng.toStringAsFixed(4)}'
                                : '${_metres(provider.pickupWalkMeters!)} walk from pickup',
                            style: AppType.smallStrong,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: AppRadius.all(AppRadius.sm),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        'STOP ${stop.sequence + 1}',
                        style: AppType.badge.copyWith(color: AppColors.action),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                InfoRow(
                  icon: AppIcons.pool,
                  label: 'Shared pickup stops',
                  value: pickupStops == 1
                      ? '1 pickup stop'
                      : '$pickupStops pickup stops',
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: _confirmLabel(stage),
                  icon: AppIcons.checkCircle,
                  loading: provider.isConfirmingPickupStop,
                  onPressed:
                      provider.canConfirmPickupStop &&
                          !provider.isConfirmingPickupStop
                      ? () => _confirm(context, provider)
                      : null,
                ),
              ],
            ),
          ),
        ],
        if (route != null && route.stops.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionLabel('Stops on your route'),
          const SizedBox(height: AppSpacing.xs),
          CarpoolStopList(
            rows: [
              for (final s in route.stops)
                CarpoolStopRow(
                  sequence: s.sequence,
                  waypointType: s.waypointType,
                  // Other riders stay private on the passenger view.
                  riders: const [],
                  isMine: s.isMine,
                  walkMeters: s.isMine && s.isPickup ? s.walkMeters : null,
                ),
            ],
            emptyHint: 'The pooled stops appear once your route is optimized.',
          ),
        ],
      ],
    );
  }

  static String _confirmLabel(CarpoolStage stage) {
    if (stage.index >= CarpoolStage.passengerConfirmed.index) {
      return 'Pickup stop confirmed';
    }
    if (stage.canConfirmPickupStop) return "I'm at the pickup stop";
    return 'Confirm when driver approaches stop';
  }

  Future<void> _confirm(BuildContext context, RideProvider provider) async {
    final ok = await provider.confirmAtPickupStop();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? "You're at the pickup stop"
                : (provider.error ?? 'Could not confirm your arrival'),
          ),
        ),
      );
  }

  static String _metres(double metres) {
    if (metres >= 1000) return '${(metres / 1000).toStringAsFixed(1)} km';
    return '${(metres / 10).round() * 10} m';
  }
}
