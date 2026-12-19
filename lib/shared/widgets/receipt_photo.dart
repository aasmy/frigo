import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/receipt_photos.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../motion/motion.dart';

class ReceiptPhoto extends ConsumerWidget {
  const ReceiptPhoto(this.path, {super.key});
  final String? path;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(receiptPhotosProvider).resolve(path);
    if (kIsWeb || source == null || !File(source).existsSync()) {
      return const SizedBox.shrink();
    }
    return IconButton(
      icon: const Icon(CupertinoIcons.photo),
      tooltip: context.strings.seeOriginal,
      onPressed: () => showDialog<void>(
        context: context,
        useSafeArea: false,
        animationStyle: reduceMotion(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Dialog.fullscreen(
            backgroundColor: AppColors.ink,
            child: SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: CloseButton(color: AppColors.onInk),
                  ),
                  Expanded(
                    child: InteractiveViewer(
                      maxScale: 4,
                      child: Image.file(
                        File(source),
                        fit: BoxFit.contain,
                        cacheWidth:
                            (MediaQuery.sizeOf(context).width *
                                    MediaQuery.devicePixelRatioOf(context))
                                .ceil(),
                        errorBuilder: (_, _, _) => Center(
                          child: Text(
                            context.strings.photoFailure,
                            style: const TextStyle(color: AppColors.onInk),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
