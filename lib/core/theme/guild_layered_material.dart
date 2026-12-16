import 'package:flutter/material.dart';

import 'guild_image_backdrop.dart';

// Keep the native widgets, their layout, interactions and semantics. Only
// insert a paint-layer marker into their existing Material.
Widget _backdrop(Widget child) => GuildMaterialBackdrop(child: child);

class GuildAlertDialog extends AlertDialog {
  const GuildAlertDialog({
    super.key,
    super.icon,
    super.iconPadding,
    super.iconColor,
    super.title,
    super.titlePadding,
    super.titleTextStyle,
    super.content,
    super.contentPadding,
    super.contentTextStyle,
    super.actions,
    super.actionsPadding,
    super.actionsAlignment,
    super.actionsOverflowAlignment,
    super.actionsOverflowDirection,
    super.actionsOverflowButtonSpacing,
    super.buttonPadding,
    super.backgroundColor,
    super.elevation,
    super.shadowColor,
    super.surfaceTintColor,
    super.semanticLabel,
    super.insetPadding,
    super.clipBehavior,
    super.shape,
    super.alignment,
    super.constraints,
    super.scrollable,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = GuildImageOverlay.available(context);
    return AlertDialog(
      icon: enabled && title == null && content == null && icon != null ? _backdrop(icon!) : icon,
      iconPadding: iconPadding,
      iconColor: iconColor,
      title: enabled && title != null ? _backdrop(title!) : title,
      titlePadding: titlePadding,
      titleTextStyle: titleTextStyle,
      content: enabled && title == null && content != null ? _backdrop(content!) : content,
      contentPadding: contentPadding,
      contentTextStyle: contentTextStyle,
      actions: enabled && title == null && content == null && icon == null && actions != null
          ? [for (var i = 0; i < actions!.length; i++) i == 0 ? _backdrop(actions![i]) : actions![i]]
          : actions,
      actionsPadding: actionsPadding,
      actionsAlignment: actionsAlignment,
      actionsOverflowAlignment: actionsOverflowAlignment,
      actionsOverflowDirection: actionsOverflowDirection,
      actionsOverflowButtonSpacing: actionsOverflowButtonSpacing,
      buttonPadding: buttonPadding,
      backgroundColor: backgroundColor,
      elevation: elevation,
      shadowColor: shadowColor,
      surfaceTintColor: surfaceTintColor,
      semanticLabel: semanticLabel,
      insetPadding: insetPadding,
      clipBehavior: clipBehavior,
      shape: shape,
      alignment: alignment,
      constraints: constraints,
      scrollable: scrollable,
    );
  }
}

class GuildSimpleDialog extends SimpleDialog {
  const GuildSimpleDialog({
    super.key,
    super.title,
    super.titlePadding,
    super.titleTextStyle,
    super.children,
    super.contentPadding,
    super.contentTextStyle,
    super.backgroundColor,
    super.elevation,
    super.shadowColor,
    super.surfaceTintColor,
    super.semanticLabel,
    super.insetPadding,
    super.clipBehavior,
    super.shape,
    super.alignment,
    super.constraints,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = GuildImageOverlay.available(context);
    return SimpleDialog(
      title: enabled && title != null ? _backdrop(title!) : title,
      titlePadding: titlePadding,
      titleTextStyle: titleTextStyle,
      children: enabled && title == null && children != null
          ? [for (var i = 0; i < children!.length; i++) i == 0 ? _backdrop(children![i]) : children![i]]
          : children,
      contentPadding: contentPadding,
      contentTextStyle: contentTextStyle,
      backgroundColor: backgroundColor,
      elevation: elevation,
      shadowColor: shadowColor,
      surfaceTintColor: surfaceTintColor,
      semanticLabel: semanticLabel,
      insetPadding: insetPadding,
      clipBehavior: clipBehavior,
      shape: shape,
      alignment: alignment,
      constraints: constraints,
    );
  }
}

class GuildDialog extends Dialog {
  const GuildDialog({
    super.key,
    super.backgroundColor,
    super.elevation,
    super.shadowColor,
    super.surfaceTintColor,
    super.insetAnimationDuration,
    super.insetAnimationCurve,
    super.insetPadding,
    super.clipBehavior,
    super.shape,
    super.alignment,
    super.child,
    super.semanticsRole,
    super.constraints,
  });

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: backgroundColor,
    elevation: elevation,
    shadowColor: shadowColor,
    surfaceTintColor: surfaceTintColor,
    insetAnimationDuration: insetAnimationDuration,
    insetAnimationCurve: insetAnimationCurve,
    insetPadding: insetPadding,
    clipBehavior: clipBehavior,
    shape: shape,
    alignment: alignment,
    child: GuildImageOverlay.available(context) && child != null ? _backdrop(child!) : child,
    semanticsRole: semanticsRole,
    constraints: constraints,
  );
}

/// Wrap the first native menu entry. Its Material owns the entire menu,
/// including item gaps, rounded shape, scroll area, and outer padding.
class _BackdropMenuEntry<T> extends PopupMenuEntry<T> {
  const _BackdropMenuEntry(this.entry);

