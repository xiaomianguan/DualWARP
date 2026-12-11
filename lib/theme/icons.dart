part of 'theme.dart';

const _solarIcons = FIcons(
  arrowLeft: _SolarIcon(ArrowLeftLinearIcon()),
  calendar: _SolarIcon(CalendarLinearIcon()),
  check: _SolarIcon(CheckLinearIcon()),
  chevronDown: _SolarIcon(AltArrowDownLinearIcon()),
  chevronLeft: _SolarIcon(AltArrowLeftLinearIcon()),
  chevronRight: _SolarIcon(AltArrowRightLinearIcon()),
  chevronUp: _SolarIcon(AltArrowUpLinearIcon()),
  chevronsUpDown: _SolarIcon(SortVerticalLinearIcon()),
  circleAlert: _SolarIcon(DangerCircleLinearIcon()),
  clock4: _SolarIcon(ClockCircleLinearIcon()),
  ellipsis: _SolarIcon(MenuDotsLinearIcon()),
  error: _SolarIcon(DangerCircleLinearIcon()),
  eye: _SolarIcon(EyeLinearIcon()),
  eyeClosed: _SolarIcon(EyeClosedLinearIcon()),
  gripHorizontal: _SolarIcon(MenuDotsLinearIcon()),
  gripVertical: _SolarIcon(MenuDotsVerticalLinearIcon()),
  loader: _SolarIcon(RefreshLinearIcon()),
  loaderCircle: _SolarIcon(RefreshCircleLinearIcon()),
  loaderPinwheel: _SolarIcon(RefreshLinearIcon()),
  search: _SolarIcon(MagnifierLinearIcon()),
  userRound: _SolarIcon(UserRoundedLinearIcon()),
  x: _SolarIcon(CloseLinearIcon()),
);

class _SolarIcon implements FIcon {
  const _SolarIcon(this.icon);

  final Widget icon;

  @override
  Widget call(BuildContext context, {String? semanticsLabel}) =>
      semanticsLabel == null
      ? icon
      : Semantics(label: semanticsLabel, child: icon);
}
