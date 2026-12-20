import 'package:flutter/widgets.dart';

import '../../services/reader_preferences.dart';
import '../../services/renderer_capabilities.dart';
import '../wenku/src/performance_preferences.dart';

/// Resolve display policy without rewriting the user's saved animation.
ReaderPageTurnStyle effectiveReaderTurnStyle(
  BuildContext context, {
  required ReaderPageTurnStyle style,
  bool eink = false,
  bool instantSwipe = false,
}) =>
    eink ||
        instantSwipe ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        PerformanceScope.reduceMotionOf(context) ||
        !PerformanceScope.of(context).motion
    ? ReaderPageTurnStyle.none
    : style;

/// Explains why a non-instant saved [style] is currently downgraded to a hard
/// cut, so settings UIs do not silently ignore the user's choice.
String? readerTurnMotionSuppressionReason(
  BuildContext context, {
  required ReaderPageTurnStyle style,
  bool globalEink = false,
  bool einkPreset = false,
  bool instantSwipe = false,
}) {
  if (instantSwipe || style == ReaderPageTurnStyle.none) return null;
  if (globalEink) {
    return '全局墨水屏模式已开启，翻页动效已强制停用';
  }
  if (einkPreset) {
    return '当前使用墨水屏纸色，翻页动效已停用，切换其他纸色即可恢复';
  }
  if (usesSoftwareGpuRendering || !PerformanceScope.of(context).motion) {
    return '当前设备已启用低动效性能模式，翻页动效已停用';
  }
  if (MediaQuery.accessibleNavigationOf(context)) {
    return '系统无障碍浏览已开启，翻页已降级为无动画';
  }
  if (MediaQuery.disableAnimationsOf(context) ||
      PerformanceScope.reduceMotionOf(context)) {
    return '系统已开启减弱动态效果或关闭动画，翻页已降级为无动画';
  }
  return null;
}
