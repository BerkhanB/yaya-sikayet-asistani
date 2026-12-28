import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Keeps a page still while another one covers it. Without this, the hidden
/// page is built again on every step of the keyboard's animation.
class StillWhenCovered extends StatelessWidget {
  final Widget child;

  const StillWhenCovered({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isCovered = !(ModalRoute.isCurrentOf(context) ?? true);
    return MediaQuery(
      data: isCovered
          ? media.copyWith(
              viewInsets: EdgeInsets.zero,
              padding: media.viewPadding,
            )
          : media,
      child: child,
    );
  }
}

/// Room for the keyboard under a web page, given in one step when the keyboard
/// has stopped moving: an official page lays itself out again on every change.
class SettledKeyboardSpace extends StatefulWidget {
  static const settleTime = Duration(milliseconds: 120);

  final Widget child;

  const SettledKeyboardSpace({super.key, required this.child});

  @override
  State<SettledKeyboardSpace> createState() => _SettledKeyboardSpaceState();
}

class _SettledKeyboardSpaceState extends State<SettledKeyboardSpace> {
  double _keyboard = 0;
  double _space = 0;
  Timer? _settle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCovered = !(ModalRoute.isCurrentOf(context) ?? true);
    final keyboard = isCovered ? 0.0 : MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard == _keyboard) return;
    // A closing keyboard uncovers the page, so the page fills it at once.
    if (keyboard < _keyboard) _space = 0;
    _keyboard = keyboard;
    _settle?.cancel();
    _settle = Timer(
      SettledKeyboardSpace.settleTime,
      () => setState(() => _space = _keyboard),
    );
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: _space),
        child: widget.child,
      );
}

/// Gives [pageFocus] the keyboard once the page has finished opening; both
/// animations at the same time stutter.
mixin FocusAfterOpening<T extends StatefulWidget> on State<T> {
  final pageFocus = FocusNode();
  Animation<double>? _opening;

  /// False for a page that only sometimes opens for typing.
  bool get focusesAfterOpening => true;

  @override
  void initState() {
    super.initState();
    if (!focusesAfterOpening) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final opening = ModalRoute.of(context)?.animation;
      if (opening == null || opening.isCompleted) {
        pageFocus.requestFocus();
      } else {
        _opening = opening..addStatusListener(_onOpening);
      }
    });
  }

  void _onOpening(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _opening?.removeStatusListener(_onOpening);
    _opening = null;
    pageFocus.requestFocus();
  }

  @override
  void dispose() {
    _opening?.removeStatusListener(_onOpening);
    pageFocus.dispose();
    super.dispose();
  }
}
