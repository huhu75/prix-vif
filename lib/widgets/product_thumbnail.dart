// Vignette d'un produit : sa photo, sinon une icône
import 'package:flutter/material.dart';

import '../theme.dart';

class ProductThumbnail extends StatelessWidget {
  final String? url;

  const ProductThumbnail({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    final image = url;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: image != null ? 0.95 : 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: image != null
          ? Image.network(
              image,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
            )
          : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
    );
  }
}
