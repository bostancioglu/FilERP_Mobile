import 'package:flutter/material.dart';

/// Fits inside the existing home toolbar, including on compact terminals.
class HomeBrandIcon extends StatelessWidget {
  const HomeBrandIcon({super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: ColoredBox(
          color: Colors.white,
          child: Image.asset(
            'assets/images/logo_filerp.png',
            width: 28,
            height: 28,
            cacheWidth: 112,
            excludeFromSemantics: true,
          ),
        ),
      );
}
