import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import 'edit_item_sheet.dart';

class ManualAddItemScreen extends StatelessWidget {
  const ManualAddItemScreen({super.key});

  void _added(BuildContext context, String name) {
    if (!context.canPop()) {
      context.go(Routes.kitchen);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final message = context.strings.addedToKitchen(name);
    context.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // Keep the previous screen's confirmation away from the save button.
  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: Scaffold(
      appBar: AppBar(backgroundColor: AppColors.primarySoft),
      body: SafeArea(
        top: false,
        child: ItemEditor.add(onAdded: (name) => _added(context, name)),
      ),
    ),
  );
}
