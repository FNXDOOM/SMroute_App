import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';

/// Driver onboarding — registers the driver's vehicle plate, model, and seat
/// capacity via `POST /auth/driver/apply`.
class DriverApplyScreen extends StatefulWidget {
  const DriverApplyScreen({super.key});

  @override
  State<DriverApplyScreen> createState() => _DriverApplyScreenState();
}

class _DriverApplyScreenState extends State<DriverApplyScreen> {
  final TextEditingController _plateController = TextEditingController();
  final TextEditingController _modelController = TextEditingController(
    text: 'Transit Shuttle',
  );
  int _capacity = 4;
  bool _submitting = false;
  String? _error;
  bool _applied = false;

  static const _capacities = [2, 4, 6, 7];

  @override
  void dispose() {
    _plateController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final plate = _plateController.text.trim().toUpperCase();
    final model = _modelController.text.trim();
    if (plate.isEmpty) {
      setState(() => _error = 'Vehicle license plate is required.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ApiClient.instance.postJson(
        '/auth/driver/apply',
        body: <String, dynamic>{
          'license_plate': plate,
          'vehicle_model': model.isEmpty ? 'Transit Shuttle' : model,
          'capacity': _capacity,
        },
      );
      if (!mounted) return;
      setState(() => _applied = true);
      await context.read<AuthProvider>().restoreSession();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not submit the application.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: _applied ? _buildDone() : _buildForm(),
        ),
      ),
    );
  }

  Widget _buildDone() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.xxl),
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.tint(AppColors.success, 0.12),
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.tint(AppColors.success, 0.35),
              ),
            ),
            alignment: Alignment.center,
            child: const AppIcon(
              AppIcons.check,
              size: 32,
              color: AppColors.success,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const SheetHeader(
          eyebrow: 'Application received',
          title: "You're in the queue",
          subtitle:
              'An operator verifies driver applications. Once approved, the '
              'driver console unlocks in this app.',
        ),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          child: Column(
            children: [
              InfoRow(
                label: 'Plate registered',
                value: _plateController.text.trim().toUpperCase(),
              ),
              const SizedBox(height: AppSpacing.xs),
              InfoRow(label: 'Seat capacity', value: '$_capacity seats'),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppButton(
          label: 'Back to profile',
          onPressed: () => Navigator.maybePop(context),
        ),
      ],
    );
  }

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Drive with Smroute',
          description:
              'Register your vehicle to accept private rides and pooled carpool runs.',
          onBack: () => Navigator.maybePop(context),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppField(
                label: 'Vehicle license plate',
                controller: _plateController,
                hint: 'KA-01-AB-1234',
                icon: AppIcons.vehicle,
                enabled: !_submitting,
              ),
              const SizedBox(height: AppSpacing.md),
              AppField(
                label: 'Vehicle model',
                controller: _modelController,
                hint: 'e.g. Swift Dzire / Innova',
                icon: AppIcons.car,
                enabled: !_submitting,
              ),
              const SizedBox(height: AppSpacing.md),
              const SectionLabel('Passenger seat capacity'),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final cap in _capacities)
                    AppChip(
                      label: '$cap seats',
                      selected: _capacity == cap,
                      onTap: _submitting
                          ? null
                          : () => setState(() => _capacity = cap),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                ErrorBanner(message: _error!),
              ],
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'Submit application',
                icon: AppIcons.checkCircle,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
