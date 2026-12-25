import 'package:flutter/material.dart';

/// Belge numarası sunucuda 9 karakterdir: seri (3) + yıl (4) + no (9).
/// Yalnız rakamdan oluşan kısa numaranın başına sıfır koyar. Geçici numaralar
/// (Y-…, GÇ-…) ve harf içeren numaralar olduğu gibi kalır.
String belgeNoTamamla(String? no) {
  final metin = no?.trim() ?? '';
  return RegExp(r'^[0-9]+$').hasMatch(metin) ? metin.padLeft(9, '0') : metin;
}

/// Belge numarası kutusunu sarar: girişte numarayı seçer, çıkışta tamamlar.
/// Değiştirilmeyen numaraya dokunmaz; eski kayıtlar kendiliğinden değişmez.
class BelgeNoAlani extends StatefulWidget {
  const BelgeNoAlani(
      {super.key, required this.controller, required this.child});
  final TextEditingController controller;
  final Widget child;

  @override
  State<BelgeNoAlani> createState() => _BelgeNoAlaniState();
}

class _BelgeNoAlaniState extends State<BelgeNoAlani> {
  String _ilk = '';

  void _odak(bool girdi) {
    final kutu = widget.controller;
    if (girdi) {
      _ilk = kutu.text;
      // Kutu 9 karakterle doluyken yazılanlar sığmaz; seçili gelince 123
      // yazmak yeterli. Dokunuşun imleci yerleştirmesinden sonra seçilir.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || kutu.text != _ilk) return;
        kutu.selection =
            TextSelection(baseOffset: 0, extentOffset: kutu.text.length);
      });
    } else if (kutu.text != _ilk) {
      final tam = belgeNoTamamla(kutu.text);
      if (tam != kutu.text) kutu.text = tam;
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _odak,
      child: widget.child);
}
