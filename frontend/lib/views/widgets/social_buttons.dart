import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// "──── or ────" separator between the form and social sign-in.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(child: Divider(color: color)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('or',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: Divider(color: color)),
        ],
      ),
    );
  }
}

/// Google + Facebook buttons, one under the other, as one matching set.
class SocialSignInButtons extends StatelessWidget {
  const SocialSignInButtons({
    super.key,
    required this.onGoogle,
    required this.onFacebook,
    this.isLoading = false,
  });

  final VoidCallback onGoogle;
  final VoidCallback onFacebook;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GoogleSignInButton(isLoading: isLoading, onPressed: onGoogle),
        const SizedBox(height: 12),
        FacebookSignInButton(isLoading: isLoading, onPressed: onFacebook),
      ],
    );
  }
}

/// Shared size, radius, padding and font, so both social buttons look like one set.
class _SocialButtonStyle {
  static const double height = 48;
  static const double radius = 12;
  static const double iconSize = 22;
  static const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 20);
  static const TextStyle text = TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600);

  static ButtonStyle build({
    required Color background,
    required Color foreground,
    required Color disabledBackground,
    BorderSide? side,
  }) {
    return ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(height)),
      padding: const WidgetStatePropertyAll(padding),
      textStyle: const WidgetStatePropertyAll(text),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(radius))),
      ),
      side: side == null ? null : WidgetStatePropertyAll(side),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? disabledBackground : background,
      ),
      foregroundColor: WidgetStatePropertyAll(foreground),
      overlayColor: WidgetStatePropertyAll(foreground.withValues(alpha: 0.08)),
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.label,
    required this.icon,
    required this.style,
    required this.onPressed,
    required this.isLoading,
  });

  final String label;
  final Widget icon;
  final ButtonStyle style;
  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: !isLoading,
      label: label,
      excludeSemantics: true, // the logo is decoration; the label says it all
      child: TextButton(
        onPressed: isLoading ? null : onPressed,
        style: style,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(dimension: _SocialButtonStyle.iconSize, child: Center(child: icon)),
            const SizedBox(width: 12),
            // Narrow phones: shrink the text slightly instead of cutting it ("Continue with Faceb...").
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1))),
          ],
        ),
      ),
    );
  }
}

/// Google: white / outlined style.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({super.key, required this.onPressed, this.isLoading = false});

  static const String label = 'Continue with Google';

  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SocialButton(
      label: label,
      icon: const _GoogleMark(),
      isLoading: isLoading,
      onPressed: onPressed,
      style: _SocialButtonStyle.build(
        background: scheme.surface,
        foreground: scheme.onSurface,
        disabledBackground: scheme.surface,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    );
  }
}

/// Facebook brand rules: Facebook Blue #1877F2, white text, the official round "f" logo in white,
/// text "Continue with Facebook", no gradients.
class FacebookSignInButton extends StatelessWidget {
  const FacebookSignInButton({super.key, required this.onPressed, this.isLoading = false});

  static const String label = 'Continue with Facebook';
  static const Color facebookBlue = Color(0xFF1877F2);

  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return _SocialButton(
      label: label,
      // Material's Icons.facebook is Facebook's round "f" logo.
      icon: const Icon(Icons.facebook, color: Colors.white, size: _SocialButtonStyle.iconSize),
      isLoading: isLoading,
      onPressed: onPressed,
      style: _SocialButtonStyle.build(
        background: facebookBlue,
        foreground: Colors.white,
        disabledBackground: facebookBlue.withValues(alpha: 0.6),
      ),
    );
  }
}

/// Google's official four-colour "G" (assets/brand/google_g.svg).
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/brand/google_g.svg', width: 20, height: 20);
}
