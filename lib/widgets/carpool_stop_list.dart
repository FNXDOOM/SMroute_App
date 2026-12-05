import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

/// One ordered stop of a carpool route, ready to render.
class CarpoolStopRow {
  const CarpoolStopRow({
    required this.sequence,
    required this.waypointType,
    required this.riders,
    this.walkMeters,
    this.isNext = false,
    this.isMine = false,
    this.trailing,
    this.extraContent,
  });

  final int sequence;

  /// `depot` | `pickup` | `destination`.
  final String waypointType;

  /// Ride ids served at this stop (empty on the passenger's own view).
  final List<int> riders;

  /// Walking distance each rider at this pickup walks, when known.
  final double? walkMeters;

  /// The stop the driver should head to next (drawn in the amber signal).
  final bool isNext;

  /// Highlighted as the passenger's own boarding/drop-off stop.
  final bool isMine;

  /// Optional right-side badge or action widget.
  final Widget? trailing;

  /// Optional per-rider action widgets rendered inside the stop card/row.
  final Widget? extraContent;

  bool get isPickup => waypointType == 'pickup';
  bool get isDestination => waypointType == 'destination';
  bool get isDepot => waypointType == 'depot';

  String get kindLabel => switch (waypointType) {
    'pickup' => 'Pickup',
    'destination' => 'Drop-off',
    'depot' => 'Depot',
    _ => 'Stop',
  };
}

/// The ordered pickup and drop-off stops of a carpool run, connected along the
/// Blue Lane route spine.
class CarpoolStopList extends StatelessWidget {
  const CarpoolStopList({
    super.key,
    required this.rows,
    this.riderLabel,
    this.riderStatus,
    this.emptyHint,
  });

  final List<CarpoolStopRow> rows;

  /// Masks a ride id for display; null hides rider labels entirely.
  final String Function(int rideId)? riderLabel;

  /// The rider's stage label, shown next to their id on the driver's view.
  final String Function(int rideId)? riderStatus;
  final String? emptyHint;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return EmptyState(
        icon: AppIcons.route,
        title: 'Stops are being planned',
        hint: emptyHint ?? 'The ordered stops appear once the run is optimized.',
        compact: true,
      );
    }
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          _StopTimelineItem(
            row: rows[i],
            isLast: i == rows.length - 1,
            riderLabel: riderLabel,
            riderStatus: riderStatus,
          ),
      ],
    );
  }
}

class _StopTimelineItem extends StatelessWidget {
  const _StopTimelineItem({
    required this.row,
    required this.isLast,
    this.riderLabel,
    this.riderStatus,
  });

  final CarpoolStopRow row;
  final bool isLast;
  final String Function(int rideId)? riderLabel;
  final String Function(int rideId)? riderStatus;

  @override
  Widget build(BuildContext context) {
    final accent = row.isNext || row.isMine;
    final details = <String>[];
    if (riderLabel != null && row.riders.isNotEmpty) {
      details.add(
        row.riders.map((id) {
          final status = riderStatus?.call(id);
          return status == null ? riderLabel!(id) : '${riderLabel!(id)} · $status';
        }).join(', '),
      );
    }
    if (row.isPickup && row.walkMeters != null) {
      details.add('Walk ${_metres(row.walkMeters!)}');
    }
    if (row.isNext) {
      details.add('Next stop');
    } else if (row.isMine) {
      details.add('Your stop');
    }

    final markerBg = row.isNext
        ? AppColors.signal
        : row.isMine
        ? AppColors.action
        : row.isDestination
        ? AppColors.paper
        : AppColors.surfaceAlt;
    final markerFg = row.isNext
        ? AppColors.onSignal
        : (row.isMine || row.isDestination)
        ? AppColors.onAction
        : AppColors.muted;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: markerBg,
                    shape: row.isDestination
                        ? BoxShape.rectangle
                        : BoxShape.circle,
                    borderRadius: row.isDestination
                        ? AppRadius.all(AppRadius.sm)
                        : null,
                    border: Border.all(
                      color: row.isNext
                          ? AppColors.signal
                          : row.isMine
                          ? AppColors.action
                          : AppColors.border,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${row.sequence + 1}',
                    style: AppType.badge.copyWith(color: markerFg),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Container(
              margin: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.xs),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: accent ? AppColors.surfaceAlt : AppColors.surface,
                borderRadius: AppRadius.all(AppRadius.lg),
                border: Border.all(
                  color: row.isNext
                      ? AppColors.signal
                      : row.isMine
                      ? AppColors.action
                      : AppColors.border,
                  width: accent ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.kindLabel,
                          style: AppType.smallStrong.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (row.trailing != null) row.trailing!,
                      if (row.trailing == null && row.isNext)
                        const StatusBadge(status: 'arriving'),
                    ],
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      details.join(' · '),
                      style: AppType.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (row.extraContent != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    row.extraContent!,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _metres(double metres) {
    if (metres >= 1000) return '${(metres / 1000).toStringAsFixed(1)} km';
    return '${(metres / 10).round() * 10} m';
  }
}
