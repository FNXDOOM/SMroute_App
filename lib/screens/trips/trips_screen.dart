import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/ride_request_record.dart';
import '../../models/ride_stage.dart';
import '../../providers/payment_provider.dart';
import '../../providers/ride_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/fare_payment_panel.dart';
import '../../widgets/ui_kit.dart';

/// Trips — filterable ride history with trip details and direct Razorpay
/// checkout for unpaid completed rides.
class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  int _filterIndex = 0;
  static const _filters = ['All', 'Active', 'Completed', 'Cancelled'];

  void _goHome() {
    Navigator.popUntil(context, (route) => route.isFirst);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<RideProvider>().loadMyRides();
      context.read<PaymentProvider?>()?.loadPaymentData();
    });
  }

  Future<void> _refresh() async {
    await context.read<RideProvider>().loadMyRides();
    if (!mounted) return;
    await context.read<PaymentProvider?>()?.loadPaymentData();
  }

  List<RideRequestRecord> _applyFilter(List<RideRequestRecord> rides) {
    return switch (_filterIndex) {
      1 => rides.where((r) => !RideStages.isTerminal(r.status)).toList(),
      2 => rides.where((r) => r.status == 'completed').toList(),
      3 => rides
          .where((r) => r.status == 'cancelled' || r.status == 'canceled')
          .toList(),
      _ => rides,
    };
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RideProvider>();
    final pay = context.watch<PaymentProvider?>();
    final rides = provider.myRides;
    final filtered = _applyFilter(rides);
    final loading = provider.isLoadingRides && rides.isEmpty;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.md,
                AppSpacing.gutter,
                AppSpacing.sm,
              ),
              child: PageHeader(
                title: 'Your trips',
                description: rides.isEmpty
                    ? 'Your ride history'
                    : '${rides.length} booking${rides.length == 1 ? '' : 's'}',
                onBack: () => Navigator.maybePop(context),
                backLabel: 'Home',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                0,
                AppSpacing.gutter,
                AppSpacing.sm,
              ),
              child: SegmentedTabs(
                tabs: _filters,
                activeIndex: _filterIndex,
                onChanged: (i) => setState(() => _filterIndex = i),
              ),
            ),
            Expanded(
              child: loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter,
                      ),
                      child: SkeletonRows(count: 5, height: 84),
                    )
                  : RefreshIndicator(
                      color: AppColors.action,
                      backgroundColor: AppColors.surface,
                      onRefresh: _refresh,
                      child: filtered.isEmpty
                          ? ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.gutter,
                                vertical: AppSpacing.sm,
                              ),
                              children: [
                                EmptyState(
                                  icon: AppIcons.pickup,
                                  title: rides.isEmpty
                                      ? 'No trips yet'
                                      : 'No ${_filters[_filterIndex].toLowerCase()} trips',
                                  hint: rides.isEmpty
                                      ? 'Book your first ride from Home — it '
                                            'will show up here with live status.'
                                      : 'Switch filter tabs to view other trips.',
                                  action: rides.isEmpty
                                      ? AppButton(
                                          label: 'Book a ride',
                                          onPressed: _goHome,
                                        )
                                      : null,
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.gutter,
                                0,
                                AppSpacing.gutter,
                                AppSpacing.xl,
                              ),
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final ride = filtered[i];
                                final paid = pay?.isRidePaid(ride.id) ?? false;
                                return _TripCard(
                                  ride: ride,
                                  paid: paid,
                                  onTap: () => _openDetail(ride),
                                );
                              },
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _openDetail(RideRequestRecord ride) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      isScrollControlled: true,
      builder: (_) => _TripDetailSheet(ride: ride),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.ride,
    required this.paid,
    required this.onTap,
  });

  final RideRequestRecord ride;
  final bool paid;
  final VoidCallback onTap;

  static String _dateLabel(DateTime? t) {
    if (t == null) return '';
    final local = t.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return 'Today, $time';
    if (diff == 1) return 'Yesterday, $time';
    return '${local.day}/${local.month}/${local.year}, $time';
  }

  @override
  Widget build(BuildContext context) {
    final active = !RideStages.isTerminal(ride.status);

    return AppCard(
      onTap: onTap,
      emphasis: active,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Ride #${ride.id}', style: AppType.smallStrong),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '· ${ride.isShared ? 'Carpool' : 'Private'}',
                style: AppType.caption.copyWith(color: AppColors.textSecondary),
              ),
              const Spacer(),
              StatusBadge(status: ride.status),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          RouteLeg(
            pickup: ride.pickupLabel,
            destination: ride.destinationLabel,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${ride.rideOptionName ?? 'Standard'} · '
                  '${_dateLabel(ride.requestTime)}',
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (ride.status == 'completed' && paid)
                const StatusBadge(status: 'paid')
              else if (ride.rideOptionPrice != null)
                Text(
                  ride.rideOptionPrice!,
                  style: AppType.data.copyWith(fontSize: 13),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TripDetailSheet extends StatelessWidget {
  const _TripDetailSheet({required this.ride});

  final RideRequestRecord ride;

  static String _fullDate(DateTime? t) =>
      t == null ? '—' : t.toLocal().toString().split('.').first;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RideProvider>();
    final pay = context.watch<PaymentProvider?>();
    final isActiveRide = provider.currentRideId == ride.id;
    final vehicle = isActiveRide ? provider.assignedVehicle : null;
    final alreadyPaid = pay?.isRidePaid(ride.id) ?? false;

    return SheetPanel(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(
              eyebrow: 'Trip details',
              title: 'Ride #${ride.id}',
              subtitle: _fullDate(ride.requestTime),
              trailing: StatusBadge(status: ride.status),
            ),
            const SizedBox(height: AppSpacing.md),
            RouteLeg(
              pickup: ride.pickupLabel,
              destination: ride.destinationLabel,
            ),
            const SizedBox(height: AppSpacing.md),
            InfoRow(
              label: 'Mode',
              value: ride.isShared ? 'Carpool' : 'Private ride',
            ),
            const SizedBox(height: AppSpacing.xs),
            InfoRow(
              label: 'Ride tier',
              value: ride.rideOptionName ?? 'Standard',
            ),
            if (ride.rideOptionPrice != null) ...[
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'Fare range', value: ride.rideOptionPrice!),
            ],
            if (ride.h3Index != null) ...[
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'H3 cell', value: ride.h3Index!),
            ],
            if (ride.clusterId != null) ...[
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'Cluster', value: '${ride.clusterId}'),
            ],
            if (vehicle != null) ...[
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'Vehicle', value: vehicle.licensePlate),
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'Vehicle status', value: vehicle.status),
            ],
            if (ride.status == 'completed') ...[
              const SizedBox(height: AppSpacing.md),
              if (alreadyPaid)
                const StatusBanner(
                  message: 'Fare paid and verified via Razorpay.',
                  tone: AppColors.success,
                  icon: AppIcons.checkCircle,
                )
              else
                FarePaymentPanel(
                  ride: ride,
                  onPay: () async {
                    final ok = await provider.payRideFare(ride);
                    if (!context.mounted) return;
                    if (ok) {
                      context.read<PaymentProvider?>()?.loadPaymentData();
                    }
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Payment successful for Ride #${ride.id}.'
                                : (provider.paymentError ??
                                    'Payment not completed.'),
                          ),
                        ),
                      );
                  },
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (isActiveRide && !RideStages.isTerminal(ride.status))
              AppButton(
                label: 'Track live',
                icon: AppIcons.navigation,
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pushNamed(context, '/ride-confirm');
                },
              )
            else
              AppButton(
                label: 'Close',
                variant: AppButtonVariant.secondary,
                onPressed: () => Navigator.pop(context),
              ),
            if (RideStages.isCancellable(ride.status) && isActiveRide) ...[
              const SizedBox(height: AppSpacing.xs),
              AppButton(
                label: 'Cancel ride',
                variant: AppButtonVariant.secondary,
                destructive: true,
                onPressed: () async {
                  final confirmed = await showAppConfirm(
                    context,
                    title: 'Cancel this ride?',
                    message: 'Your driver assignment will be released.',
                    confirmLabel: 'Cancel ride',
                    destructive: true,
                  );
                  if (!confirmed || !context.mounted) return;
                  final ok = await provider.cancelActiveRide();
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Ride cancelled'
                            : (provider.error ?? 'Cannot cancel this ride'),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
