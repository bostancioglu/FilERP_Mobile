import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/erp_motion.dart';

/// Keeps the existing modal lock during document writes. Close only this
/// route, never a different page or a dialog opened during the request.
///
/// With a [button] on screen the progress is drawn in that button and the
/// route only blocks input. Without one it is drawn in the middle.
class ErpSaveProgress {
  final _saved = ValueNotifier(false);
  late final DialogRoute<void> _route;
  final bool _still;
  final ErpSaveButtonState? _button;
  final String _success;

  ErpSaveProgress(BuildContext context,
      {String label = 'Kaydediliyor...',
      String success = 'Kaydedildi',
      GlobalKey<ErpSaveButtonState>? button})
      : _still = ErpMotion.reduced(context),
        _button = button?.currentState,
        _success = success {
    final inPlace = _button != null;
    _route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: inPlace ? Colors.transparent : Colors.black54,
      builder: (_) => PopScope(
        canPop: false,
        child: ValueListenableBuilder<bool>(
          valueListenable: _saved,
          // The page below a modal route is hidden from screen readers, so
          // the status is announced from here.
          builder: (_, done, __) => inPlace
              ? Semantics(
                  liveRegion: true,
                  label: done ? success : label,
                  child: const SizedBox.expand())
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: ErpSaveStatus(
                          done: done, label: label, success: success),
                    ),
                  ),
                ),
        ),
      ),
    );
    _button?._begin(label);
    Navigator.of(context).push(_route);
    _route.completed.whenComplete(_saved.dispose);
  }

  /// After a final save the button stays green while its page closes.
  Future<void> finish({required bool finalSave}) async {
    if (!finalSave) return close();
    if (_route.isActive) _button?._finish(_success);
    if (!_still && _route.isCurrent) {
      _saved.value = true;
      await Future<void>.delayed(const Duration(milliseconds: 520));
    }
    _unlock();
  }

  /// Releases the lock and turns the button back into itself.
  void close() {
    _button?._reset();
    _unlock();
  }

  void _unlock() {
    if (!_route.isActive) return;
    if (_route.isCurrent) {
      _route.navigator!.pop();
    } else {
      _route.navigator!.removeRoute(_route);
    }
  }
}

enum _SaveStage { idle, busy, slow, done }

/// A save button that shrinks to a spinner, and opens green once the save is
/// confirmed. [ErpSaveProgress] drives it through its key.
class ErpSaveButton extends StatefulWidget {
  const ErpSaveButton({super.key, required this.child, this.radius});
  final Widget child;

  /// Corner radius of [child]; the theme's filled button when omitted.
  final double? radius;

  @override
  State<ErpSaveButton> createState() => ErpSaveButtonState();
}

class ErpSaveButtonState extends State<ErpSaveButton> {
  /// A spinner alone is enough at first; a slow connection gets words.
  static const slowAfter = Duration(milliseconds: 1500);

  /// The choice dialog is still fading out over the button when a save starts.
  /// Input is locked and the request is on its way; only the drawing waits.
  static const _afterDialog = Duration(milliseconds: 140);

  _SaveStage _stage = _SaveStage.idle;
  String _label = '';
  Timer? _next;

  void _go(_SaveStage stage, [String? label]) {
    _next?.cancel();
    if (!mounted) return;
    setState(() {
      _stage = stage;
      _label = label ?? _label;
    });
  }

  void _begin(String label) {
    void busy() {
      _go(_SaveStage.busy, label);
      _next = Timer(slowAfter, () => _go(_SaveStage.slow));
    }

    if (ErpMotion.reduced(context)) return busy();
    _go(_SaveStage.idle, label);
    _next = Timer(_afterDialog, busy);
  }

  void _finish(String label) => _go(_SaveStage.done, label);
  void _reset() => _go(_SaveStage.idle);

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  double _radius(BuildContext context, double height) {
    final shape = Theme.of(context)
        .filledButtonTheme
        .style
        ?.shape
        ?.resolve(const <WidgetState>{});
    final radius = widget.radius ??
        (shape is RoundedRectangleBorder
            ? shape.borderRadius.resolve(Directionality.of(context)).topLeft.x
            : height / 2);
    return math.min(radius, height / 2);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = ErpMotion.reduced(context);
    final idle = _stage == _SaveStage.idle, done = _stage == _SaveStage.done;
    final ink = done ? Colors.white : scheme.onPrimary;
    Duration ms(int value) =>
        still ? Duration.zero : Duration(milliseconds: value);

    return Stack(fit: StackFit.passthrough, children: [
      IgnorePointer(
          ignoring: !idle,
          child: AnimatedOpacity(
              // Leaves at once and returns after the shape has grown back.
              opacity: idle ? 1 : 0,
              duration: idle ? ms(220) : Duration.zero,
              curve: const Interval(.6, 1),
              child: widget.child)),
      Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedOpacity(
              opacity: idle ? 0 : 1,
              duration: idle ? ms(220) : Duration.zero,
              curve: const Interval(.6, 1),
              child: LayoutBuilder(builder: (context, box) {
                final small = _stage == _SaveStage.busy && !still;
                final height = box.maxHeight;
                return Center(
                  child: AnimatedContainer(
                    duration: ms(idle ? 200 : 300),
                    curve: ErpMotion.easeOut,
                    width: small ? math.min(height, box.maxWidth) : box.maxWidth,
                    height: height,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                        color: done ? const Color(0xff007757) : scheme.primary,
                        borderRadius: BorderRadius.circular(
                            small ? height / 2 : _radius(context, height))),
                    // Laid out at full width, so words never wrap or squeeze
                    // while the shape around them changes.
                    child: OverflowBox(
                      minWidth: box.maxWidth,
                      maxWidth: box.maxWidth,
                      child: idle
                          ? const SizedBox.shrink()
                          : ErpStatusSwitch(
                              child: _content(ink, small, done, still)),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _content(Color ink, bool small, bool done, bool still) {
    final mark = done
        ? ErpCheck(color: ink, size: 21)
        : still
            ? Icon(Icons.hourglass_top_rounded, color: ink, size: 19)
            : SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: ink));
    return Padding(
      key: ValueKey(_stage),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: small
          ? Center(child: mark)
          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              mark,
              const SizedBox(width: 10),
              Flexible(
                  child: Text(_label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 15))),
            ]),
    );
  }
}

class ErpSaveStatus extends StatelessWidget {
  const ErpSaveStatus(
      {super.key,
      required this.done,
      this.label = 'Kaydediliyor...',
      this.success = 'Kaydedildi'});
  final bool done;
  final String label, success;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = done ? Colors.white : scheme.onPrimary;
    final still = ErpMotion.reduced(context);
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: still ? Duration.zero : ErpMotion.feedback,
        decoration: BoxDecoration(
          color: done ? const Color(0xff007757) : scheme.primary,
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(minHeight: 50),
        child: ErpStatusSwitch(
          child: Row(
              key: ValueKey(done),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (done)
                  ErpCheck(color: ink, size: 21)
                else if (still)
                  Icon(Icons.hourglass_top_rounded, color: ink, size: 19)
                else
                  SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: ink)),
                const SizedBox(width: 10),
                Flexible(
                    child: Text(done ? success : label,
                        style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            decoration: TextDecoration.none))),
              ]),
        ),
      ),
    );
  }
}
