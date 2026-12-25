import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../helpers/barcode_read_feedback.dart';
import '../helpers/barcode_reader_preferences.dart';
import 'barcode_keyboard_field.dart';
import 'erp_page_style.dart';

class BarcodeScannerSheet extends StatefulWidget {
  const BarcodeScannerSheet({
    super.key,
    this.playFeedback = true,
    this.startWithCamera = false,
  });

  final bool playFeedback;
  final bool startWithCamera;

  @override
  State<BarcodeScannerSheet> createState() => _BarcodeScannerSheetState();
}

class _BarcodeScannerSheetState extends State<BarcodeScannerSheet> {
  MobileScannerController? _camera;
  final _barcode = TextEditingController();

  BarcodeReaderPreferences? _preferences;
  bool _showCamera = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final preferences = await BarcodeReaderPreferences.load();
    if (!mounted) return;
    setState(() {
      _preferences = preferences;
      _showCamera = widget.startWithCamera || !preferences.opensTerminalScanner;
    });
  }

  @override
  void dispose() {
    _barcode.dispose();
    _camera?.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final barcode = value.trim();
    if (_submitted || barcode.isEmpty || !mounted) return;
    _submitted = true;
    if (widget.playFeedback) {
      BarcodeReadFeedback.play(enabled: _preferences?.soundEnabled);
    }
    Navigator.pop(context, barcode);
  }

  void _onDetect(BarcodeCapture capture) {
    if (!_showCamera) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      _submit(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final preferences = _preferences;
    final camera = _showCamera
        ? (_camera ??= MobileScannerController(
            detectionSpeed: DetectionSpeed.noDuplicates,
            facing: CameraFacing.back,
          ))
        : null;
    return Scaffold(
      backgroundColor: _showCamera ? Colors.black : colors.surface,
      appBar: ErpPageAppBar(
        context: context,
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        title: const Text('Barkod Oku'),
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Kapat',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (camera != null)
            IconButton(
              icon:
                  Icon(camera.torchEnabled ? Icons.flash_on : Icons.flash_off),
              tooltip: 'Flaş',
              onPressed: () async {
                await camera.toggleTorch();
                if (mounted) setState(() {});
              },
            ),
          if (preferences != null && BarcodeReaderPreferences.supportsClipboard)
            IconButton(
              tooltip: _showCamera ? 'El terminaliyle okut' : 'Kamerayla okut',
              icon: Icon(_showCamera
                  ? Icons.barcode_reader
                  : Icons.qr_code_scanner_rounded),
              onPressed: () => setState(() => _showCamera = !_showCamera),
            ),
        ],
      ),
      body: preferences == null
          ? const Center(child: CircularProgressIndicator())
          : camera != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(controller: camera, onDetect: _onDetect),
                    IgnorePointer(
                      child: CustomPaint(
                          painter: ScannerOverlay(color: colors.primary)),
                    ),
                  ],
                )
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        BarcodeKeyboardField(
                          controller: _barcode,
                          transport: preferences.transport,
                          soundOnSubmit: false,
                          decoration: const InputDecoration(
                            labelText: 'Barkod',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: _submit,
                        ),
                        const SizedBox(height: 12),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _barcode,
                          builder: (context, value, _) => FilledButton(
                            onPressed: value.text.trim().isEmpty
                                ? null
                                : () => _submit(value.text),
                            child: const Text('Tamam'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }
}

// Tarama alanı overlay'i
class ScannerOverlay extends CustomPainter {
  final Color color;
  const ScannerOverlay({this.color = const Color(0xFFCC1626)});
  @override
  void paint(Canvas canvas, Size size) {
    final double scanAreaSize =
        (size.width < size.height ? size.width : size.height) * 0.7;
    final double left = (size.width - scanAreaSize) / 2;
    final double top = (size.height - scanAreaSize) / 2;

    // Karanlık overlay
    final backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    final scanAreaPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, scanAreaSize, scanAreaSize),
          const Radius.circular(20),
        ),
      );

    final overlayPath = Path.combine(
      PathOperation.difference,
      backgroundPath,
      scanAreaPath,
    );

    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withOpacity(0.6),
    );

    // Köşe çizgileri
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const cornerLength = 30.0;

    // Sol üst
    canvas.drawLine(Offset(left, top + cornerLength), Offset(left, top), paint);
    canvas.drawLine(Offset(left, top), Offset(left + cornerLength, top), paint);

    // Sağ üst
    canvas.drawLine(Offset(left + scanAreaSize - cornerLength, top),
        Offset(left + scanAreaSize, top), paint);
    canvas.drawLine(Offset(left + scanAreaSize, top),
        Offset(left + scanAreaSize, top + cornerLength), paint);

    // Sol alt
    canvas.drawLine(Offset(left, top + scanAreaSize - cornerLength),
        Offset(left, top + scanAreaSize), paint);
    canvas.drawLine(Offset(left, top + scanAreaSize),
        Offset(left + cornerLength, top + scanAreaSize), paint);

    // Sağ alt
    canvas.drawLine(
        Offset(left + scanAreaSize - cornerLength, top + scanAreaSize),
        Offset(left + scanAreaSize, top + scanAreaSize),
        paint);
    canvas.drawLine(
        Offset(left + scanAreaSize, top + scanAreaSize - cornerLength),
        Offset(left + scanAreaSize, top + scanAreaSize),
        paint);
  }

  @override
  bool shouldRepaint(covariant ScannerOverlay oldDelegate) =>
      oldDelegate.color != color;
}
