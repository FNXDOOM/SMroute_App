import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/driver_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/payment_provider.dart';
import '../../providers/ride_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

/// Profile — account details, trip & spend summary, driver console access,
/// payment hub link, and sign-out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  bool _saving = false;
  bool _saved = false;
  String? _error;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PaymentProvider?>()?.loadPaymentData();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final auth = context.read<AuthProvider>();
    setState(() {
      _saving = true;
      _error = null;
      _saved = false;
    });
    final error = await auth.updateProfile(
      name: _nameController.text,
      phone: _phoneController.text,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
      _saved = error == null;
    });
    if (error == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Profile updated')));
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: false,
      builder: (sheetContext) => SheetPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              eyebrow: 'Account',
              title: 'Sign out?',
              subtitle: "You'll need to sign in again to book rides.",
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Sign out',
              destructive: true,
              onPressed: () => Navigator.pop(sheetContext, true),
            ),
            const SizedBox(height: AppSpacing.xs),
            AppButton(
              label: 'Stay signed in',
              variant: AppButtonVariant.secondary,
              onPressed: () => Navigator.pop(sheetContext, false),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    context.read<DriverProvider?>()?.clearForLogout();
    context.read<RideProvider>().clearForLogout();
    context.read<NotificationProvider>().clear();
    context.read<PaymentProvider>().clear();
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final rideCount = context.select<RideProvider?, int>(
      (r) => r?.myRides.length ?? 0,
    );
    final totalSpent = context.select<PaymentProvider?, double>(
      (p) => p?.totalSpent ?? 0.0,
    );
    final pendingPayments = context.select<PaymentProvider?, int>(
      (p) => p?.pendingCount ?? 0,
    );

    if (user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pushReplacementNamed(context, '/');
      });
      return const Scaffold(
        backgroundColor: AppColors.bg,
        body: SizedBox.shrink(),
      );
    }

    if (!_seeded) {
      _seeded = true;
      _nameController.text = user.name;
      _phoneController.text = user.phone;
    }

    final isDriver = user.role == 'driver';
    final driverRoute = !isDriver
        ? '/driver-apply'
        : user.canDrive
        ? '/driver'
        : null;
    final driverSubtitle = !isDriver
        ? 'Apply to drive and earn on Smroute'
        : user.canDrive
        ? 'Duty, dispatch board and carpool runs'
        : user.driverStatus == 'suspended'
        ? 'Suspended — the console is closed to you'
        : 'Awaiting verification — opens once approved';

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Profile',
                description: 'Account, vehicle role and payment history',
                onBack: () => Navigator.maybePop(context),
                backLabel: 'Home',
              ),
              const SizedBox(height: AppSpacing.lg),

              // ── Identity Header Card ───────────────────────────────────
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: AppRadius.card,
                  boxShadow: AppShadows.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: AppColors.action,
                        borderRadius: AppRadius.all(AppRadius.lg),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        user.avatarLetter,
                        style: AppType.sectionTitle.copyWith(
                          color: AppColors.onAction,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            style: AppType.cardTitle.copyWith(
                              color: Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user.email,
                            style: AppType.caption.copyWith(
                              color: AppColors.canvas.withValues(alpha: 0.72),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xxs,
                            children: [
                              StatusBadge(status: user.role),
                              if (isDriver)
                                StatusBadge(status: user.driverStatus),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // ── Quick Metrics ──────────────────────────────────────────
              Row(
                children: [
                  Expanded(
                    child: MetricTile(
                      label: 'Total rides',
                      value: '$rideCount',
                      icon: AppIcons.trips,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: MetricTile(
                      label: 'Total spent',
                      value: '₹${totalSpent.toStringAsFixed(0)}',
                      icon: AppIcons.payments,
                      accent: AppColors.action,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // ── Driver & Payment Links ─────────────────────────────────
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xxs,
                ),
                child: Column(
                  children: [
                    ListRow(
                      title: user.canDrive
                          ? 'Driver console'
                          : 'Drive with Smroute',
                      subtitle: driverSubtitle,
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: user.canDrive
                              ? AppColors.action
                              : AppColors.surfaceAlt,
                          borderRadius: AppRadius.all(AppRadius.md),
                        ),
                        child: Icon(
                          isDriver ? AppIcons.vehicle : AppIcons.car,
                          size: 18,
                          color: user.canDrive
                              ? AppColors.onAction
                              : AppColors.textSecondary,
                        ),
                      ),
                      trailing: driverRoute == null
                          ? const SizedBox.shrink()
                          : const Icon(
                              AppIcons.forward,
                              size: 18,
                              color: AppColors.textSubtle,
                            ),
                      onTap: () {
                        if (driverRoute != null) {
                          Navigator.pushNamed(context, driverRoute);
                        }
                      },
                    ),
                    InkWell(
                      onTap: () => Navigator.pushNamed(context, '/payment'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.surfaceAlt,
                                borderRadius: AppRadius.all(AppRadius.md),
                              ),
                              child: const Icon(
                                AppIcons.payment,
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
                                    'Payments & Razorpay hub',
                                    style: AppType.smallStrong,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    pendingPayments > 0
                                        ? '$pendingPayments pending checkout · tap to view'
                                        : 'Fares paid, pending orders and receipts',
                                    style: AppType.caption.copyWith(
                                      color: pendingPayments > 0
                                          ? AppColors.warning
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              AppIcons.forward,
                              size: 18,
                              color: AppColors.textSubtle,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // ── Editable Profile Details ───────────────────────────────
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionLabel('Personal details'),
                    const SizedBox(height: AppSpacing.md),
                    AppField(
                      label: 'Full name',
                      controller: _nameController,
                      hint: 'Your name',
                      enabled: !_saving,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppField(
                      label: 'Phone',
                      controller: _phoneController,
                      hint: '+91 98765 43210',
                      keyboardType: TextInputType.phone,
                      enabled: !_saving,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ReadOnlyField(
                      label: 'Email',
                      value: user.email,
                      helper: 'Email is managed by your sign-in provider.',
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      ErrorBanner(message: _error!),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      label: _saved ? 'Saved' : 'Save changes',
                      icon: _saved ? AppIcons.check : null,
                      loading: _saving,
                      onPressed: _save,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'Sign out',
                variant: AppButtonVariant.secondary,
                destructive: true,
                icon: AppIcons.login,
                onPressed: _confirmSignOut,
              ),
              const SizedBox(height: AppSpacing.xl),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  const _ReadOnlyField({required this.label, required this.value, this.helper});

  final String label;
  final String value;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.label),
        const SizedBox(height: AppSpacing.xs),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.md + 1,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: AppRadius.field,
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            value,
            style: AppType.small.copyWith(
              color: AppColors.textDisabled,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (helper != null) ...[
          const SizedBox(height: AppSpacing.xxs + 2),
          Text(
            helper!,
            style: AppType.caption.copyWith(color: AppColors.textSubtle),
          ),
        ],
      ],
    );
  }
}
