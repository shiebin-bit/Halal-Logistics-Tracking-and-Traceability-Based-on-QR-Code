import 'package:flutter/material.dart';
// 1. Auth & Entry Screens
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/registration_screen.dart';
import 'screens/email_verification_screen.dart';

// 2. Dashboards (Note the /dashboards/ path)
import 'screens/dashboards/processor_dashboard.dart';
import 'screens/dashboards/logistics_dashboard.dart';
import 'screens/dashboards/retailer_dashboard.dart';
import 'screens/dashboards/admin_dashboard.dart';
import 'screens/dashboards/consumer_dashboard.dart'; // We will create this next
import 'theme/halaltrack_theme.dart';

/// Application entry point.
void main() {
  runApp(const HalalLogisticsApp());
}

/// Root widget that defines global theme and app navigation routes.
class HalalLogisticsApp extends StatelessWidget {
  const HalalLogisticsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HalalTrack',
      debugShowCheckedModeBanner: false,
      theme: HalalTrackTheme.light(),

      // The Starting Route
      initialRoute: '/',

      // The Route Map
      routes: {
        '/': (context) => const SplashScreen(),
        '/login': (context) => const LoginScreen(),
        '/register': (context) => const RegistrationScreen(),
        '/verify-email': (context) => const EmailVerificationScreen(),

        // Dashboard Routes
        '/dashboard/processor': (context) => const ProcessorDashboard(),
        '/dashboard/logistics': (context) => const LogisticsDashboard(),
        '/dashboard/retailer': (context) => const RetailerDashboard(),
        '/dashboard/admin': (context) => const AdminDashboard(),
        '/dashboard/consumer': (context) => const ConsumerDashboard(),
      },
    );
  }
}
