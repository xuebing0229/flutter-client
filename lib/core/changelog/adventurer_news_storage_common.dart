int? parseLastSeenBuild(String? raw) {
  final value = int.tryParse(raw?.trim() ?? '');
  return value != null && value >= 0 ? value : null;
}
