import 'package:flutter/material.dart';

import '../models/carpool_stage.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

/// The passenger's carpool progress: current stage callout, smooth progress bar,
/// and 4 readable journey milestones (Matched -> At Stop -> Onboard -> Done).
class CarpoolStageStepper extends StatelessWidget {
  const CarpoolStageStepper({super.key, required this.stage});

  final CarpoolStage stage;

  static const _milestones = ['Matched', 'At stop', 'Onboard', 'Dropped off'];

  int _milestoneIndex(CarpoolStage current) {
    if (current.index >= CarpoolStage.droppedOff.index) return 3;
    if (current.index >= CarpoolStage.boarded.index) return 2;
    if (current.index >= CarpoolStage.driverArriving.index) return 1;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    if (stage == CarpoolStage.cancelled) {
      return const ErrorBanner(message: 'This carpool ride was cancelled.');
    }

    final stages = CarpoolStage.values
        .where((s) => s != CarpoolStage.cancelled)
        .toList();
    final index = stages.indexOf(stage);
    final currentIndex = index == -1 ? stages.length - 1 : index;
    final progress = ((currentIndex + 1) / stages.length)
        .clamp(0.0, 1.0)
        .toDouble();
    final done =
        stage == CarpoolStage.droppedOff || stage == CarpoolStage.completed;
    final activeColor = done ? AppColors.success : AppColors.action;
    final milestone = _milestoneIndex(stage);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.all(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: done ? AppColors.success : AppColors.signal,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text(stage.label, style: AppType.smallStrong)),
              Text(
                '${currentIndex + 1} / ${stages.length}',
                style: AppType.data.copyWith(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ClipRRect(
            borderRadius: AppRadius.all(AppRadius.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.surfaceAlt,
              valueColor: AlwaysStoppedAnimation<Color>(activeColor),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              for (var i = 0; i < _milestones.length; i++)
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: i < milestone || done
                              ? AppColors.success
                              : i == milestone
                              ? AppColors.action
                              : AppColors.surfaceAlt,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: i < milestone || done
                            ? const Icon(
                                AppIcons.check,
                                size: 12,
                                color: AppColors.onAction,
                              )
                            : Text(
                                '${i + 1}',
                                style: AppType.badge.copyWith(
                                  fontSize: 10,
                                  color: i == milestone
                                      ? AppColors.onAction
                                      : AppColors.textSubtle,
                                ),
                              ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _milestones[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppType.caption.copyWith(
                          fontSize: 11,
                          fontWeight: i == milestone
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: i == milestone
                              ? AppColors.action
                              : i < milestone
                              ? AppColors.textPrimary
                              : AppColors.textSubtle,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
