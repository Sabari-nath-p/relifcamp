import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relief_camp/forms/form_page.dart';
import 'package:relief_camp/screens/shared/reports_screen.dart';
import 'package:relief_camp/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('form validates required and numeric fields before submitting', (tester) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(MaterialApp(
      home: FormPage(
        title: 'Test',
        fields: const [
          FieldSpec('name', 'Name', required: true),
          FieldSpec('count', 'Count', type: FieldType.integer),
        ],
        onSubmit: (values) async => submitted = values,
      ),
    ));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Name is required'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Rice');
    await tester.enterText(find.byType(TextFormField).at(1), 'x');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number'), findsOneWidget);
    expect(submitted, isNull);
    await tester.enterText(find.byType(TextFormField).at(1), '7');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(submitted, {'name': 'Rice', 'count': 7});
  });

  testWidgets('a saved draft is restored', (tester) async {
    SharedPreferences.setMockInitialValues({'draft_x': '{"name":"Half typed"}'});
    await tester.pumpWidget(MaterialApp(
      home: FormPage(title: 'Test', draftKey: 'x', fields: const [FieldSpec('name', 'Name')], onSubmit: (_) async {}),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Half typed'), findsOneWidget);
    expect(find.text('Saved draft restored'), findsOneWidget);
  });

  testWidgets('async view shows errors and reloads on retry', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AsyncView<int>(
          load: () async => ++calls == 1 ? throw StateError('boom') : calls,
          builder: (context, data, reload) => ListView(children: [TextButton(onPressed: reload, child: Text('value $data'))]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('boom'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('value 2'));
    await tester.pumpAndSettle();
    expect(find.text('value 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('CSV export escapes quotes and neutralises formulas', () {
    expect(toCsv([['a"b', '=SUM(A1)', '-500 g']]), '"a""b","\'=SUM(A1)","-500 g"');
  });
}
