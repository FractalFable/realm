import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_tables/src/cubit/floor_plan_cubit.dart';

import '../sample_tables.dart';

void main() {
  const spot = TableSpot(x: 1, y: 1);
  final one = sampleTable('1', spot: spot);
  final two = sampleTable('2');
  final terrace = sampleTable('3', zone: 'Terrace');
  late FloorPlanCubit cubit;
  setUp(() => cubit = FloorPlanCubit([one, two, terrace]));
  tearDown(() => cubit.close());

  test('shows the first zone, with nothing to save', () {
    expect(cubit.state.zones, [null, 'Terrace']);
    expect(cubit.state.zone, isNull);
    expect(cubit.state.placed, {one: spot});
    expect(cubit.state.unplaced, [two]);
    expect(cubit.state.selected, isNull);
    expect(cubit.state.changes, isEmpty);
  });

  test('puts a new table next to the others, and chooses it', () {
    cubit.place(two);
    const next = TableSpot(x: 5, y: 1);
    expect(cubit.state.placed, {one: spot, two: next});
    expect(cubit.state.selected, two);
    expect(cubit.state.changes, {two.id: next});
  });

  test('keeps a table on the plan', () {
    cubit.put(one, const TableSpot(x: -3, y: 99));
    expect(cubit.state.placed[one], const TableSpot(x: 0, y: planRows - 3));
  });

  test('knows when everything is back where it was', () {
    cubit.remove(one);
    expect(cubit.state.changes, {one.id: null});
    expect(cubit.state.selected, isNull);
    expect(cubit.state.unplaced, [one, two]);
    cubit.put(one, spot);
    expect(cubit.state.changes, isEmpty);
  });

  test('sends a change again if saving it failed, also if it is undone', () {
    cubit
      ..place(two)
      ..saveFailed([two.id])
      ..remove(two);
    expect(cubit.state.changes, {two.id: null});
  });

  test('keeps the changes in a zone when showing another', () {
    cubit
      ..place(two)
      ..showZone('Terrace');
    expect(cubit.state.selected, isNull);
    expect(cubit.state.placed, isEmpty);
    // The first zone does not take up room here.
    cubit.place(terrace);
    expect(cubit.state.placed, {terrace: spot});
    expect(cubit.state.changes.keys, [two.id, terrace.id]);
  });
}
