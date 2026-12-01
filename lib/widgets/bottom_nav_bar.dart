import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// Bottom navigation — Blue Lane. Active state uses a bolder glyph and a
/// bright marker above the label, so it is readable without relying on colour.
class BottomNavBar extends StatelessWidget {
  const BottomNavBar({
    super.key,
    required this.activeTab,
    required this.onHome,
    required this.onTrips,
    required this.onInbox,
    required this.onAccount,
    this.notifCount = 0,
  });

  /// 'home' | 'trips' | 'inbox' | 'account'
  final String activeTab;
  final VoidCallback onHome;
  final VoidCallback onTrips;
  final VoidCallback onInbox;
  final VoidCallback onAccount;
  final int notifCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bg,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64 + 8 * (MediaQuery.textScalerOf(context).scale(13) - 13)
              .clamp(0.0, double.infinity),
          child: Row(
            children: [
              _Tab(
                icon: AppIcons.home,
                activeIcon: AppIcons.homeActive,
                label: 'Home',
                isActive: activeTab == 'home',
                onTap: onHome,
                semanticLabel: 'Home tab',
              ),
              _Tab(
                icon: AppIcons.trips,
                activeIcon: AppIcons.tripsActive,
                label: 'Trips',
                isActive: activeTab == 'trips',
                onTap: onTrips,
                semanticLabel: 'My trips tab',
              ),
              _Tab(
                icon: AppIcons.inbox,
                activeIcon: AppIcons.inboxActive,
                label: 'Inbox',
                isActive: activeTab == 'inbox',
                onTap: onInbox,
                badgeCount: notifCount,
                semanticLabel: 'Inbox tab',
              ),
              _Tab(
                icon: AppIcons.profile,
                activeIcon: AppIcons.profileActive,
                label: 'Profile',
                isActive: activeTab == 'account',
                onTap: onAccount,
                semanticLabel: 'Profile tab',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
    required this.semanticLabel,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final String semanticLabel;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.actionStrong : AppColors.subtle;
    final glyph = isActive ? activeIcon : icon;
    final badge = badgeCount > 0 ? badgeCount > 9 ? '9+' : '$badgeCount' : null;

    return Expanded(
      child: Semantics(
        label: semanticLabel,
        selected: isActive,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 48,
                  height: 30,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Icon(glyph, size: 24, color: color),
                      if (badge != null)
                        Positioned(
                          right: 0,
                          top: -2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            height: 18,
                            decoration: BoxDecoration(
                              color: AppColors.signal,
                              borderRadius: AppRadius.all(AppRadius.pill),
                              border: Border.all(color: AppColors.bg, width: 2),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              badge,
                              style: AppType.badge.copyWith(
                                fontSize: 10,
                                color: AppColors.onSignal,
                              ),
                            ),
                          ),
                        ),
                      if (isActive)
                        Positioned(
                          bottom: -4,
                          child: Container(
                            width: 16,
                            height: 2,
                            decoration: BoxDecoration(
                              color: AppColors.action,
                              borderRadius: AppRadius.all(1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: AppType.caption.copyWith(
                    color: color,
                    fontWeight:
                        isActive ? FontWeight.w600 : FontWeight.w400,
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
