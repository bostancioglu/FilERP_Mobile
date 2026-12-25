import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Uses Android's native edit control for terminals that inject scanner input
/// directly into the focused Android view.
class TerminalBarcodeInput extends StatefulWidget {
  const TerminalBarcodeInput({
    super.key,
    required this.controller,
    required this.onSubmitted,
    required this.keyboardEnabled,
    required this.clipboardEnabled,
    required this.hint,
    this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final bool keyboardEnabled;
  final bool clipboardEnabled;
  final String hint;
  final ValueChanged<String>? onChanged;

  @override
  State<TerminalBarcodeInput> createState() => _TerminalBarcodeInputState();
}

class _TerminalBarcodeInputState extends State<TerminalBarcodeInput> {
  static const _viewType = 'filerp/terminal_barcode_input';
  MethodChannel? _channel;
  bool _updatingFromNative = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sendText);
  }

  @override
  void didUpdateWidget(covariant TerminalBarcodeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.keyboardEnabled != oldWidget.keyboardEnabled) {
      _channel?.invokeMethod<void>('setKeyboard', widget.keyboardEnabled);
    }
    if (widget.hint != oldWidget.hint) {
      _channel?.invokeMethod<void>('setHint', widget.hint);
    }
    if (widget.clipboardEnabled != oldWidget.clipboardEnabled) {
      _channel?.invokeMethod<void>(
          'setClipboardEnabled', widget.clipboardEnabled);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sendText);
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _sendText() async {
    if (!_updatingFromNative) {
      await _channel?.invokeMethod<void>('setText', widget.controller.text);
    }
  }

  void _connect(int id) {
    if (!mounted) return;
    final channel = MethodChannel('$_viewType/$id');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      final text = call.arguments;
      if (!mounted || text is! String) return;
      switch (call.method) {
        case 'changed':
          _updatingFromNative = true;
          widget.controller.text = text;
          _updatingFromNative = false;
          widget.onChanged?.call(text);
        case 'submit':
          widget.onSubmitted(text);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PlatformViewLink(
      viewType: _viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      ),
      onCreatePlatformView: (params) {
        final controller = PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: _viewType,
          layoutDirection: Directionality.of(context),
          creationParams: {
            'hint': widget.hint,
            'keyboardEnabled': widget.keyboardEnabled,
            'clipboardEnabled': widget.clipboardEnabled,
            'text': widget.controller.text,
            'textColor': colors.onSurface.toARGB32(),
            'hintColor': colors.onSurfaceVariant.toARGB32(),
          },
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )..addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
        controller.addOnPlatformViewCreatedListener(_connect);
        controller.create();
        return controller;
      },
    );
  }
}
