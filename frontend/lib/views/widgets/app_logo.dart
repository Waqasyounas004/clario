import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/theme/app_colors.dart';

/// The Clario mark (assets/brand/clario_mark_accent.svg): a "C" with a full stop.
/// With [wordmark] the name "Clario" is written next to it.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 48, this.wordmark = false, this.color});

  final double size;
  final bool wordmark;

  /// One-colour version (e.g. white); null = navy with the teal full stop.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final mark = SvgPicture.asset(
      color == null ? 'assets/brand/clario_mark_accent.svg' : 'assets/brand/clario_mark.svg',
      width: size,
      height: size,
      colorFilter: color == null ? null : ColorFilter.mode(color!, BlendMode.srcIn),
      semanticsLabel: 'Clario',
    );
    if (!wordmark) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(width: size * 0.12),
        Text(
          'Clario',
          style: TextStyle(
            fontSize: size * 0.62,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            height: 1,
            color: color ?? AppColors.ink,
          ),
        ),
      ],
    );
  }
}
