import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/l10n/strings.dart';
import 'package:pantry_ai/shared/widgets/unit_field.dart';

void main() {
  testWidgets('custom units require text and preserve spaces while typing', (
    tester,
  ) async {
    final form = GlobalKey<FormState>();
    var value = 'loaf';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Form(
            key: form,
            child: StatefulBuilder(
              builder: (context, setState) => UnitField(
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    final custom = find.text('Custom…').last;
    await tester.ensureVisible(custom);
    await tester.pumpAndSettle();
    await tester.tap(custom);
    await tester.pumpAndSettle();
    expect(form.currentState!.validate(), isFalse);
    final input = find.byType(TextFormField);
    await tester.enterText(input, '   ');
    await tester.pump();
    expect(form.currentState!.validate(), isFalse);
    await tester.enterText(input, 'small ');
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'small ',
    );
    await tester.enterText(input, 'small tray ');
    await tester.pump();
    expect(form.currentState!.validate(), isTrue);
    expect(value, 'small tray');
  });
}
