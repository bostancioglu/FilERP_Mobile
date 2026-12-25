import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../helpers/barcode_read_feedback.dart';
import '../helpers/barcode_reader_preferences.dart';
import 'terminal_barcode_input.dart';

class BarcodeKeyboardField extends StatefulWidget {
  const BarcodeKeyboardField({
    super.key,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.transport,
    this.soundOnSubmit = true,
    required this.decoration,
    this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final BarcodeInputTransport? transport;
  final bool soundOnSubmit;
  final InputDecoration decoration;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  State<BarcodeKeyboardField> createState() => _BarcodeKeyboardFieldState();
}

class _BarcodeKeyboardFieldState extends State<BarcodeKeyboardField> {
  final _internalController = TextEditingController();
  final _internalFocus = FocusNode();
  bool _keyboardEnabled = false;
  BarcodeInputTransport _autoTransport = BarcodeInputTransport.keyboard;

  BarcodeInputTransport get _transport => widget.transport ?? _autoTransport;

  bool get _nativeInput => _transport != BarcodeInputTransport.keyboard;

  @override
  void initState() {
    super.initState();
    if (widget.transport == null &&
        BarcodeReaderPreferences.supportsClipboard) {
      _loadTransport();
    }
  }

  Future<void> _loadTransport() async {
    final preferences = await BarcodeReaderPreferences.load();
    if (mounted && preferences.transport != _autoTransport) {
      setState(() => _autoTransport = preferences.transport);
    }
  }

  TextEditingController get _controller =>
      widget.controller ?? _internalController;
  FocusNode get _focus => widget.focusNode ?? _internalFocus;

  @override
  void dispose() {
    _internalController.dispose();
    _internalFocus.dispose();
    super.dispose();
  }

  void _toggleKeyboard() {
    if (!_nativeInput) _focus.unfocus();
    setState(() => _keyboardEnabled = !_keyboardEnabled);
    if (_nativeInput) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.enabled) _focus.requestFocus();
    });
  }

  KeyEventResult _handleInput(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized)
      return KeyEventResult.ignored;
    final key = event.logicalKey;
    final submit = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        (key == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed);
    if (!submit || _controller.text.trim().isEmpty)
      return KeyEventResult.ignored;
    _submit(_controller.text);
    return KeyEventResult.handled;
  }

  void _submit(String value) {
    if (!widget.enabled || value.trim().isEmpty) return;
    if (widget.soundOnSubmit) BarcodeReadFeedback.play();
    widget.onSubmitted(value);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardButton = IconButton(
      tooltip: _keyboardEnabled ? 'Klavyeyi kapat' : 'Klavyeyi aç',
      icon: Icon(_keyboardEnabled
          ? Icons.keyboard_hide_outlined
          : Icons.keyboard_outlined),
      onPressed: widget.enabled ? _toggleKeyboard : null,
    );
    if (_nativeInput) {
      return InputDecorator(
        decoration: InputDecoration(
          labelText: widget.decoration.labelText,
          floatingLabelBehavior: widget.decoration.floatingLabelBehavior,
          border: widget.decoration.border,
          enabled: widget.enabled,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        ),
        isFocused: widget.enabled,
        child: SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: TerminalBarcodeInput(
                  controller: _controller,
                  hint: widget.decoration.hintText ?? 'Barkod',
                  keyboardEnabled: _keyboardEnabled && widget.enabled,
                  clipboardEnabled:
                      _transport == BarcodeInputTransport.clipboard &&
                          widget.enabled &&
                          ModalRoute.isCurrentOf(context) != false,
                  onChanged: widget.onChanged,
                  onSubmitted: _submit,
                ),
              ),
              keyboardButton,
              if (widget.decoration.suffixIcon case final action?) action,
            ],
          ),
        ),
      );
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleInput,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        autofocus: true,
        enabled: widget.enabled,
        keyboardType:
            _keyboardEnabled ? TextInputType.text : TextInputType.none,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        decoration: widget.decoration.copyWith(
          suffixIcon: widget.decoration.suffixIcon == null
              ? keyboardButton
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [keyboardButton, widget.decoration.suffixIcon!],
                ),
        ),
        onChanged: widget.onChanged,
        onSubmitted: _submit,
      ),
    );
  }
}
