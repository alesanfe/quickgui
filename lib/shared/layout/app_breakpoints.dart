import 'package:flutter/widgets.dart';

/// Central layout bands for the whole app (VISTA responsive spec §7).
///
/// Every width-driven decision goes through here — no raw MediaQuery
/// pixel checks scattered through widgets. The bands:
///
///   < 640    compact   — single column, compact controls
///   640–899  medium    — single pane, nav rail icons
///   900–1199 expanded  — split list+detail, 2-col grids
///   ≥ 1200   wide      — side nav with labels, dense layouts
///
/// Text scale counts too: at 200 % a "900 px" window holds as much as
/// a narrow one, so control density folds in the scaler.
enum AppSizeClass { compact, medium, expanded, wide }

abstract final class AppBreakpoints {
  static const double medium = 640;
  static const double expanded = 900;
  static const double wide = 1200;

  static AppSizeClass classOf(double width) => switch (width) {
    >= wide => AppSizeClass.wide,
    >= expanded => AppSizeClass.expanded,
    >= medium => AppSizeClass.medium,
    _ => AppSizeClass.compact,
  };

  static bool isMediumUp(double width) => width >= medium;
  static bool isExpandedUp(double width) => width >= expanded;
  static bool isWide(double width) => width >= wide;
}

extension AppBreakpointsX on BuildContext {
  double get _width => MediaQuery.sizeOf(this).width;

  AppSizeClass get sizeClass => AppBreakpoints.classOf(_width);
  bool get isCompactWidth => _width < AppBreakpoints.medium;
  bool get isMediumUp => _width >= AppBreakpoints.medium;
  bool get isExpandedUp => _width >= AppBreakpoints.expanded;
  bool get isWide => _width >= AppBreakpoints.wide;

  /// Text enlarged beyond the point where labelled controls still fit
  /// next to each other (≈150 %).
  bool get hasEnlargedText => MediaQuery.textScalerOf(this).scale(1) > 1.5;

  /// App-bar/toolbar controls collapse to icons when space or text
  /// scale leaves no room for labels.
  bool get prefersCompactControls => !isExpandedUp || hasEnlargedText;

  /// App-bar actions earn a visible text label only with real width
  /// and near-normal text — otherwise icon + tooltip (a11y name).
  bool get showsActionLabels =>
      isWide && MediaQuery.textScalerOf(this).scale(1) <= 1.3;
}
