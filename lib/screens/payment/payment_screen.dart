import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/payment_transaction.dart';
import '../../models/ride_request_record.dart';
import '../../providers/payment_provider.dart';
import '../../providers/ride_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

/// Payment hub backed by `GET /payments/mine` and Razorpay Checkout.
///
/// Surfaces server-verified ride spend, unpaid completed rides ready for
/// checkout, filterable transaction history, and per-payment receipt details.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  int _filterIndex = 0;
  static const _filters = ['All', 'Paid', 'Pending', 'Refunded'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PaymentProvider>().loadPaymentData();
      context.read<RideProvider?>()?.loadMyRides(silent: true);
    });
  }

  Future<void> _refresh() async {
    await context.read<PaymentProvider>().loadPaymentData();
    if (!mounted) return;
    await context.read<RideProvider?>()?.loadMyRides(silent: true);
  }

  Future<void> _payRide(RideRequestRecord ride) async {
    final rideProvider = context.read<RideProvider?>();
    if (rideProvider == null) return;
    final ok = await rideProvider.payRideFare(ride);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Payment successful for Ride #${ride.id}.'
                : (rideProvider.paymentError ?? 'Payment not completed.'),
          ),
        ),
      );
    await context.read<PaymentProvider>().loadPaymentData();
  }

  Future<void> _reconcileTx(PaymentTransaction tx) async {
    final rideId = tx.rideRequestId;
    final rideProvider = context.read<RideProvider?>();
    if (rideId == null || rideProvider == null) return;
    final ok = await rideProvider.checkRidePayment(rideId);
    if (!mounted) return;
    await context.read<PaymentProvider>().loadPaymentData();
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Ride #$rideId payment confirmed.'
                : (rideProvider.paymentError ??
                    'Payment is still awaiting confirmation.'),
          ),
        ),
      );
  }

  List<PaymentTransaction> _applyFilter(List<PaymentTransaction> items) {
    return switch (_filterIndex) {
      1 => items.where((t) => t.isPaid).toList(),
      2 => items.where((t) => t.isPending).toList(),
      3 => items.where((t) => t.status == 'refunded').toList(),
      _ => items,
    };
  }

  void _openReceipt(PaymentTransaction tx) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      isScrollControlled: true,
      builder: (_) => _ReceiptSheet(
        tx: tx,
        onCheckStatus: tx.isPending && tx.rideRequestId != null
            ? () => _reconcileTx(tx)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pay = context.watch<PaymentProvider>();
    final rideProvider = context.watch<RideProvider?>();

    final unpaidCompleted = (rideProvider?.myRides ?? const <RideRequestRecord>[])
        .where(
          (r) =>
              r.status == 'completed' &&
              r.rideOptionId?.trim().isNotEmpty == true &&
              !pay.isRidePaid(r.id),
        )
        .toList();

    final filtered = _applyFilter(pay.transactions);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.action,
          backgroundColor: AppColors.surface,
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.md,
              AppSpacing.gutter,
              AppSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Payments',
                  description:
                      'Server-computed fares settled securely via Razorpay',
                  onBack: () => Navigator.maybePop(context),
                  backLabel: 'Profile',
                ),
                const SizedBox(height: AppSpacing.lg),

                // ── Hero gateway summary card ──────────────────────────────
                _SpendHeroCard(provider: pay),
                const SizedBox(height: AppSpacing.sm),

                Row(
                  children: [
                    Expanded(
                      child: MetricTile(
                        label: 'Paid rides',
                        value: '${pay.paidCount}',
                        icon: AppIcons.checkCircle,
                        accent: AppColors.success,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: MetricTile(
                        label: 'Pending',
                        value: '${pay.pendingCount}',
                        icon: AppIcons.clock,
                        accent: pay.pendingCount > 0
                            ? AppColors.warning
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: MetricTile(
                        label: 'Refunded',
                        value: '₹${pay.refundedTotal.toStringAsFixed(0)}',
                        icon: AppIcons.refresh,
                        accent: AppColors.action,
                      ),
                    ),
                  ],
                ),

                // ── Unpaid completed rides quick checkout ──────────────────
                if (unpaidCompleted.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xl),
                  SheetHeader(
                    eyebrow: 'Action needed',
                    title: 'Awaiting payment',
                    subtitle:
                        '${unpaidCompleted.length} completed ride${unpaidCompleted.length == 1 ? '' : 's'} ready for checkout',
                    trailing: StatusBadge(status: 'pending'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final ride in unpaidCompleted)
                    _PendingRidePayCard(
                      ride: ride,
                      busy: rideProvider?.isPaying ?? false,
                      onPay: () => _payRide(ride),
                    ),
                ],

                const SizedBox(height: AppSpacing.xl),
                const SectionLabel('Transaction ledger'),
                const SizedBox(height: AppSpacing.xs),
                SegmentedTabs(
                  tabs: _filters,
                  activeIndex: _filterIndex,
                  onChanged: (i) => setState(() => _filterIndex = i),
                ),
                const SizedBox(height: AppSpacing.sm),

                if (pay.isLoading && pay.transactions.isEmpty)
                  const SkeletonRows(count: 4, height: 62)
                else if (pay.error != null && pay.transactions.isEmpty) ...[
                  ErrorBanner(message: pay.error!),
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    label: 'Retry',
                    variant: AppButtonVariant.secondary,
                    expand: false,
                    onPressed: pay.loadPaymentData,
                  ),
                ] else if (filtered.isEmpty)
                  EmptyState(
                    icon: AppIcons.payment,
                    title: pay.transactions.isEmpty
                        ? 'No payments yet'
                        : 'No ${_filters[_filterIndex].toLowerCase()} transactions',
                    hint: pay.transactions.isEmpty
                        ? 'Your ride fares and Razorpay receipts will appear here once you complete a trip.'
                        : 'Switch filter tabs to view other transactions.',
                  )
                else
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                    child: Column(
                      children: [
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0)
                            const Divider(
                              color: AppColors.border,
                              height: 1,
                              thickness: 1,
                            ),
                          _TransactionRow(
                            tx: filtered[i],
                            onTap: () => _openReceipt(filtered[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SpendHeroCard extends StatelessWidget {
  const _SpendHeroCard({required this.provider});

  final PaymentProvider provider;

  @override
  Widget build(BuildContext context) {
    final spent = provider.isLoading && provider.transactions.isEmpty
        ? null
        : provider.totalSpent;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: AppRadius.card,
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs + 2,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: AppRadius.all(AppRadius.sm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      AppIcons.lock,
                      size: 12,
                      color: AppColors.signal,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'RAZORPAY VERIFIED',
                      style: AppType.badge.copyWith(
                        color: AppColors.canvas,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                'INR',
                style: AppType.data.copyWith(
                  color: AppColors.canvas.withValues(alpha: 0.65),
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Total spent on rides',
            style: AppType.small.copyWith(
              color: AppColors.canvas.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            spent == null ? '—' : '₹${spent.toStringAsFixed(2)}',
            style: AppType.hero.copyWith(
              fontFamily: AppType.monoFamily,
              fontSize: 34,
              color: Colors.white,
              fontFeatures: AppType.tabular,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Amounts are computed server-side from ride distance and tier.',
            style: AppType.caption.copyWith(
              color: AppColors.canvas.withValues(alpha: 0.7),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingRidePayCard extends StatelessWidget {
  const _PendingRidePayCard({
    required this.ride,
    required this.busy,
    required this.onPay,
  });

  final RideRequestRecord ride;
  final bool busy;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      emphasis: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Ride #${ride.id} · ${ride.rideOptionName ?? 'SwiftX'}',
                  style: AppType.smallStrong,
                ),
              ),
              if (ride.rideOptionPrice != null)
                Text(
                  ride.rideOptionPrice!,
                  style: AppType.data.copyWith(color: AppColors.action),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${ride.pickupLabel} → ${ride.destinationLabel}',
            style: AppType.caption.copyWith(color: AppColors.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: 'Pay fare · Razorpay',
            icon: AppIcons.payment,
            height: 44,
            loading: busy,
            onPressed: busy ? null : onPay,
          ),
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.tx, required this.onTap});

  final PaymentTransaction tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCredit = tx.isCredit;
    final sign = isCredit ? '+' : '−';
    final amount = '$sign₹${tx.amount.abs().toStringAsFixed(2)}';
    final date = tx.createdAt == null
        ? ''
        : '${tx.createdAt!.day}/${tx.createdAt!.month}/${tx.createdAt!.year}';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isCredit
                    ? AppColors.tint(AppColors.warning, 0.12)
                    : tx.isPaid
                    ? AppColors.tint(AppColors.success, 0.10)
                    : AppColors.surfaceAlt,
                borderRadius: AppRadius.all(AppRadius.md),
              ),
              child: Icon(
                isCredit
                    ? AppIcons.refresh
                    : tx.isPaid
                    ? AppIcons.checkCircle
                    : AppIcons.payment,
                size: 18,
                color: isCredit
                    ? AppColors.warning
                    : tx.isPaid
                    ? AppColors.success
                    : AppColors.action,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.label,
                    style: AppType.smallStrong,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      StatusBadge(status: tx.status),
                      if (date.isNotEmpty) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          date,
                          style: AppType.caption.copyWith(
                            color: AppColors.textSubtle,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amount,
                  style: AppType.data.copyWith(
                    fontSize: 14,
                    color: isCredit
                        ? AppColors.success
                        : AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                const Icon(
                  AppIcons.forward,
                  size: 14,
                  color: AppColors.textSubtle,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptSheet extends StatelessWidget {
  const _ReceiptSheet({required this.tx, this.onCheckStatus});

  final PaymentTransaction tx;
  final VoidCallback? onCheckStatus;

  @override
  Widget build(BuildContext context) {
    final timestamp = tx.createdAt == null
        ? '—'
        : tx.createdAt!.toLocal().toString().split('.').first;

    return SheetPanel(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(
            eyebrow: 'Payment receipt',
            title: '₹${tx.amount.abs().toStringAsFixed(2)}',
            subtitle: '${tx.label} · $timestamp',
            trailing: StatusBadge(status: tx.status),
          ),
          const SizedBox(height: AppSpacing.md),
          InfoRow(label: 'Receipt ID', value: '#${tx.id}'),
          if (tx.rideRequestId != null) ...[
            const SizedBox(height: AppSpacing.xs),
            InfoRow(label: 'Ride', value: '#${tx.rideRequestId}'),
          ],
          if (tx.razorpayOrderId != null) ...[
            const SizedBox(height: AppSpacing.xs),
            InfoRow(label: 'Razorpay order', value: tx.razorpayOrderId!),
          ],
          if (tx.razorpayPaymentId != null) ...[
            const SizedBox(height: AppSpacing.xs),
            InfoRow(label: 'Razorpay payment', value: tx.razorpayPaymentId!),
          ],
          if (tx.failureReason != null && tx.failureReason!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            ErrorBanner(message: 'Gateway note: ${tx.failureReason}'),
          ],
          const SizedBox(height: AppSpacing.lg),
          if (onCheckStatus != null) ...[
            AppButton(
              label: 'Check payment status',
              icon: AppIcons.refresh,
              onPressed: onCheckStatus,
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          AppButton(
            label: 'Close',
            variant: AppButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
