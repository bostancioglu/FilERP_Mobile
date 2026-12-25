import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/entities/stok/stok_list_dto.dart';

class WeightedBarcodeData {
  final String rawBarcode;
  final String stockBarcode;
  final double quantity;
  final WeightedBarcodeRule rule;

  const WeightedBarcodeData({
    required this.rawBarcode,
    required this.stockBarcode,
    required this.quantity,
    required this.rule,
  });
}

class WeightedBarcodeRule {
  final String prefix;
  final int stockBarcodeLength;
  final int quantityLength;
  final int controlLength;
  final int quantityDecimalDigits;

  const WeightedBarcodeRule({
    required this.prefix,
    required this.stockBarcodeLength,
    required this.quantityLength,
    required this.controlLength,
    required this.quantityDecimalDigits,
  });

  int get totalLength => stockBarcodeLength + quantityLength + controlLength;

  Map<String, dynamic> toMap() => {
        'prefix': prefix,
        'stockBarcodeLength': stockBarcodeLength,
        'quantityLength': quantityLength,
        'controlLength': controlLength,
        'quantityDecimalDigits': quantityDecimalDigits,
      };

  factory WeightedBarcodeRule.fromMap(Map<String, dynamic> map) {
    return WeightedBarcodeRule(
      prefix: (map['prefix'] ?? '').toString().trim(),
      stockBarcodeLength: (map['stockBarcodeLength'] as num?)?.toInt() ?? 0,
      quantityLength: (map['quantityLength'] as num?)?.toInt() ?? 0,
      controlLength: (map['controlLength'] as num?)?.toInt() ?? 0,
      quantityDecimalDigits:
          (map['quantityDecimalDigits'] as num?)?.toInt() ?? 3,
    );
  }

  WeightedBarcodeRule copyWith({
    String? prefix,
    int? stockBarcodeLength,
    int? quantityLength,
    int? controlLength,
    int? quantityDecimalDigits,
  }) {
    return WeightedBarcodeRule(
      prefix: prefix ?? this.prefix,
      stockBarcodeLength: stockBarcodeLength ?? this.stockBarcodeLength,
      quantityLength: quantityLength ?? this.quantityLength,
      controlLength: controlLength ?? this.controlLength,
      quantityDecimalDigits:
          quantityDecimalDigits ?? this.quantityDecimalDigits,
    );
  }

  bool get isValid =>
      prefix.isNotEmpty &&
      stockBarcodeLength > 0 &&
      quantityLength > 0 &&
      controlLength >= 0 &&
      quantityDecimalDigits >= 0 &&
      stockBarcodeLength >= prefix.length;

  String get summary =>
      '$prefix | stok:$stockBarcodeLength miktar:$quantityLength '
      'kontrol:$controlLength ondalik:$quantityDecimalDigits';
}

final _framingCharacters = RegExp(
  r'^[\s\u0000-\u001f\u007f\u200b\u200e\u200f\ufeff]+|'
  r'[\s\u0000-\u001f\u007f\u200b\u200e\u200f\ufeff]+$',
);
final _aimIdentifier = RegExp(r'^\](?:E[0-6]|C[012]|d[1-6]|Q[1-6])');
final _digits = RegExp(r'^\d+$');

String _scannerPayload(String raw) => raw
    .replaceAll(_framingCharacters, '')
    .replaceFirst(_aimIdentifier, '')
    .replaceAll(_framingCharacters, '');

