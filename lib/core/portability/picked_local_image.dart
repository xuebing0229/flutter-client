class PickedLocalImage {
  const PickedLocalImage({
    required this.path,
    required this.name,
    this.temporary = false,
  });

  final String path;
  final String name;
  final bool temporary;
}
