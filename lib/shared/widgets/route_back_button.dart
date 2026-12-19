import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

extension RouteExit on BuildContext {
  void popOrGo(String fallback) {
    if (canPop()) {
      pop();
    } else {
      go(fallback);
    }
  }
}

/// A standalone link has no previous screen on the navigation stack.
class RouteBackButton extends StatelessWidget {
  const RouteBackButton(this.fallback, {super.key});

  final String fallback;

  @override
  Widget build(BuildContext context) =>
      BackButton(onPressed: () => context.popOrGo(fallback));
}