bool _validUpcA(String digits) {
  var sum = 0;
  for (var i = 0; i < 11; i++) {
    sum += (digits.codeUnitAt(i) - 48) * (i.isEven ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == digits.codeUnitAt(11) - 48;
}

class WeightedBarcodeHelper {
  const WeightedBarcodeHelper._();

  static const _prefsKey = 'weighted_barcode_rules_v1';

  static const List<WeightedBarcodeRule> _defaultRules = [
    WeightedBarcodeRule(
      prefix: '27',
      stockBarcodeLength: 6,
      quantityLength: 5,
      controlLength: 2,
      quantityDecimalDigits: 3,
    ),
    WeightedBarcodeRule(
      prefix: '29',
      stockBarcodeLength: 6,
      quantityLength: 5,
      controlLength: 2,
      quantityDecimalDigits: 3,
    ),
  ];

  static List<WeightedBarcodeRule> _cachedRules = List.of(_defaultRules);
  static bool _loaded = false;

  static List<WeightedBarcodeRule> get defaultRules => List.of(_defaultRules);

  static List<WeightedBarcodeRule> getCachedRules() => List.of(_cachedRules);

  static void setCachedRules(List<WeightedBarcodeRule> rules) {
    final normalized = _normalizeRules(rules);
    _cachedRules = normalized.isEmpty ? List.of(_defaultRules) : normalized;
    _loaded = true;
  }

  static Future<void> ensureLoaded() async {
    if (_loaded) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.trim().isEmpty) {
      _cachedRules = List.of(_defaultRules);
      _loaded = true;
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final rules = decoded
            .whereType<Map>()
            .map((e) => WeightedBarcodeRule.fromMap(
                Map<String, dynamic>.from(e.cast<String, dynamic>())))
            .toList();
        setCachedRules(rules);
        return;
      }
    } catch (_) {}

    _cachedRules = List.of(_defaultRules);
    _loaded = true;
  }

  static Future<void> saveRules(List<WeightedBarcodeRule> rules) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = _normalizeRules(rules);
    await prefs.setString(
      _prefsKey,
      jsonEncode(normalized.map((e) => e.toMap()).toList()),
    );
    _cachedRules = normalized.isEmpty ? List.of(_defaultRules) : normalized;
    _loaded = true;
  }

  static Future<void> resetRules() => saveRules(_defaultRules);

  static List<WeightedBarcodeRule> _normalizeRules(
    List<WeightedBarcodeRule> rules,
  ) {
    return rules
        .map((e) => e.copyWith(prefix: e.prefix.trim()))
        .where((e) => e.isValid)
        .toList()
      ..sort((a, b) {
        final prefixCompare = b.prefix.length.compareTo(a.prefix.length);
        if (prefixCompare != 0) {
          return prefixCompare;
        }
        return a.prefix.compareTo(b.prefix);
      });
  }

  static WeightedBarcodeData? tryParse(
    String raw, {
    List<WeightedBarcodeRule>? rules,
  }) =>
      _parseMatches(_scannerPayload(raw), rules ?? _cachedRules).firstOrNull;

  static Iterable<WeightedBarcodeData> _parseMatches(
    String raw,
    List<WeightedBarcodeRule> rules, {
    bool allowMissingCheckDigit = false,
  }) sync* {
    final barcode = raw.trim();
    if (!_digits.hasMatch(barcode)) {
      return;
    }

    final activeRules = _normalizeRules(rules);
    for (final rule in activeRules) {
      if (!barcode.startsWith(rule.prefix)) {
        continue;
      }
      if (allowMissingCheckDigit
          ? rule.totalLength != 13 ||
              rule.controlLength != 1 ||
              barcode.length != 12 ||
              _validUpcA(barcode)
          : barcode.length != rule.totalLength) {
        continue;
      }

      final stockBarcode = barcode.substring(0, rule.stockBarcodeLength);
      final quantityEnd = rule.stockBarcodeLength + rule.quantityLength;
      final quantityText =
          barcode.substring(rule.stockBarcodeLength, quantityEnd);
      final quantityValue = int.tryParse(quantityText);
      if (quantityValue == null || quantityValue <= 0) {
        continue;
      }

      final divisor = math.pow(10, rule.quantityDecimalDigits).toDouble();
      yield WeightedBarcodeData(
        rawBarcode: barcode,
        stockBarcode: stockBarcode,
        quantity: quantityValue / divisor,
        rule: rule,
      );
    }
  }
}

typedef StockBarcodeMatch = ({
  String barcode,
  StokListDto? stock,
  double? quantity,
});

class StockBarcodeIndex {
  StockBarcodeIndex(Iterable<StokListDto> stocks) {
    for (final stock in stocks) {
      for (final barcode in stock.getBarkodListesi()) {
        final key = _key(barcode);
        if (key.isNotEmpty) _barcodes.putIfAbsent(key, () => stock);
      }
      final code = _key(stock.Kod ?? '');
      if (code.isNotEmpty) _stockCodes.putIfAbsent(code, () => stock);
    }
  }

  final _barcodes = <String, StokListDto>{};
  final _stockCodes = <String, StokListDto>{};

  static String _key(String value) => value.trim().toLowerCase();

  static Future<StockBarcodeMatch> lookup(
    Iterable<StokListDto> stocks,
    String barcode, {
    bool allowPlainStockCode = false,
  }) async {
    await WeightedBarcodeHelper.ensureLoaded();
    return StockBarcodeIndex(stocks).match(
      barcode,
      allowPlainStockCode: allowPlainStockCode,
    );
  }

  StockBarcodeMatch match(String scan, {bool allowPlainStockCode = false}) {
    final raw = scan.trim();
    final rawKey = _key(raw);
    final exact =
        _barcodes[rawKey] ?? (allowPlainStockCode ? _stockCodes[rawKey] : null);
    if (exact != null) return (barcode: raw, stock: exact, quantity: null);

    final payload = _scannerPayload(raw);
    if (payload != raw) {
      final key = _key(payload);
      final stock =
          _barcodes[key] ?? (allowPlainStockCode ? _stockCodes[key] : null);
      if (stock != null)
        return (barcode: payload, stock: stock, quantity: null);
    }

    for (final allowMissingCheckDigit in [false, true]) {
      for (final parsed in WeightedBarcodeHelper._parseMatches(
        payload,
        WeightedBarcodeHelper._cachedRules,
        allowMissingCheckDigit: allowMissingCheckDigit,
      )) {
        final baseKey = _key(parsed.stockBarcode);
        final stock = _barcodes[baseKey] ?? _stockCodes[baseKey];
        if (stock != null) {
          return (
            barcode: parsed.stockBarcode,
            stock: stock,
            quantity: parsed.quantity
          );
        }
      }
    }
    return (barcode: raw, stock: null, quantity: null);
  }
}
