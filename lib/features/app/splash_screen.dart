import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/repositories/preferences_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/frigo_logo.dart';
import '../scan/controller/receipt_picker.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with WidgetsBindingObserver {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _open();
  }

  Future<void> _open() async {
    if (!mounted || _started || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final recovery = ref.read(receiptRecoveryProvider);
    // Android can recreate Frigo behind the still-visible photo picker.
    if (recovery?.pending == true &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _started = true;
    final onboarded = ref.read(preferencesProvider).onboardingComplete;
    final pick = recovery == null ? null : await recovery.take();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final router = GoRouter.of(context);
    router.go(onboarded ? Routes.home : Routes.onboarding);
    if (onboarded && pick != null) router.push(Routes.scan, extra: pick);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: const Center(child: FrigoLogo(size: 64)),
    );
  }
}
