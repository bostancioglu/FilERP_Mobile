import 'package:flutter/material.dart';
import '../login/login_page.dart';

/// The launch artwork and form now share one animation and one route.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});
  @override
  Widget build(BuildContext context) => const LoginPage();
}
