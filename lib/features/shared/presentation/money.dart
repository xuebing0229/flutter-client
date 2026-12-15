/// Cards, editors and receipts omit decimals for whole amounts.
String formatMoney(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}
