import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../motion/motion.dart';

class ReceiptPhoto extends StatelessWidget {
  const ReceiptPhoto(this.path, {super.key});
  final String? path;
  @override
  Widget build(BuildContext context) {
    final source = path;
    if (kIsWeb || source == null || !File(source).existsSync()) {
      return const SizedBox.shrink();
    }
    return IconButton(
      icon: const Icon(CupertinoIcons.photo),
      tooltip: 'See original receipt',
      onPressed: () => showDialog<void>(
        context: context,
        animationStyle: reduceMotion(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (context) => Dialog.fullscreen(
          backgroundColor: AppColors.ink,
          child: SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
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
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Couldn’t open this photo.',
                          style: TextStyle(color: AppColors.onInk),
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
    );
  }
}
