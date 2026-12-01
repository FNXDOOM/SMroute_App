import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finalyr_app/theme/app_theme.dart';
import 'package:finalyr_app/widgets/bottom_nav_bar.dart';

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
}

void main() {
  test('Blue Lane text and primary action have readable contrast', () {
    expect(_contrast(AppColors.textPrimary, AppColors.bg), greaterThanOrEqualTo(4.5));
    expect(_contrast(AppColors.textSecondary, AppColors.surface), greaterThanOrEqualTo(4.5));
    expect(_contrast(AppColors.onAction, AppColors.action), greaterThanOrEqualTo(4.5));
    expect(_contrast(AppColors.onSignal, AppColors.signal), greaterThanOrEqualTo(4.5));
  });

  testWidgets('navigation exposes labels and responds to a tap', (tester) async {
    var tripsTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          bottomNavigationBar: BottomNavBar(
            activeTab: 'home',
            onHome: () {},
            onTrips: () => tripsTapped = true,
            onInbox: () {},
            onAccount: () {},
          ),
        ),
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Trips'), findsOneWidget);
    await tester.tap(find.text('Trips'));
    expect(tripsTapped, isTrue);
  });

  testWidgets('navigation fits at doubled text size', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
          ),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: BottomNavBar(
            activeTab: 'home',
            onHome: () {},
            onTrips: () {},
            onInbox: () {},
            onAccount: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Profile'), findsOneWidget);
  });
}