  final PopupMenuEntry<T> entry;
  @override
  double get height => entry.height;
  @override
  bool represents(T? value) => entry.represents(value);
  @override
  State<_BackdropMenuEntry<T>> createState() => _BackdropMenuEntryState<T>();
}

class _BackdropMenuEntryState<T> extends State<_BackdropMenuEntry<T>> {
  @override
  Widget build(BuildContext context) => _backdrop(widget.entry);
}

PopupMenuButton<T> guildPopupMenuButton<T>({
  Key? key,
  required PopupMenuItemBuilder<T> itemBuilder,
  T? initialValue,
  VoidCallback? onOpened,
  PopupMenuItemSelected<T>? onSelected,
  PopupMenuCanceled? onCanceled,
  String? tooltip,
  double? elevation,
  Color? shadowColor,
  Color? surfaceTintColor,
  EdgeInsetsGeometry padding = const EdgeInsets.all(8),
  EdgeInsetsGeometry? menuPadding,
  Widget? child,
  BorderRadius? borderRadius,
  double? splashRadius,
  Widget? icon,
  double? iconSize,
  Offset offset = Offset.zero,
  bool enabled = true,
  ShapeBorder? shape,
  Color? color,
  Color? iconColor,
  bool? enableFeedback,
  BoxConstraints? constraints,
  PopupMenuPosition? position,
  Clip clipBehavior = Clip.none,
  bool useRootNavigator = false,
  AnimationStyle? popUpAnimationStyle,
  RouteSettings? routeSettings,
  ButtonStyle? style,
  bool? requestFocus,
}) => PopupMenuButton<T>(
  key: key,
  itemBuilder: (context) {
    final items = itemBuilder(context);
    if (items.isEmpty || !GuildImageOverlay.available(context)) return items;
    return [_BackdropMenuEntry<T>(items.first), ...items.skip(1)];
  },
  initialValue: initialValue,
  onOpened: onOpened,
  onSelected: onSelected,
  onCanceled: onCanceled,
  tooltip: tooltip,
  elevation: elevation,
  shadowColor: shadowColor,
  surfaceTintColor: surfaceTintColor,
  padding: padding,
  menuPadding: menuPadding,
  child: child,
  borderRadius: borderRadius,
  splashRadius: splashRadius,
  icon: icon,
  iconSize: iconSize,
  offset: offset,
  enabled: enabled,
  shape: shape,
  color: color,
  iconColor: iconColor,
  enableFeedback: enableFeedback,
  constraints: constraints,
  position: position,
  clipBehavior: clipBehavior,
  useRootNavigator: useRootNavigator,
  popUpAnimationStyle: popUpAnimationStyle,
  routeSettings: routeSettings,
  style: style,
  requestFocus: requestFocus,
);

Future<T?> showGuildModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  String? barrierLabel,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  double scrollControlDisabledMaxHeightRatio = 9 / 16,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
  AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
}) => showModalBottomSheet<T>(
  context: context,
  builder: (context) {
    final child = builder(context);
    return GuildImageOverlay.available(context) ? _backdrop(child) : child;
  },
  backgroundColor: backgroundColor,
  barrierLabel: barrierLabel,
  elevation: elevation,
  shape: shape,
  clipBehavior: clipBehavior,
  constraints: constraints,
  barrierColor: barrierColor,
  isScrollControlled: isScrollControlled,
  scrollControlDisabledMaxHeightRatio: scrollControlDisabledMaxHeightRatio,
  useRootNavigator: useRootNavigator,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  showDragHandle: showDragHandle,
  useSafeArea: useSafeArea,
  routeSettings: routeSettings,
  transitionAnimationController: transitionAnimationController,
  anchorPoint: anchorPoint,
  sheetAnimationStyle: sheetAnimationStyle,
  requestFocus: requestFocus,
);


/// Dropdown items are also used to render the closed selector. Only attach
/// the backdrop in the menu route, never in the closed selector or its form.
class GuildDropdownMenuItem<T> extends DropdownMenuItem<T> {
  const GuildDropdownMenuItem({
    super.key,
    super.onTap,
    super.value,
    super.enabled,
    super.alignment,
    required super.child,
  });

  @override
  Widget build(BuildContext context) {
    var inButton = false;
    context.visitAncestorElements((element) {
      if (element.widget is DropdownButton ||
          element.widget is DropdownButtonFormField) {
        inButton = true;
        return false;
      }
      return true;
    });
    final menu = !inButton &&
        ModalRoute.of(context) is PopupRoute &&
        context.findAncestorWidgetOfExactType<Material>()?.type ==
            MaterialType.transparency;
    return DropdownMenuItem<T>(
      onTap: onTap,
      value: value,
      enabled: enabled,
      alignment: alignment,
      child: menu && GuildImageOverlay.available(context)
          ? _backdrop(child)
          : child,
    );
  }
}
