// Confirmation des articles extraits d'un ticket (rapprochement Open Food Facts)
import 'package:flutter/material.dart';
import '../../analytics/known_products.dart';
import '../../models/extracted_ticket_item.dart';
import '../../services/ticket_matcher.dart';
import '../../theme.dart';
import '../../models.dart';
import '../../services/open_food_facts_service.dart';
import '../../utils/unit_price.dart';
import '../../utils/price_format.dart';
import '../magic_button.dart';
import '../contents_field.dart';
import '../price_card.dart';
import 'store_picker_sheet.dart';

export '../../models/extracted_ticket_item.dart';

// Bottom Sheet de confirmation pour les articles du ticket
class TicketConfirmationSheet extends StatefulWidget {
  final List<ExtractedTicketItem> items;

  /// Magasin pré-rempli (le dernier utilisé), `null` s'il faut le choisir
  final String? initialStore;

  /// Magasins proposés dans le choix du magasin
  final List<String> knownStores;
  final OpenFoodFactsService offService;

  /// Produits du foyer proposés en premier pour associer une ligne (v2.11.0)
  final List<KnownProduct> knownProducts;

  /// Contenance d'un produit associé à la main : celle que le foyer lui
  /// connaît, sinon celle de la fiche (voir [TicketMatcher.contentsOf])
  final ({double? quantity, String unit})? Function(OFFProduct product)? contentsOf;

  const TicketConfirmationSheet({
    super.key,
    required this.items,
    this.initialStore,
    this.knownStores = const [],
    required this.offService,
    this.knownProducts = const [],
    this.contentsOf,
  });

  @override
  State<TicketConfirmationSheet> createState() => _TicketConfirmationSheetState();
}

class _TicketConfirmationSheetState extends State<TicketConfirmationSheet> {
  late List<ExtractedTicketItem> _items;
  late String? _store = widget.initialStore;

  Future<void> _pickStore() async {
    final chosen = await showStorePickerSheet(context, stores: widget.knownStores, current: _store);
    if (chosen != null && mounted) setState(() => _store = chosen);
  }

  @override
  void initState() {
    super.initState();
    _items = widget.items;
  }

  double get _totalAmount => _items
      .where((item) => item.isSelected)
      .fold(0.0, (sum, item) => sum + item.price);

  int get _selectedCount => _items.where((item) => item.isSelected).length;

  int get _learnedCount => _items.where((item) => item.learned).length;

  /// Associe [product] à la ligne : sa contenance suit le produit
  void _associate(ExtractedTicketItem item, OFFProduct product) {
    final unit = product.unit?.trim();
    final contents = widget.contentsOf?.call(product) ??
        (unit == null || unit.isEmpty ? null : (quantity: product.quantity, unit: unit));
    setState(() {
      item.matchedProduct = product;
      item.learned = false;
      item.contentsQuantity = contents?.quantity;
      item.contentsUnit = contents?.unit;
    });
  }

