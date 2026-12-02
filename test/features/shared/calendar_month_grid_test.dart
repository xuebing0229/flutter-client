import 'package:flutter/material.dart';
import 'package:flutter_app/features/shared/presentation/calendar_month_grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('calendar preserves Sunday alignment and leap-year days', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: buildCalendarMonthGrid(
          month: DateTime(2024, 2),
          cellHeight: 40,
          dayBuilder: (date) => Text('${date.day}'),
        ),
      ),
    ));
    final grid = tester.widget<GridView>(find.byType(GridView));
    expect(grid.childrenDelegate.estimatedChildCount, 35);
    expect(find.text('29'), findsOneWidget);
    expect(find.text('30'), findsNothing);
    expect(tester.getTopLeft(find.text('1')).dx,
        greaterThan(tester.getTopLeft(find.text('4')).dx));
  });
}
