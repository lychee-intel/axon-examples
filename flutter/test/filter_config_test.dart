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
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .value,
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

  test('clears unused parameters for low/high-pass and notch filters', () {
    for (final kind in [FilterKind.lowPass, FilterKind.highPass]) {
      final stage = FilterEntry(kind: kind).toStage();
      expect(stage.cutoff2Hz, 0);
      expect(stage.q, 0);
    }
    final notch = FilterEntry(kind: FilterKind.notch, q: 30).toStage();
    expect(notch.cutoff2Hz, 0);
    expect(notch.q, 30);
  });
  test('creates a filter stage without resending stream sample rate', () {
    final stage = FilterEntry(
      kind: FilterKind.bandPass,
      cutoffHz: 8,
      cutoff2Hz: 30,
      order: 4,
      q: 0.7,
    ).toStage();

    expect(stage.kind, FilterKind.bandPass);
    expect(stage.cutoffHz, 8);
    expect(stage.cutoff2Hz, 30);
    expect(stage.order, 4);
    expect(stage.q, 0.7);
  });
}
