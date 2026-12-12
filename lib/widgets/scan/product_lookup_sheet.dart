import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../services/open_food_facts_service.dart';
import '../../theme.dart';
import '../../utils/price_format.dart';
import '../../utils/unit_price.dart';

/// Ce que l'utilisateur a choisi dans « Taper ou chercher »
sealed class ProductLookupChoice {
  const ProductLookupChoice();
}

/// Code-barres tapé (8 à 14 chiffres) : comme s'il avait été scanné
class LookupBarcode extends ProductLookupChoice {
  final String barcode;
  const LookupBarcode(this.barcode);
}

/// Un produit déjà relevé par le foyer
class LookupKnownProduct extends ProductLookupChoice {
  final KnownProduct product;
  const LookupKnownProduct(this.product);
}

/// Une fiche Open Food Facts trouvée par son nom
class LookupOffProduct extends ProductLookupChoice {
  final OFFProduct product;
  const LookupOffProduct(this.product);
}

/// Rien de tout ça : un nouveau produit, sous le nom tapé
class LookupNewProduct extends ProductLookupChoice {
  final String name;
  const LookupNewProduct(this.name);
}

/// Un code-barres : 8 à 14 chiffres
bool isTypedBarcode(String text) => RegExp(r'^\d{8,14}$').hasMatch(text.trim());

/// « Taper ou chercher », depuis le scanner : le code-barres tapé à la main
/// (code abîmé, caméra qui ne lit pas), ou le nom du produit (fruits,
/// boulangerie, produits sans code). Cherche d'abord dans les produits du
/// foyer, puis sur Open Food Facts à la demande ; sinon « Créer ». Le champ est
/// en bas, sous le pouce. `null` si l'utilisateur ferme la feuille.
Future<ProductLookupChoice?> showProductLookupSheet(
  BuildContext context, {
  required List<KnownProduct> known,
  required Future<List<OFFProduct>> Function(String query) searchOff,
}) {
  return showModalBottomSheet<ProductLookupChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _ProductLookupSheet(known: known, searchOff: searchOff),
  );
}

class _ProductLookupSheet extends StatefulWidget {
  final List<KnownProduct> known;
  final Future<List<OFFProduct>> Function(String query) searchOff;

  const _ProductLookupSheet({required this.known, required this.searchOff});

  @override
  State<_ProductLookupSheet> createState() => _ProductLookupSheetState();
}

class _ProductLookupSheetState extends State<_ProductLookupSheet> {
  final TextEditingController _query = TextEditingController();

  // Recherche Open Food Facts, lancée à la demande (elle est limitée en nombre d'appels)
  String? _offQuery;
  List<OFFProduct>? _offResults;
  bool _offLoading = false;
  String? _offError;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String get _text => _query.text.trim();
  bool get _isDigits => RegExp(r'^\d+$').hasMatch(_text);

  Future<void> _searchOff() async {
    final text = _text;
    if (text.isEmpty || _isDigits) return;
    setState(() {
      _offQuery = text;
      _offLoading = true;
      _offError = null;
      _offResults = null;
    });
    try {
      final results = await widget.searchOff(text);
      if (!mounted || _offQuery != text) return;
      setState(() {
        _offResults = results;
        _offLoading = false;
      });
    } catch (_) {
      if (!mounted || _offQuery != text) return;
      setState(() {
        _offLoading = false;
        _offError = OFFSearchUnavailableException.userMessage;
      });
    }
  }

