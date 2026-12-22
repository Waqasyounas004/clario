import 'package:flutter/material.dart';

/// Network image for a news article, with a placeholder while loading or when it fails.
///
/// On Flutter Web, news-site images usually do not send CORS headers, so the
/// normal image loader is blocked. [WebHtmlElementStrategy.prefer] shows them with
/// a plain HTML <img> element instead. (Android ignores this setting.)
class NewsImage extends StatelessWidget {
  const NewsImage({super.key, required this.url, this.height, this.borderRadius});

  final String? url;
  final double? height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final placeholder = _Placeholder(height: height);
    final image = (url == null || !url!.startsWith('http'))
        ? placeholder
        : Image.network(
            url!,
            height: height,
            width: double.infinity,
            fit: BoxFit.cover,
            webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
            errorBuilder: (_, __, ___) => placeholder,
            loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
          );
    return borderRadius == null ? image : ClipRRect(borderRadius: borderRadius!, child: image);
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.height});

  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: height,
      width: double.infinity,
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Icon(Icons.newspaper_outlined,
          size: (height ?? 120) < 80 ? 20 : 32, color: scheme.onSurfaceVariant.withValues(alpha: 0.6)),
    );
  }
}
