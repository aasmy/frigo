import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';

/// Each scene keeps its original framing as the available width changes.
enum FrigoArt {
  emptyKitchen('empty_kitchen'),
  emptyShopping('empty_shopping'),
  emptyRecipes('empty_recipes'),
  scanSuccess('scan_success'),
  offline('offline'),
  onboardingScan('onboarding_scan', 4 / 3),
  onboardingTrack('onboarding_track', 4 / 3),
  onboardingCook('onboarding_cook', 4 / 3);

  const FrigoArt(this.file, [this.aspectRatio = 16 / 9]);
  final String file;
  final double aspectRatio;

  String get path => 'assets/illustrations/$file.webp';
}

class FrigoIllustration extends StatelessWidget {
  const FrigoIllustration(
    this.art, {
    super.key,
  });

  final FrigoArt art;

  @override
  Widget build(BuildContext context) {
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: AspectRatio(
          aspectRatio: art.aspectRatio,
          child: ClipRRect(
            borderRadius: AppRadii.cardLg,
            child: LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.devicePixelRatioOf(context);
                return Image.asset(
                  art.path,
                  cacheWidth: (box.maxWidth * scale).ceil().clamp(1, 1200),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
