import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/models/recipe.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../motion/motion.dart';
import 'app_card.dart';

/// Shared photo box with an illustrated fallback.
class _RecipePhoto extends StatelessWidget {
  const _RecipePhoto({
    required this.recipe,
    required this.height,
    this.width = double.infinity,
    this.radius = const BorderRadius.vertical(top: Radius.circular(20)),
  });

  final Recipe recipe;
  final double height;
  final double width;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(
      'assets/illustrations/recipe_cover.webp',
      cacheWidth: (height * 1.8 * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 1200),
      fit: BoxFit.cover,
      alignment: Alignment.topRight,
      excludeFromSemantics: true,
    );
    final url = AppConfig.networkImagesEnabled ? recipe.imageUrl : null;
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: width,
        child: url == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                fadeInDuration: reduceMotion(context)
                    ? Duration.zero
                    : AppMotion.base,
                fadeOutDuration: Duration.zero,
                // Cards are at most screen-width; never decode larger.
                memCacheWidth:
                    (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context))
                        .round(),
                placeholder: (_, __) => fallback,
                errorWidget: (_, __, ___) => fallback,
              ),
      ),
    );
  }
}

/// The text and scrim grow together, even for a long recipe title.
class RecipeHeroCard extends StatelessWidget {
  const RecipeHeroCard({super.key, required this.recipe, required this.onTap});

  final Recipe recipe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final need = recipe.missingIngredients.length;
    final text = Theme.of(context).textTheme;
    final have = recipe.availableIngredients.length;
    return Semantics(
      button: true,
      child: PressableScale(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            children: [
              Positioned.fill(
                child: _RecipePhoto(
                  recipe: recipe,
                  height: 244,
                  radius: BorderRadius.zero,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 66),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 60, 18, 18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00112219),
                        Color(0xCC10241D),
                        Color(0xF510241D),
                      ],
                      stops: [0, .4, 1],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipe.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display(
                          30,
                          color: AppColors.onInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${recipe.cookingMinutes} min   ·   ${need == 0 ? 'All ingredients on hand' : '$have on hand, $need to buy'}',
                              style: text.labelMedium?.copyWith(
                                color: AppColors.onInk,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const CircleAvatar(
                            radius: 19,
                            backgroundColor: AppColors.butter,
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 21,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact recipe row for secondary suggestions and the Recipes list.
class RecipeCard extends StatelessWidget {
  const RecipeCard({super.key, required this.recipe, this.onTap});

  final Recipe recipe;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          _RecipePhoto(
            recipe: recipe,
            height: 64,
            width: 64,
            radius: AppRadii.cardSm,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recipe.title,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${recipe.cookingMinutes} min  ·  ${recipe.availabilityPercent}% ready'
                  '${recipe.missingIngredients.isEmpty ? '' : '  ·  need ${recipe.missingIngredients.length}'}',
                  style: text.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(right: AppSpacing.sm),
            child: Icon(Icons.chevron_right, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }
}
