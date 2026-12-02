import 'package:flutter/material.dart';

Widget buildCalendarMonthGrid({
  required DateTime month,
  required Widget Function(DateTime date) dayBuilder,
  double? cellHeight,
}) {
  final firstDay = DateTime(month.year, month.month, 1);
  final firstOffset = firstDay.weekday % 7;
  final dayCount = DateTime(month.year, month.month + 1, 0).day;
  final totalCells = ((firstOffset + dayCount + 6) ~/ 7) * 7;

  return GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    itemCount: totalCells,
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 7,
      mainAxisExtent: cellHeight,
      childAspectRatio: 1.0,
    ),
    itemBuilder: (context, index) {
      final day = index - firstOffset + 1;
      if (day < 1 || day > dayCount) {
        return const SizedBox.shrink();
      }
      return dayBuilder(DateTime(month.year, month.month, day));
    },
  );
}
