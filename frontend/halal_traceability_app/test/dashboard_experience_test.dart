import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_traceability_app/screens/dashboards/widgets/dashboard_widgets.dart';
import 'package:halal_traceability_app/services/role_assistant_session_controller.dart';
import 'package:halal_traceability_app/widgets/role_assistant_sheet.dart';

void main() {
  tearDown(RoleAssistantSessionController.clearAll);

  testWidgets('bottom navigation exposes reachable role workspaces',
      (tester) async {
    var selectedIndex = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Text('Selected $selectedIndex'),
            bottomNavigationBar: RoleBottomNavigation(
              selectedIndex: selectedIndex,
              accentColor: Colors.green,
              onDestinationSelected: (index) {
                setState(() => selectedIndex = index);
              },
              items: const [
                DashboardNavItem(
                  icon: Icons.inventory_2_outlined,
                  selectedIcon: Icons.inventory_2,
                  label: 'Batches',
                ),
                DashboardNavItem(
                  icon: Icons.add_circle_outline,
                  selectedIcon: Icons.add_circle,
                  label: 'Create',
                ),
                DashboardNavItem(
                  icon: Icons.analytics_outlined,
                  selectedIcon: Icons.analytics,
                  label: 'Reports',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(
        find.bySemanticsLabel('Primary workspace navigation'), findsOneWidget);
    await tester.tap(find.text('Create'));
    await tester.pump();

    expect(find.text('Selected 1'), findsOneWidget);
  });

  testWidgets('admin navigation exposes pending work badges', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: RoleBottomNavigation(
            selectedIndex: 0,
            accentColor: const Color(0xFF0F3460),
            onDestinationSelected: (_) {},
            items: const [
              DashboardNavItem(
                icon: Icons.dashboard_outlined,
                selectedIcon: Icons.dashboard_rounded,
                label: 'Overview',
              ),
              DashboardNavItem(
                icon: Icons.how_to_reg_outlined,
                selectedIcon: Icons.how_to_reg_rounded,
                label: 'Approvals',
                badge: 3,
              ),
              DashboardNavItem(
                icon: Icons.inventory_2_outlined,
                selectedIcon: Icons.inventory_2_rounded,
                label: 'Batches',
              ),
              DashboardNavItem(
                icon: Icons.warning_amber_outlined,
                selectedIcon: Icons.warning_amber_rounded,
                label: 'Incidents',
                badge: 2,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Approvals'), findsOneWidget);
    expect(find.text('Incidents'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('operational confirmation requires an explicit decision',
      (tester) async {
    bool? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                result = await showOperationalConfirmation(
                  context,
                  title: 'Confirm checkpoint',
                  message: 'Review this operation.',
                  confirmLabel: 'Submit checkpoint',
                  details: const {
                    'Batch': 'B-TEST-001',
                    'Temperature': '-18.0°C',
                  },
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('B-TEST-001'), findsOneWidget);

    await tester.tap(find.text('Submit checkpoint'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('profile is direct and logout requires confirmation',
      (tester) async {
    var profileOpened = false;
    var assistantOpened = false;
    bool? logoutConfirmed;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: GradientAppBar(
            title: 'Batches',
            gradientColors: const [Colors.green, Colors.teal],
            leading: DashboardLogoutButton(
              onPressed: () async {
                logoutConfirmed = await showLogoutConfirmation(
                  tester.element(find.text('Batches')),
                );
              },
            ),
            actions: [
              DashboardAppBarActions(
                onAssistant: () => assistantOpened = true,
                onProfile: () => profileOpened = true,
                profileImagePath: null,
                profileImageVersion: 1,
                displayName: 'Ali Processor',
                accentColor: Colors.green,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Open profile'));
    expect(profileOpened, isTrue);

    await tester.tap(find.byTooltip('Open AI Assistant'));
    expect(assistantOpened, isTrue);

    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of HalalTrack?'), findsOneWidget);
    expect(logoutConfirmed, isNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(logoutConfirmed, isTrue);
  });

  testWidgets('assistant conversation remains when the current page changes',
      (tester) async {
    Widget buildSheet(String screen) {
      return MaterialApp(
        home: Scaffold(
          body: RoleAssistantSheet(
            role: 'processor',
            screen: screen,
            title: 'Processor Assistant',
            accentColor: Colors.green,
            contextBuilder: () => const {},
            showCloseButton: false,
          ),
        ),
      );
    }

    await tester.pumpWidget(buildSheet('processor.inventory'));
    expect(find.text('Current focus: batch inventory'), findsOneWidget);
    final session = RoleAssistantSessionController.forRole('processor');
    final welcome = session.messages.single.content;

    await tester.pumpWidget(buildSheet('processor.reports'));
    await tester.pump();

    expect(find.text('Current focus: reports and manifests'), findsOneWidget);
    expect(session.messages.single.content, welcome);
    expect(find.text(welcome), findsOneWidget);
  });

  testWidgets('shared dashboard motion stops when reduced motion is enabled',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Column(
              children: [
                PulseWidget(child: Text('Scanner ready')),
                Expanded(child: ShimmerLoader(itemCount: 2)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Scanner ready'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
