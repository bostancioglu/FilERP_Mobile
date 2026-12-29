class FaturaTarihAraligi {
  final DateTime? baslangic;
  final DateTime? bitis;

  const FaturaTarihAraligi([this.baslangic, this.bitis]);

  // IHesappWeb: DateTime.Today.AddMonths(-3), including shorter months.
  factory FaturaTarihAraligi.sonUcAy([DateTime? now]) {
    final today = gun(now ?? DateTime.now());
    final last = DateTime(today.year, today.month - 2, 0);
    return FaturaTarihAraligi(
        DateTime(last.year, last.month, today.day.clamp(1, last.day)), today);
  }

  static DateTime gun(DateTime d) => DateTime(d.year, d.month, d.day);

  bool get gecerli =>
      baslangic == null ||
      bitis == null ||
      !gun(bitis!).isBefore(gun(baslangic!));

  bool kapsar(DateTime? date) {
    if (date == null) return baslangic == null && bitis == null;
    final day = gun(date);
    return (baslangic == null || !day.isBefore(gun(baslangic!))) &&
        (bitis == null || !day.isAfter(gun(bitis!)));
  }

  String yol(String path) {
    if (!gecerli) {
      throw ArgumentError('Bitiş tarihi başlangıç tarihinden önce olamaz.');
    }
    final query = {
      if (baslangic != null)
        'Baslangictarihi': gun(baslangic!).toIso8601String().split('T').first,
      if (bitis != null)
        'Bitistarihi': gun(bitis!).toIso8601String().split('T').first,
    };
    return query.isEmpty
        ? path
        : Uri(path: path, queryParameters: query).toString();
  }
}
