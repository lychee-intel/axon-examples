import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/filter_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('filter editor applies sub-hertz band edges', (tester) async {
    late List<FilterEntry> applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showFilterSheet(
                context,
                filters: [
                  FilterEntry(
                    kind: FilterKind.bandPass,
                    cutoffHz: 0.4,
                    cutoff2Hz: 70,
                  ),
                  FilterEntry(kind: FilterKind.notch, cutoffHz: 50, order: 1),
                ],
                onApply: (filters) => applied = filters,
                sampleRateHz: 250,
              ),
              child: const Text('Edit filters'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Edit filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50.0 Hz'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>)).value,
      1,
    );
    await tester.tap(find.text('0.4–70.0 Hz'));
    await tester.pumpAndSettle();

    final sliders = find.byType(Slider);
    final lower = tester.widget<Slider>(sliders.at(0));
    expect(lower.min, 0.1);
    expect((lower.max - lower.min) / lower.divisions!, closeTo(0.1, 1e-9));
    lower.onChanged!(lower.min);
    await tester.pumpAndSettle();
    final upper = tester.widget<Slider>(sliders.at(1));
    expect(upper.min, 0.2);
    upper.onChanged!(upper.min);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    final stage = applied.first.toStage();
    expect(stage.cutoffHz, 0.1);
    expect(stage.cutoff2Hz, 0.2);
    expect(stage.order, 2);
    expect(applied.last.toStage().order, 1);
  });
}
