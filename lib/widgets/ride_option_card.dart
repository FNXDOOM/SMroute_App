import 'package:flutter/material.dart';

import '../models/ride_option.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// Ride tier row — a compact, selectable tile with a Lucide glyph, tabular
/// price, and a bright border when selected (colour is never the only signal).
class RideOptionCard extends StatelessWidget {
  const RideOptionCard({
    super.key,
    required this.ride,
    required this.isSelected,
    required this.onTap,
  });

  final RideOption ride;
  final bool isSelected;
  final VoidCallback onTap;

  /// Backend option IDs are the source of truth; each maps to one Lucide
  /// glyph from the shared Blue Lane vocabulary.
  static IconData _iconFor(String id) {
    switch (id) {
      case 'swift-xl':
        return AppIcons.pool;
      case 'swift-lux':
        return AppIcons.premium;
      case 'swift-moto':
        return AppIcons.moto;
      case 'swift-x':
      default:
        return AppIcons.car;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.all(AppRadius.lg),
          child: Ink(
            decoration: BoxDecoration(
              color: isSelected ? AppColors.surfaceAlt : Colors.transparent,
              borderRadius: AppRadius.all(AppRadius.lg),
              border: Border.all(
                color: isSelected ? AppColors.action : AppColors.border,
              ),
              boxShadow: isSelected ? AppShadows.sm : null,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: [
                  // Icon tile — inverted when selected (site recipe).
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.action
                          : AppColors.surfaceAlt,
                      borderRadius: AppRadius.all(AppRadius.md),
                    ),
                    child: Icon(
                      _iconFor(ride.id),
                      size: 21,
                      color: isSelected
                          ? AppColors.onAction
                          : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ride.name,
                          style: AppType.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${ride.description} · ${ride.eta} · '
                          '${ride.seats} seats',
                          style: AppType.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    ride.priceRange,
                    style: AppType.data,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
