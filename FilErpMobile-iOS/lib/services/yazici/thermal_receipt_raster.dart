import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

const _dotsPerMm = 8;
const _marginDots = 16;
const _top = 8;
const _bottom = 16;
const _rowsPerBand = 2;
const _maxPageDots = 18000;

List<String> wrapThermalReceiptLines(List<String> lines, int columns) {
  if (columns < 1) throw ArgumentError.value(columns, 'columns');
  final result = <String>[];
  for (final line in lines) {
    var rest = line.trimRight();
    while (rest.length > columns) {
      final index = rest.lastIndexOf(' ', columns);
      final split = index > 0 ? index : columns;
      result.add(rest.substring(0, split));
      rest = rest.substring(split).trimLeft();
    }
    result.add(rest);
  }
  return result;
}

/// TSPL commands for the same monospaced rows shown in the receipt preview.
/// Each binary band is sent as a complete command, never split across writes.
Stream<List<int>> buildTsplRasterReceipt(
  List<String> lines, {
  required int paperWidthMm,
  required int columns,
}) async* {
  final widthMm = math.min(paperWidthMm, 72);
  final width = widthMm * _dotsPerMm - 2 * _marginDots;
  final stride = width ~/ 8;
  final rows = wrapThermalReceiptLines(lines, columns);
  final bitmapWidth = stride * 8;
  final font = _fitReceiptFont(bitmapWidth, columns);
  final rowsPerPage = (_maxPageDots - _top - _bottom) ~/ font.lineHeight;

  for (var first = 0; first < rows.length; first += rowsPerPage) {
    final last = math.min(first + rowsPerPage, rows.length);
    final pageHeight =
        (_top + (last - first) * font.lineHeight + _bottom + _dotsPerMm - 1) ~/
            _dotsPerMm;
    yield ascii.encode('SIZE $widthMm mm,$pageHeight mm\r\nGAP 0 mm,0 mm\r\n'
        'DIRECTION 1\r\nREFERENCE 0,0\r\nCLS\r\n');
    for (var i = first; i < last; i += _rowsPerBand) {
      final band = rows.sublist(i, math.min(i + _rowsPerBand, last));
      final y = _top + (i - first) * font.lineHeight;
      if (band.every((row) => row.isEmpty)) continue;
      final bitmap = await _renderBand(band, bitmapWidth, font);
      yield [
        ...ascii.encode('BITMAP $_marginDots,$y,$stride,'
            '${band.length * font.lineHeight},0,'),
        ...bitmap,
        13,
        10,
      ];
    }
    yield ascii.encode('PRINT 1,1\r\n');
  }
}

typedef _ReceiptFont = ({double size, double horizontalScale, int lineHeight});

ui.Paragraph _paragraph(String text, double fontSize) =>
    (ui.ParagraphBuilder(ui.ParagraphStyle(maxLines: 1))
          ..pushStyle(ui.TextStyle(
            color: const ui.Color(0xff000000),
            fontFamily: 'monospace',
            fontSize: fontSize,
          ))
          ..addText(text))
        .build()
      ..layout(const ui.ParagraphConstraints(width: 10000));

_ReceiptFont _fitReceiptFont(int width, int columns) {
  final reference = '0' * columns;
  final sample = _paragraph(reference, 20);
  final size = (20 * width / sample.maxIntrinsicWidth).clamp(20.0, 24.0);
  sample.dispose();

  final fitted = _paragraph(reference, size);
  final font = (
    size: size,
    horizontalScale: (width - 1) / fitted.maxIntrinsicWidth,
    lineHeight: math.max(28, fitted.height.ceil() + 4),
  );
  fitted.dispose();
  return font;
}

Future<Uint8List> _renderBand(
    List<String> band, int width, _ReceiptFont font) async {
  final height = band.length * font.lineHeight;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  for (var i = 0; i < band.length; i++) {
    if (band[i].isEmpty) continue;
    final paragraph = _paragraph(band[i], font.size);
    final textWidth = paragraph.maxIntrinsicWidth;
    final scale = textWidth > 0
        ? math.min(font.horizontalScale, (width - 1) / textWidth)
        : font.horizontalScale;
    canvas.save();
    canvas.translate(
        0, i * font.lineHeight + (font.lineHeight - paragraph.height) / 2);
    canvas.scale(scale, 1);
    canvas.drawParagraph(paragraph, ui.Offset.zero);
    canvas.restore();
    paragraph.dispose();
  }

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba == null) throw StateError('Fiş görüntüsü oluşturulamadı.');
      // TSPL BITMAP: zero bits are printed, one bits are white.
      final stride = width ~/ 8;
      final result = Uint8List(stride * height);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final offset = (y * width + x) * 4;
          final brightness = rgba.getUint8(offset) +
              rgba.getUint8(offset + 1) +
              rgba.getUint8(offset + 2);
          if (brightness >= 480) {
            result[y * stride + x ~/ 8] |= 0x80 >> (x % 8);
          }
        }
      }
      return result;
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