  /// Contenance d'un article de la ligne, en un tap (retenue pour le ticket suivant)
  Future<void> _editContents(ExtractedTicketItem item) async {
    final current = item.hasContents ? parsePackageSize(item.contentsQuantity, item.contentsUnit) : null;
    final chosen = await showContentsSheet(
      context,
      productName: item.matchedProduct?.name ?? item.rawName,
      current: current,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      item.contentsQuantity = chosen.quantity;
      item.contentsUnit = chosen.unit;
    });
  }

  /// Marque affichée, sans « Marque inconnue »
  static String? _brandShown(OFFProduct product) {
    final brand = product.brand.trim();
    return brand.isEmpty || brand == unknownBrand ? null : brand;
  }

  /// Contenance affichée (« 500 g », « 6 x 1,5 L »)
  static String _contentsLabel(ExtractedTicketItem item) {
    final size = parsePackageSize(item.contentsQuantity, item.contentsUnit);
    if (size != null && !RegExp(r'\d').hasMatch(item.contentsUnit!)) return formatPackageSize(size);
    final unit = item.contentsUnit!.trim();
    return item.contentsQuantity == null ? unit : '${formatAmount(item.contentsQuantity!)} $unit';
  }

  Color _getNutriScoreColor(String grade) {
    switch (grade.trim().toLowerCase()) {
      case 'a':
        return const Color(0xFF038141);
      case 'b':
        return const Color(0xFF85BB2F);
      case 'c':
        return const Color(0xFFFECB02);
      case 'd':
        return const Color(0xFFEE8100);
      case 'e':
        return const Color(0xFFE63E11);
      default:
        return AppTheme.textMuted;
    }
  }

  Future<void> _showAlternativeProductsDialog(ExtractedTicketItem item) async {
    final searchController = TextEditingController(text: item.rawName);
    List<OFFProduct> searchResults = List.from(item.candidates.where((c) => c.source != ticketMemorySource));
    List<KnownProduct> knownResults = searchKnownProducts(widget.knownProducts, item.rawName, limit: 3);
    bool isSearching = false;
    String? searchError;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            // Recherche tapée : réseau d'abord (tous les résultats, pas le seul
            // produit en cache), code-barres accepté
            Future<void> runSearch() async {
              setDialogState(() {
                isSearching = true;
                searchError = null;
                knownResults = searchKnownProducts(widget.knownProducts, searchController.text, limit: 3);
              });
              try {
                final results = await widget.offService.searchProducts(searchController.text);
                setDialogState(() {
                  searchResults = results;
                  isSearching = false;
                });
              } catch (e) {
                setDialogState(() {
                  searchResults = [];
                  isSearching = false;
                  searchError = OFFSearchUnavailableException.userMessage;
                });
              }
            }

            return AlertDialog(
              backgroundColor: AppTheme.surfaceDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Associer un produit',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: MediaQuery.of(context).size.height * 0.5,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: searchController,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Rechercher sur Open Food Facts...',
                        suffixIcon: isSearching
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: Padding(
                                  padding: EdgeInsets.all(12),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              )
                            : IconButton(
                                icon: const Icon(Icons.search, color: AppTheme.primary),
                                onPressed: runSearch,
                              ),
                      ),
                      onSubmitted: (_) => runSearch(),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: searchResults.isEmpty && knownResults.isEmpty
                          ? Center(
                              child: Text(
                                isSearching ? 'Recherche en cours...' : (searchError ?? 'Aucun produit trouvé.'),
                                style: TextStyle(color: searchError != null ? AppTheme.error : AppTheme.textSecondary),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                if (knownResults.isNotEmpty) const _DialogSection('Tes produits'),
                                for (final known in knownResults)
                                  _KnownProductTile(
                                    key: ValueKey('ticket_known_${known.key}'),
                                    product: known,
                                    onTap: () {
                                      _associate(item, productFromKnown(known));
                                      Navigator.of(dialogContext).pop();
                                    },
                                  ),
                                if (knownResults.isNotEmpty && searchResults.isNotEmpty)
                                  const _DialogSection('Open Food Facts'),
                                for (final prod in searchResults)
                                  ListTile(
                                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                                  leading: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceLight,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: prod.imageUrl != null
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(6),
                                            child: Image.network(
                                              prod.imageUrl!,
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textSecondary),
                                  ),
                                  title: Text(
                                    prod.name,
                                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    prod.brand,
                                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: prod.nutriscore != null
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: _getNutriScoreColor(prod.nutriscore!),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            prod.nutriscore!.toUpperCase(),
                                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                          ),
                                        )
                                      : null,
                                  onTap: () {
                                    _associate(item, prod);
                                    Navigator.of(dialogContext).pop();
                                  },
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Fermer', style: TextStyle(color: AppTheme.textSecondary)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Validation du Ticket',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: AppTheme.primary,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            _learnedCount == 0
                ? 'Vérifie les produits reconnus et le magasin du ticket'
                : '$_learnedCount ${_learnedCount == 1 ? 'ligne reconnue' : 'lignes reconnues'} grâce à tes tickets précédents',
            key: const ValueKey('ticket_subtitle'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppTheme.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          // Magasin du ticket (pré-rempli avec le dernier utilisé)
          Center(
            child: InkWell(
              key: const ValueKey('ticket_store'),
              onTap: _pickStore,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    AppTheme.primary.withValues(alpha: _store == null ? 0.45 : 0.3),
                    AppTheme.primary.withValues(alpha: 0.1),
                  ]),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.primary.withValues(alpha: _store == null ? 0.9 : 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.storefront, color: AppTheme.primary, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      _store == null ? 'Choisir le magasin du ticket' : 'Ticket de $_store',
                      style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
                    ),
                    const Icon(Icons.expand_more, color: AppTheme.primary, size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          
          // Liste des articles
          Expanded(
            child: _items.isEmpty
                ? const Center(
                    child: Text(
                      'Aucun article extrait.',
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  )
                : ListView.builder(
                    itemCount: _items.length,
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: item.isSelected 
                              ? AppTheme.surfaceLight.withValues(alpha: 0.3)
                              : AppTheme.surfaceDark.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: item.isSelected 
                                ? AppTheme.primary.withValues(alpha: 0.2)
                                : Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Checkbox d'importation
                            Checkbox(
                              value: item.isSelected,
                              activeColor: AppTheme.primary,
                              onChanged: (val) {
                                setState(() {
                                  item.isSelected = val ?? false;
                                });
                              },
                            ),
                            const SizedBox(width: 4),
                            
                            // Infos du produit matché ou brut
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Nom brut du ticket
                                  Text(
                                    item.rawName,
                                    style: TextStyle(
                                      color: AppTheme.textSecondary,
                                      fontSize: 11,
                                      fontStyle: FontStyle.italic,
                                      decoration: item.isSelected ? null : TextDecoration.lineThrough,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 6),
                                  
                                  // Fiche Produit matchée
                                  if (item.matchedProduct != null)
                                    Row(
                                      children: [
                                        Container(
                                          width: 45,
                                          height: 45,
                                          decoration: BoxDecoration(
                                            color: AppTheme.surfaceDark,
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: item.matchedProduct!.imageUrl != null
                                              ? ClipRRect(
                                                  borderRadius: BorderRadius.circular(8),
                                                  child: Image.network(
                                                    item.matchedProduct!.imageUrl!,
                                                    fit: BoxFit.cover,
                                                  ),
                                                )
                                              : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textSecondary, size: 20),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.matchedProduct!.name,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (_brandShown(item.matchedProduct!) case final brand?) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  brand,
                                                  style: const TextStyle(
                                                    color: AppTheme.textSecondary,
                                                    fontSize: 11,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ],
                                              if (item.matchedProduct!.nutriscore != null) ...[
                                                const SizedBox(height: 4),
                                                NutriScoreBadge(score: item.matchedProduct!.nutriscore!),
                                              ]
                                            ],
                                          ),
                                        ),
                                      ],
                                    )
                                  else
                                    Row(
                                      children: [
                                        Container(
                                          width: 45,
                                          height: 45,
                                          decoration: BoxDecoration(
                                            color: AppTheme.surfaceDark,
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: const Icon(Icons.warning_amber_rounded, color: AppTheme.warning, size: 22),
                                        ),
                                        const SizedBox(width: 10),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Aucun produit associé',
                                                style: TextStyle(
                                                  color: AppTheme.warning,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              Text(
                                                'Le produit sera importé sans fiche OFF',
                                                style: TextStyle(
                                                  color: AppTheme.textMuted,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (item.learned)
                                        _LineChip(
                                          key: ValueKey('ticket_learned_$index'),
                                          icon: Icons.auto_awesome,
                                          label: 'Déjà vu',
                                          color: AppTheme.success,
                                        ),
                                      _LineChip(
                                        key: ValueKey('ticket_contents_$index'),
                                        icon: Icons.straighten,
                                        label: item.hasContents ? _contentsLabel(item) : '+ Contenance',
                                        color: item.hasContents ? AppTheme.accent : AppTheme.textSecondary,
                                        onTap: () => _editContents(item),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  // Lien de modification de correspondance
                                  GestureDetector(
                                    onTap: () => _showAlternativeProductsDialog(item),
                                    child: Text(
                                      item.matchedProduct != null ? 'Modifier la correspondance' : 'Associer un produit',
                                      style: const TextStyle(
                                        color: AppTheme.primary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        decoration: TextDecoration.underline,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            
                            // Prix & Quantité
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    formatEuros(item.price),
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    '${formatAmount(item.quantity).replaceAll('.', ',')} x '
                                    '${formatEuros(item.articlePrice)}',
                                    style: const TextStyle(
                                      color: AppTheme.textMuted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          
          const SizedBox(height: 16),
          
          // Bouton d'importation
          MagicButton(
            text: 'IMPORTER $_selectedCount ARTICLES (${formatEuros(_totalAmount)})',
            onPressed: _selectedCount == 0 || _store == null
                ? null 
                : () {
                    final List<ScannedItem> importedItems = [];
                    final importTimestamp = DateTime.now().millisecondsSinceEpoch;
                    for (var item in _items) {
                      if (item.isSelected) {
                        final lineQuantity = ticketLineQuantity(
                          count: item.quantity,
                          packQuantity: item.hasContents ? item.contentsQuantity : null,
                          packUnit: item.hasContents ? item.contentsUnit : null,
                        );
                        importedItems.add(
                          ScannedItem(
                            // Index inclus : deux lignes identiques du ticket gardent des id distincts
                            id: '${importTimestamp}_${importedItems.length}',
                            name: item.matchedProduct?.name ?? item.rawName,
                            brand: item.matchedProduct?.brand ?? 'Marque inconnue',
                            price: item.price,
                            quantity: lineQuantity.quantity,
                            unit: lineQuantity.unit,
                            scanDate: DateTime.now(),
                            // Produit du foyer sans code-barres : reconnu par son nom
                            barcode: (item.matchedProduct?.barcode.trim().isEmpty ?? true) ? null : item.matchedProduct!.barcode.trim(),
                            imageUrl: item.matchedProduct?.imageUrl ?? 'https://via.placeholder.com/150x150/CCCCCC/000000?text=📦',
                            storeName: _store,
                            nutriscore: item.matchedProduct?.nutriscore,
                            categories: item.matchedProduct?.categories,
                          ),
                        );
                      }
                    }
                    Navigator.of(context).pop(importedItems);
                  },
            isPrimary: true,
          ),
        ],
      ),
    );
  }
}

class _DialogSection extends StatelessWidget {
  final String title;

  const _DialogSection(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 2),
    child: Text(
      title.toUpperCase(),
      style: const TextStyle(color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8),
    ),
  );
}

/// Un produit du foyer proposé pour une ligne de ticket
class _KnownProductTile extends StatelessWidget {
  final KnownProduct product;
  final VoidCallback onTap;

  const _KnownProductTile({super.key, required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cheapest = product.cheapest;
    final details = [
      ?product.brand,
      if (cheapest != null) '${formatEuros(cheapest.price)} chez ${cheapest.storeName}',
    ].join(' · ');
    final image = product.item.imageUrl;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: AppTheme.surfaceLight, borderRadius: BorderRadius.circular(6)),
        child: image != null && image.startsWith('http')
            ? ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(
                  image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.history, color: AppTheme.accent),
                ),
              )
            : const Icon(Icons.history, color: AppTheme.accent),
      ),
      title: Text(
        product.name,
        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: details.isEmpty
          ? null
          : Text(
              details,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      onTap: onTap,
    );
  }
}

/// Petite étiquette sous une ligne du ticket (reconnue, contenance)
class _LineChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _LineChip({super.key, required this.icon, required this.label, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14), child: chip);
  }
}
