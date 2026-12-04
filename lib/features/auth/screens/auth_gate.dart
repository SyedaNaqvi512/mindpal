import 'package:flutter/material.dart';

import '../../../app/app_shell.dart';
import '../../../core/user_scope.dart';
import '../../../core/widgets/app_backdrop.dart';
import '../../../core/widgets/logo_mark.dart';
import '../../account/services/profile_store.dart';
import '../../onboarding/screens/onboarding_screen.dart';
import '../services/auth_service.dart';
import 'choose_gender_screen.dart';
import 'login_screen.dart';

/// Decides what to show: onboarding (first launch), sign in, or the app.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool? _signedIn;
  bool? _seenOnboarding;
  bool _askGender = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    var signedIn = await AuthService.instance.isSignedIn();
    if (signedIn && UserScope.currentId == null) {
      // Signed in, but this phone does not know which account's data to open.
      // Sign out cleanly so the person signs in again and it is opened properly.
      await AuthService.instance.logout();
      signedIn = false;
    }
    final seen = await onboardingSeen();
    if (!mounted) return;
    setState(() {
      _signedIn = signedIn;
      _seenOnboarding = seen;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_signedIn == null || _seenOnboarding == null) {
      return const AppBackdrop(
        child: Scaffold(body: Center(child: LogoMark(size: 88))),
      );
    }
    if (_signedIn! && _askGender) {
      return ChooseGenderScreen(onDone: () => setState(() => _askGender = false));
    }
    if (_signedIn!) {
      return AppShell(onSignedOut: () {
        ProfileStore.instance.clear();
        setState(() => _signedIn = false);
      });
    }
    if (!_seenOnboarding!) {
      return OnboardingScreen(onDone: () => setState(() => _seenOnboarding = true));
    }
    return LoginScreen(
      onSignedIn: () => setState(() {
        _signedIn = true;
        _askGender = AuthService.instance.genderPromptPending;
      }),
    );
  }
}
