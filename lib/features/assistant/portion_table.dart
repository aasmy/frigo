import '../../core/services/nutrition.dart';
import '../../l10n/generated/app_localizations.dart';

enum Nutrient { energy, protein, carbs, fat, fiber, sodium, potassium }

/// One weighed edible portion. Missing values stay absent in every view.
class PortionTable {
  const PortionTable._(this.id, this.basis, this.rows);

  final int id;
  final String basis;
  final Map<Nutrient, ({String label, String value})> rows;

  static PortionTable? measure(
    Nutrition data,
    String food,
    int? grams,
    AppLocalizations strings,
  ) {
    if (grams == null || grams < 1 || grams > 5000) return null;
    final record = data.lookup(food);
    if (record == null || !record.raw) return null;
    final arabic = strings.localeName == 'ar';
    final g = arabic ? 'غ' : 'g';
    final rows = <Nutrient, ({String label, String value})>{};
    for (final field in Nutrient.values) {
      final (label, per100) = switch (field) {
        Nutrient.energy => (strings.foodEnergy, record.energy),
        Nutrient.protein => (strings.foodProtein, record.protein),
        Nutrient.carbs => (strings.foodCarbs, record.carbs),
        Nutrient.fat => (strings.foodFat, record.fat),
        Nutrient.fiber => (strings.foodFiber, record.fiber),
        Nutrient.sodium => (strings.foodSodium, record.sodiumMg),
        Nutrient.potassium => (strings.foodPotassium, record.potassiumMg),
      };
      if (per100 == null) continue;
      // Source values have at most two decimals. Round once after scaling.
      final hundredths = ((per100 * 100).round() * grams + 50) ~/ 100;
      final value = hundredths == 0 && per100 > 0
          ? '<0.01'
          : (hundredths / 100)
                .toStringAsFixed(2)
                .replaceFirst(RegExp(r'\.?0+$'), '');
      final unit = switch (field) {
        Nutrient.energy => arabic ? 'سعرة' : 'kcal',
        Nutrient.sodium || Nutrient.potassium => strings.milligramUnit,
        _ => g,
      };
      rows[field] = (label: label, value: '$value $unit');
    }
    final basis = record.id == data.lookup('chicken breast')?.id
        ? strings.rawChickenReference
        : strings.rawReference;
    return PortionTable._(record.id, basis, Map.unmodifiable(rows));
  }
}
