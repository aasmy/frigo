import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'edit_item_sheet.dart';

class ManualAddItemScreen extends StatelessWidget {
  const ManualAddItemScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(backgroundColor: AppColors.primarySoft),
    body: const SafeArea(top: false, child: ItemEditor()),
  );
}
