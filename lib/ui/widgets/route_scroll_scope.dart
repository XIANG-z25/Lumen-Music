import 'package:flutter/widgets.dart';

/// Associates the active navigation history slot [routeKey] with descendant
/// scroll views so popping back restores the exact scroll offset while fresh
/// navigations start at top.
class RouteStorageScope extends InheritedWidget {
  final String routeKey;

  const RouteStorageScope({
    super.key,
    required this.routeKey,
    required super.child,
  });

  static PageStorageKey<String> scrollKey(BuildContext context, String slot) {
    final scope = context.dependOnInheritedWidgetOfExactType<RouteStorageScope>();
    final prefix = scope?.routeKey ?? 'root';
    return PageStorageKey<String>('scroll-$prefix-$slot');
  }

  @override
  bool updateShouldNotify(covariant RouteStorageScope oldWidget) =>
      oldWidget.routeKey != routeKey;
}
