import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/recipe_strings.dart';
import '../../l10n/strings.dart';
import '../../core/services/images/image_resolver.dart';
import '../../core/services/images/recipe_photo_url.dart';
import '../../core/models/recipe.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../motion/motion.dart';
import '../../core/services/ai/recipe_templates.dart';

/// Shared photo box with an illustrated fallback.
class RecipePhoto extends StatelessWidget {
  const RecipePhoto({
    super.key,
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
    final pixels =
        ((width.isFinite ? width : MediaQuery.sizeOf(context).width) *
                MediaQuery.devicePixelRatioOf(context))
            .ceil();
    final local = kRecipeTemplates.any((template) => template.id == recipe.id);
    final fallback = Image.asset(
      local
          ? 'assets/illustrations/${recipe.id}.webp'
          : 'assets/illustrations/recipe_cover.webp',
      cacheWidth: pixels.clamp(1, 1200),
      fit: BoxFit.cover,
      alignment: local ? Alignment.center : Alignment.topRight,
      excludeFromSemantics: true,
    );
    final url = local ? null : recipePhotoUrl(recipe.imageUrl);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: width,
        child: url == null
            ? fallback
            : ListenableBuilder(
                listenable: ImageResolver.instance.online,
                builder: (context, _) => !ImageResolver.instance.enabled
                    ? fallback
                    : CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        fadeInDuration: reduceMotion(context)
                            ? Duration.zero
                            : AppMotion.base,
                        fadeOutDuration: Duration.zero,
                        memCacheWidth: pixels,
                        placeholder: (_, __) => fallback,
                        errorWidget: (_, __, ___) => fallback,
                      ),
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
                child: RecipePhoto(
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
                        context.strings.recipeTitle(recipe),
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
                              '${context.strings.shortMinutes(recipe.cookingMinutes)}   ·   ${need == 0 ? context.strings.allOnHand : context.strings.groupedIngredientCounts(have, need)}',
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
    final need = recipe.missingIngredients.length;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            RecipePhoto(
              recipe: recipe,
              height: 92,
              width: 104,
              radius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                bottomRight: Radius.circular(26),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.strings
                        .shortMinutes(recipe.cookingMinutes)
                        .toUpperCase(),
                    style: AppTypography.caption.copyWith(
                      color: AppColors.clay,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    context.strings.recipeTitle(recipe),
                    style: AppTypography.display(21),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    need == 0
                        ? context.strings.everythingOnHand
                        : context.strings.groupedIngredientCounts(
                            recipe.availableIngredients.length,
                            need,
                          ),
                    style: text.labelMedium?.copyWith(
                      color: need == 0
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
