import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/shopping_list_item.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/strings.dart';
import '../../shared/widgets/route_back_button.dart';
import 'edit_item_sheet.dart';

class ManualAddItemScreen extends StatelessWidget {
  const ManualAddItemScreen({super.key, this.purchase});
  final ShoppingListItem? purchase;

  void _added(BuildContext context, String name) {
    if (!context.canPop()) {
      context.go(Routes.kitchen);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final message = context.strings.addedToKitchen(name);
    final router = GoRouter.of(context).routerDelegate;
    context.pop();

    // Only this confirmation follows the caller. Leave undo actions alone.
    messenger.hideCurrentSnackBar();
    late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> notice;
    void dismiss() {
      router.removeListener(dismiss);
      if (messenger.mounted) notice.close();
    }

    notice = messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        onVisible: () => router.addListener(dismiss),
      ),
    );
    notice.closed.whenComplete(() => router.removeListener(dismiss));
  }

  // Keep the previous screen's confirmation away from the save button.
  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: Scaffold(
      appBar: AppBar(
        leading: const RouteBackButton(Routes.kitchen),
        backgroundColor: AppColors.primarySoft,
      ),
      body: SafeArea(
        top: false,
        child: ItemEditor.add(
          purchase: purchase,
          onAdded: (name) => _added(context, name),
        ),
      ),
    ),
  );
}
