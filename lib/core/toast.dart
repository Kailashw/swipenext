import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class _ToastMessage {
  const _ToastMessage(this.text);

  final String text;
}

final ValueNotifier<_ToastMessage?> _currentToast =
    ValueNotifier<_ToastMessage?>(null);

/// Shows a short message at the top of the screen. It never takes touches, so
/// it cannot cover a button the user needs, and it survives route changes.
void showAppToast(String message) {
  _currentToast.value = _ToastMessage(message);
}

/// Wraps the whole app (see `MaterialApp.builder`) and draws the toast.
class ToastHost extends StatefulWidget {
  const ToastHost({super.key, required this.child});

  final Widget child;

  static const Duration visibleFor = Duration(milliseconds: 2600);

  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> {
  Timer? _timer;
  String _text = '';
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _currentToast.addListener(_onToast);
  }

  @override
  void dispose() {
    _currentToast.removeListener(_onToast);
    _timer?.cancel();
    super.dispose();
  }

  void _onToast() {
    final toast = _currentToast.value;
    if (toast == null) return;
    _timer?.cancel();
    setState(() {
      _text = toast.text;
      _visible = true;
    });
    _timer = Timer(ToastHost.visibleFor, () {
      _currentToast.value = null;
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 16,
          right: 16,
          top: MediaQuery.paddingOf(context).top + 10,
          child: IgnorePointer(
            child: AnimatedSlide(
              offset: _visible ? Offset.zero : const Offset(0, -0.6),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: Center(
                  child: Material(
                    color: AppColors.surfaceHigh,
                    elevation: 10,
                    shadowColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Text(
                        _text,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
