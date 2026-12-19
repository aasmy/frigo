import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/strings.dart';
import '../../core/models/user_preferences.dart';
import '../../core/repositories/preferences_repository.dart';
import '../../core/routing/route_names.dart';
import '../../core/services/ads/tracking_consent.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/frigo_illustration.dart';
import '../../shared/widgets/frigo_logo.dart';
import '../../shared/widgets/kitchen_choices.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pager = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _next() {
    if (reduceMotion(context)) {
      _pager.jumpToPage(_page + 1);
    } else {
      _pager.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  void _finish() {
    ref.read(preferencesProvider.notifier).completeOnboarding();
    context.go(Routes.home);
    TrackingConsent.requestIfNeeded();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final slides = [
      (
        art: FrigoArt.onboardingScan,
        paper: const Color(0xFFAFCADD),
        title: strings.scanTitle,
        body: strings.scanBody,
      ),
      (
        art: FrigoArt.onboardingTrack,
        paper: const Color(0xFFCDD1AA),
        title: strings.trackTitle,
        body: strings.trackBody,
      ),
      (
        art: FrigoArt.onboardingCook,
        paper: const Color(0xFFE7C9BD),
        title: strings.cookTitle,
        body: strings.cookBody,
      ),
    ];
    final last = _page == slides.length;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pager,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    for (final slide in slides)
                      LayoutBuilder(
                        builder: (context, box) {
                          final inset = MediaQuery.paddingOf(context).top;
                          final width = box.maxWidth;
                          final height = (box.maxHeight * .46).clamp(
                            width * .62,
                            width * .86,
                          );
                          return SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ClipRRect(
                                  borderRadius:
                                      const BorderRadiusDirectional.only(
                                        bottomEnd: Radius.circular(84),
                                      ),
                                  child: ColoredBox(
                                    color: slide.paper,
                                    child: Column(
                                      children: [
                                        Padding(
                                          padding: EdgeInsets.fromLTRB(
                                            20,
                                            inset + 10,
                                            12,
                                            6,
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              const FrigoWordmark(markSize: 32),
                                              TextButton(
                                                onPressed: _finish,
                                                style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      AppColors.ink,
                                                ),
                                                child: Text(strings.skip),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ShaderMask(
                                          blendMode: BlendMode.dstIn,
                                          shaderCallback: (rect) =>
                                              const LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                colors: [
                                                  Colors.transparent,
                                                  Colors.black,
                                                ],
                                                stops: [0, .05],
                                              ).createShader(rect),
                                          child: Image.asset(
                                            slide.art.path,
                                            width: width,
                                            height: height,
                                            alignment: Alignment.topCenter,
                                            fit: BoxFit.cover,
                                            cacheWidth:
                                                (height *
                                                        4 /
                                                        3 *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .ceil()
                                                    .clamp(1, 1200),
                                            excludeFromSemantics: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    26,
                                    box.maxHeight > 630 ? 40 : 24,
                                    22,
                                    14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        slide.title,
                                        style: AppTypography.display(
                                          (width * .119).clamp(34, 55),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        slide.body,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.copyWith(
                                              color: AppColors.textSecondary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    const _PreferenceStep(),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(26, 12, 22, 24),
                child: Row(
                  children: [
                    Semantics(
                      label: strings.stepOfFour(_page + 1),
                      excludeSemantics: true,
                      child: Row(
                        children: [
                          Text(
                            '0${_page + 1}',
                            style: AppTypography.display(24),
                          ),
                          Container(
                            width: 24,
                            height: 1,
                            color: AppColors.textTertiary,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          Text(
                            '04',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FilledButton(
                          onPressed: last ? _finish : _next,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  last
                                      ? strings.openKitchen
                                      : strings.continueLabel,
                                ),
                              ),
                              const SizedBox(width: 18),
                              const Icon(Icons.arrow_forward_rounded, size: 21),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreferenceStep extends ConsumerWidget {
  const _PreferenceStep();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final prefs = ref.watch(preferencesProvider);
    final notifier = ref.read(preferencesProvider.notifier);
    final text = Theme.of(context).textTheme;
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FrigoWordmark(markSize: 32),
            const SizedBox(height: 36),
            Text(strings.cookingQuestion, style: text.displaySmall),
            const SizedBox(height: 12),
            Text(
              strings.cookingHint,
              style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 32),
            KitchenChoices(
              title: strings.diet,
              options: DietPreference.values,
              selection: prefs.diet,
              label: strings.dietLabel,
              select: (d) => notifier.update((p) => p.copyWith(diet: d)),
            ),
            const SizedBox(height: 28),
            KitchenChoices(
              title: strings.cookingTime,
              options: MaxCookingTime.values,
              selection: prefs.maxCookingTime,
              label: strings.cookingLimit,
              select: (t) =>
                  notifier.update((p) => p.copyWith(maxCookingTime: t)),
            ),
          ],
        ),
      ),
    );
  }
}