  void _submit() {
    if (isTypedBarcode(_text)) {
      Navigator.of(context).pop(LookupBarcode(_text));
    } else {
      _searchOff();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final height = (media.size.height - media.viewInsets.bottom) * 0.85;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Taper ou chercher',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Les chiffres sous le code-barres, ou le nom du produit.',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('product_lookup_close'),
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            Expanded(child: _results(theme)),
            // Le champ en bas, juste au-dessus du clavier : sous le pouce
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceDark,
                border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
              ),
              child: TextField(
                key: const ValueKey('product_lookup_query'),
                controller: _query,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                textInputAction: TextInputAction.search,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 17, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'ex. 3017620422003 ou Bananes',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Effacer',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(_query.clear),
                        ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results(ThemeData theme) {
    final text = _text;
    final children = <Widget>[];

    if (text.isEmpty) {
      // Rien de tapé : les derniers produits relevés, en un tap
      final recent = widget.known.where((p) => p.isNamed).take(5).toList();
      children.addAll([
        const _Hint(icon: Icons.pin_outlined, text: 'Code-barres abîmé ? Tape ses chiffres.'),
        const _Hint(icon: Icons.eco_outlined, text: 'Pas de code-barres (fruits, boulangerie) ? Tape son nom.'),
        if (recent.isNotEmpty) ...[
          const _SectionTitle('Tes derniers produits'),
          for (final (i, product) in recent.indexed) _knownTile(product, 'product_lookup_recent_$i'),
        ],
      ]);
    } else if (_isDigits) {
      if (isTypedBarcode(text)) {
        children.add(_ActionTile(
          key: const ValueKey('product_lookup_barcode'),
          icon: Icons.qr_code_2,
          title: 'Ouvrir le code $text',
          subtitle: 'Comme si tu l\'avais scanné',
          onTap: () => Navigator.of(context).pop(LookupBarcode(text)),
        ));
      } else {
        children.add(_Hint(
          icon: Icons.pin_outlined,
          text: 'Un code-barres a 8 ou 13 chiffres (tu en as tapé ${text.length}).',
        ));
      }
      final matches = text.length >= 4 ? searchKnownProducts(widget.known, text) : const <KnownProduct>[];
      if (matches.isNotEmpty) {
        children.add(const _SectionTitle('Tes produits'));
        for (final (i, product) in matches.indexed) {
          children.add(_knownTile(product, 'product_lookup_known_$i'));
        }
      }
    } else {
      final matches = searchKnownProducts(widget.known, text);
      if (matches.isNotEmpty) {
        children.add(const _SectionTitle('Tes produits'));
        for (final (i, product) in matches.indexed) {
          children.add(_knownTile(product, 'product_lookup_known_$i'));
        }
      }
      children.add(const _SectionTitle('Open Food Facts'));
      if (_offQuery != text) {
        children.add(_ActionTile(
          key: const ValueKey('product_lookup_off'),
          icon: Icons.travel_explore,
          title: 'Chercher « $text »',
          subtitle: 'Sur Open Food Facts (il faut du réseau)',
          onTap: _searchOff,
        ));
      } else if (_offLoading) {
        children.add(const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
        ));
      } else if (_offError != null) {
        children.add(_Hint(icon: Icons.cloud_off, text: _offError!, color: AppTheme.error));
      } else if (_offResults case final results? when results.isEmpty) {
        children.add(const _Hint(icon: Icons.search_off, text: 'Rien trouvé sur Open Food Facts.'));
      } else if (_offResults case final results?) {
        for (final (i, product) in results.take(10).indexed) {
          children.add(_offTile(product, 'product_lookup_off_$i'));
        }
      }
      children.addAll([
        const _SectionTitle('Pas dans la liste ?'),
        _ActionTile(
          key: const ValueKey('product_lookup_create'),
          icon: Icons.add_circle_outline,
          title: 'Créer « $text »',
          subtitle: 'Enregistre son prix sous ce nom',
          color: AppTheme.success,
          onTap: () => Navigator.of(context).pop(LookupNewProduct(text)),
        ),
      ]);
    }

    return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), children: children);
  }

  Widget _knownTile(KnownProduct product, String key) {
    final contents = product.quantity == null || product.unit == null
        ? null
        : '${formatAmount(product.quantity!)} ${product.unit}';
    final cheapest = product.cheapest;
    final details = [
      ?product.brand,
      ?contents,
      if (cheapest != null) '${formatEuros(cheapest.price)} chez ${cheapest.storeName}',
    ].join(' · ');
    return _ProductTile(
      key: ValueKey(key),
      imageUrl: product.item.imageUrl,
      title: product.isNamed ? product.name : 'Produit sans nom',
      subtitle: product.isNamed ? details : 'Code ${product.barcode ?? '?'} · $details',
      onTap: () => Navigator.of(context).pop(LookupKnownProduct(product)),
    );
  }

  Widget _offTile(OFFProduct product, String key) {
    final contents = product.quantity != null && product.unit != null
        ? '${formatAmount(product.quantity!)} ${product.unit}'
        : product.unit;
    final details = [
      if (product.brand.isNotEmpty && product.brand != 'Marque inconnue') product.brand,
      ?contents,
    ].join(' · ');
    return _ProductTile(
      key: ValueKey(key),
      imageUrl: product.imageUrl,
      title: product.name,
      subtitle: details,
      nutriscore: product.nutriscore,
      onTap: () => Navigator.of(context).pop(LookupOffProduct(product)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Hint({required this.icon, required this.text, this.color = AppTheme.textSecondary});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color))),
        ],
      ),
    );
  }
}

/// Grosse ligne d'action (ouvrir le code, chercher, créer)
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.color = AppTheme.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.06)]),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Row(
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un produit (du foyer ou d'Open Food Facts)
class _ProductTile extends StatelessWidget {
  final String? imageUrl;
  final String title;
  final String subtitle;
  final String? nutriscore;
  final VoidCallback onTap;

  const _ProductTile({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.subtitle,
    this.nutriscore,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final hasImage = url != null && url.startsWith('http') && !url.contains('placeholder');
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: hasImage ? 0.95 : 0.06),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: hasImage
            ? Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
              )
            : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
      ),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
      trailing: nutriscore == null
          ? const Icon(Icons.chevron_right, color: AppTheme.textMuted)
          : Text(
              nutriscore!.toUpperCase(),
              style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w800),
            ),
    );
  }
}
