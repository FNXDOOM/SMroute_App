import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/ride_request_record.dart';
import '../providers/ride_provider.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

/// Shared Razorpay checkout gateway card: shows server-computed fare state,
/// live gateway step progress, and status reconciliation before retry.
class FarePaymentPanel extends StatelessWidget {
  const FarePaymentPanel({
    super.key,
    required this.onPay,
    this.ride,
    this.onResume,
  });

  final VoidCallback onPay;
  final RideRequestRecord? ride;
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RideProvider>();
    final targetRide = ride ?? provider.paymentTargetRide ?? provider.activeRideRecord;
    final phase = provider.paymentPhase;
    final paid = phase == PaymentPhase.paid;
    final needsCheck = provider.paymentNeedsStatusCheck;
    final unavailable = provider.fareUnavailableReasonFor(targetRide);
    final message = provider.paymentError ?? (paid ? null : unavailable);
    final isPreCompletion =
        targetRide != null &&
        targetRide.status != 'completed' &&
        targetRide.status != 'cancelled' &&
        phase == PaymentPhase.idle;

    final borderColor = paid
        ? AppColors.tint(AppColors.success, 0.35)
        : needsCheck
        ? AppColors.tint(AppColors.warning, 0.35)
        : AppColors.border;
    final bgColor = paid
        ? AppColors.tint(AppColors.success, 0.06)
        : needsCheck
        ? AppColors.tint(AppColors.warning, 0.05)
        : AppColors.surface;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: AppRadius.all(AppRadius.lg),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: paid
                      ? AppColors.tint(AppColors.success, 0.14)
                      : needsCheck
                      ? AppColors.tint(AppColors.warning, 0.14)
                      : AppColors.surfaceAlt,
                  borderRadius: AppRadius.all(AppRadius.md),
                ),
                child: Icon(
                  paid
                      ? AppIcons.checkCircle
                      : needsCheck
                      ? AppIcons.refresh
                      : AppIcons.payment,
                  size: 18,
                  color: paid
                      ? AppColors.success
                      : needsCheck
                      ? AppColors.warning
                      : AppColors.action,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      paid
                          ? 'Fare paid'
                          : needsCheck
                          ? 'Payment verification pending'
                          : 'Razorpay checkout',
                      style: AppType.smallStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      targetRide?.rideOptionName != null
                          ? '${targetRide!.rideOptionName!} · Server-verified fare'
                          : 'UPI · Cards · Netbanking · Wallets',
                      style: AppType.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (targetRide?.rideOptionPrice != null)
                Text(
                  targetRide!.rideOptionPrice!,
                  style: AppType.data.copyWith(
                    fontSize: 15,
                    color: paid ? AppColors.success : AppColors.textPrimary,
                  ),
                ),
            ],
          ),
          if (provider.isPaying) ...[
            const SizedBox(height: AppSpacing.sm),
            _GatewayStepBar(phase: phase),
          ],
          if (!isPreCompletion) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: provider.paymentActionLabel,
              icon: paid
                  ? AppIcons.checkCircle
                  : needsCheck
                  ? AppIcons.refresh
                  : AppIcons.payment,
              loading: provider.isPaying,
              onPressed:
                  provider.isPaying ||
                      paid ||
                      (!needsCheck && unavailable != null)
                  ? null
                  : onPay,
            ),
          ],
          if (provider.canResumePayment) ...[
            const SizedBox(height: AppSpacing.xs),
            AppButton(
              label: 'Resume existing checkout',
              variant: AppButtonVariant.secondary,
              onPressed:
                  onResume ??
                  () async {
                    if (targetRide != null) {
                      await provider.payRideFare(
                        targetRide,
                        resumePending: true,
                      );
                    } else {
                      await provider.payActiveRideFare(resumePending: true);
                    }
                  },
            ),
          ],
          if (isPreCompletion) ...[
            const SizedBox(height: AppSpacing.sm),
            const StatusBanner(
              message:
                  'Fare payment unlocks automatically once your driver completes the trip.',
              tone: AppColors.action,
              icon: AppIcons.info,
            ),
          ] else if (message != null) ...[
            const SizedBox(height: AppSpacing.xs),
            if (needsCheck)
              StatusBanner(
                message: message,
                tone: AppColors.warning,
                icon: AppIcons.clock,
              )
            else
              ErrorBanner(message: message),
          ],
        ],
      ),
    );
  }
}

class _GatewayStepBar extends StatelessWidget {
  const _GatewayStepBar({required this.phase});

  final PaymentPhase phase;

  @override
  Widget build(BuildContext context) {
    final step = switch (phase) {
      PaymentPhase.creating => 0,
      PaymentPhase.paying => 1,
      PaymentPhase.verifying => 2,
      _ => 0,
    };
    const labels = ['Creating order', 'Checkout', 'Verifying'];

    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: AppRadius.all(AppRadius.pill),
                  child: LinearProgressIndicator(
                    value: i < step
                        ? 1
                        : i == step
                        ? null
                        : 0,
                    minHeight: 4,
                    backgroundColor: AppColors.surfaceAlt,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppColors.action,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  labels[i],
                  style: AppType.caption.copyWith(
                    fontSize: 11,
                    color: i == step
                        ? AppColors.action
                        : AppColors.textSubtle,
                    fontWeight: i == step ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
