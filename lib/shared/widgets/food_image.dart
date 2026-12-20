import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../motion/motion.dart';

import '../../core/models/enums.dart';
import '../../core/services/images/image_resolver.dart';
import '../../core/theme/app_colors.dart';

/// Rounded thumbnail for a food item.
///
/// Prefer a local photo. Online requests use only a bundled catalog name.
/// Never follow an arbitrary URL from a restored item or receipt draft.
class FoodImage extends StatefulWidget {
  const FoodImage({
    super.key,
    required this.name,
    required this.category,
    this.photoPath,
    this.size = 44,
    this.radius = 12,
    this.framed = true,
    this.localOnly = false,
  });

  final String name;
  final FoodCategory category;
  final String? photoPath;
  final double size;
  final double radius;
  final bool framed;
  final bool localOnly;

  @override
  State<FoodImage> createState() => _FoodImageState();
}

class _FoodImageState extends State<FoodImage> {
  String? _resolved;

  @override
  void initState() {
    super.initState();
    ImageResolver.instance.online.addListener(_onlineChanged);
    _resolve();
  }

  void _onlineChanged() => setState(_resolve);

  @override
  void dispose() {
    ImageResolver.instance.online.removeListener(_onlineChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(FoodImage old) {
    super.didUpdateWidget(old);
    if (old.localOnly != widget.localOnly ||
        old.name != widget.name ||
        old.photoPath != widget.photoPath) {
      _resolve();
    }
  }

  void _resolve() {
    final name = widget.name;
    _resolved = null;
    if (widget.localOnly ||
        name.trim().isEmpty ||
        !ImageResolver.instance.enabled) {
      return;
    }
    final catalog = ImageResolver.instance.quick(name);
    _resolved = catalog;
    if (catalog != null || widget.photoPath != null) return;
    ImageResolver.instance.resolve(name).then((url) {
      if (mounted &&
          !widget.localOnly &&
          widget.name == name &&
          ImageResolver.instance.enabled &&
          url != null) {
        setState(() => _resolved = url);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallback = _Fallback(category: widget.category, size: widget.size);
    final borderRadius = BorderRadius.circular(widget.radius);
    final s = widget.size;

    final pixels = (s * MediaQuery.devicePixelRatioOf(context)).ceil();
    Widget content;
    if (!kIsWeb &&
        widget.photoPath != null &&
        File(widget.photoPath!).existsSync()) {
      content = Image.file(
        File(widget.photoPath!),
        fit: BoxFit.cover,
        cacheWidth: pixels,
        errorBuilder: (_, __, ___) => fallback,
      );
    } else if (_resolved != null && ImageResolver.instance.enabled) {
      content = Padding(
        padding: EdgeInsets.all(widget.framed ? s * 0.1 : 0),
        child: CachedNetworkImage(
          imageUrl: _resolved!,
          fit: BoxFit.contain,
          fadeInDuration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          fadeOutDuration: Duration.zero,
          memCacheWidth: pixels,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        ),
      );
    } else {
      content = fallback;
    }

    return Container(
      height: s,
      width: s,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: widget.framed ? AppColors.surfaceTint : null,
        borderRadius: borderRadius,
        border: widget.framed ? Border.all(color: AppColors.divider) : null,
      ),
      child: content,
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.category, required this.size});
  final FoodCategory category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final side = size * .68;
    // Both categories use the carton illustration.
    final art = category == FoodCategory.drinks ? FoodCategory.dairy : category;
    return Center(
      child: Image.asset(
        'assets/categories/${art.name}.webp',
        width: side,
        height: side,
        cacheWidth: (side * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 240),
        semanticLabel: category.label,
        errorBuilder: (_, __, ___) =>
            Icon(category.icon, size: side, color: AppColors.textSecondary),
      ),
    );
  }
}
