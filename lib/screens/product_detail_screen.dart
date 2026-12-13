import 'package:flutter/material.dart';
import '../models.dart';
import '../theme.dart';
import '../analytics/analytics.dart';
import '../models/product_analysis_models.dart';
import '../models/product_category.dart';
import '../services/category_service.dart';
import '../services/scan_repository.dart';
import '../services/open_food_facts_service.dart';
import '../services/product_analysis_service.dart';
import '../utils/unit_price.dart';
import '../utils/price_format.dart';
import 'category_screen.dart';
import '../widgets/article_edit_dialog.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/contents_field.dart';
import '../widgets/healthier_equivalents_card.dart';
import '../widgets/nav_buttons.dart';
import '../widgets/off_match_sheet.dart';
import '../widgets/magic_button.dart';
import '../widgets/price_card.dart';
import '../widgets/product_detail/category_section.dart';
import '../widgets/product_detail/price_evolution_section.dart';
import '../widgets/product_detail/product_info_section.dart';
import '../widgets/product_detail/store_edit_sheet.dart';
import '../widgets/shopping_list_quantity_sheet.dart';
import '../widgets/store_prices_card.dart';

/// Fiche produit sur une seule page, dans l'ordre des objectifs de l'app :
/// le produit, où l'acheter (prix par magasin), l'évolution du prix, le moins
/// cher dans la catégorie, puis les infos Open Food Facts (repliables).
/// En bas, sous le pouce : Ajouter un prix et Modifier.
class ProductDetailScreen extends StatefulWidget {
  final ScanRepository repository;
  final String productId;
  final String productName;

  /// La page s'ouvre directement sur l'évolution du prix (depuis une hausse)
  final bool openOnEvolution;

  /// Service de chargement (remplaçable dans les tests pour éviter le réseau)
  final ProductAnalysisService? analysisService;

  /// Recherche Open Food Facts pour corriger la correspondance (remplaçable dans les tests)
  final Future<List<OFFProduct>> Function(String query)? offSearch;

  /// Recherche d'équivalents Open Food Facts d'une catégorie (remplaçable dans les tests)
  final Future<List<OFFProduct>> Function(String categoryId)? categorySearch;

  /// Appelé après une suppression ou une correction (pour recharger le Dashboard)
  final Future<void> Function()? onChanged;

  const ProductDetailScreen({
    super.key,
    required this.repository,
    required this.productId,
    required this.productName,
    this.openOnEvolution = false,
    this.analysisService,
    this.offSearch,
    this.categorySearch,
    this.onChanged,
  });

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  ProductAnalysisResult? _analysisResult;
  OFFProduct? _offProduct;

  /// Catégorie, produits de la catégorie et conseils d'achat
  ProductAnalysisData? _data;
  bool _isLoading = true;
  String? _error;

  late final OpenFoodFactsService _offService = OpenFoodFactsService()..setRepository(widget.repository);
  List<HealthierEquivalent> _equivalents = const [];
  bool _equivalentsLoading = false;
  bool _equivalentsNetworkError = false;
  int _equivalentsLoadToken = 0;

  /// Choisit (ou change) la catégorie du produit
  Future<void> _chooseCategory() async {
    final data = _data;
    if (data == null) return;
    final chosen = await showCategoryPickerSheet(
      context,
      known: widget.repository.getKnownCategories(),
      current: data.category,
    );
    if (chosen == null || !mounted) return;
    await widget.repository.setProductCategory(data.productKey, chosen);
    await widget.onChanged?.call();
    await _loadAnalysis();
  }

  /// Contenance du produit (en-tête) : la donner à tous ses relevés pour
  /// comparer au kg / L
  Future<void> _editContents() async {
    final data = _data;
    final chosen = await showContentsSheet(
      context,
      productName: _analysisResult?.productName ?? widget.productName,
      current: data?.size,
    );
    if (chosen == null || !mounted) return;
    await widget.repository.setProductContents(widget.productId, chosen.quantity, chosen.unit);
    await widget.onChanged?.call();
    await _loadAnalysis();
  }

  /// Page de la catégorie du produit
  Future<void> _openCategory() async {
    final category = _data?.category;
    if (category == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CategoryScreen(
        repository: widget.repository,
        categoryId: category.id,
        categoryLabel: category.label,
        onChanged: widget.onChanged,
      ),
    ));
    if (mounted) await _loadAnalysis();
  }

  /// Ouvre la fiche d'un autre produit (depuis l'onglet Catégorie)
  void _openProduct(String productId, String productName) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        repository: widget.repository,
        productId: productId,
        productName: productName,
        analysisService: widget.analysisService,
        offSearch: widget.offSearch,
        categorySearch: widget.categorySearch,
        onChanged: widget.onChanged,
      ),
    ));
  }

  @override
  void initState() {
    super.initState();
    _loadAnalysis();
  }

  Future<void> _loadAnalysis() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final service = widget.analysisService ?? ProductAnalysisService(widget.repository);
      final data = await service.load(widget.productId, widget.productName);
      if (!mounted) return;
      setState(() {
        _offProduct = data.offProduct;
        _analysisResult = data.analysis;
        _data = data;
        _isLoading = false;
      });
      await _loadHealthierEquivalents(data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Erreur lors du chargement de l\'analyse : $e';
      });
      debugPrint('Erreur analyse produit: $e');
    }
  }

  Future<void> _loadHealthierEquivalents(ProductAnalysisData data) async {
    final token = ++_equivalentsLoadToken;
    final nutriscore = data.offProduct?.nutriscore ?? data.analysis.nutriscore;
    if (!isPoorNutriscore(nutriscore)) {
      if (mounted) {
        setState(() {
          _equivalents = const [];
          _equivalentsLoading = false;
          _equivalentsNetworkError = false;
        });
      }
      return;
    }

    final household = HealthierEquivalents.select(
      productKey: data.productKey,
      nutriscore: nutriscore,
      categoryGroup: data.categoryGroup,
      scannedProductKeys: data.scannedProductKeys,
    );
    final category = data.category;
    final needsOff = category != null &&
        !category.id.startsWith('perso:') &&
        household.length < HealthierEquivalents.defaultMaxCount;

    if (!needsOff) {
      if (mounted) {
        setState(() {
          _equivalents = household;
          _equivalentsLoading = false;
          _equivalentsNetworkError = false;
        });
      }
      return;
    }

    final cached = widget.categorySearch == null ? _offService.cachedCategoryProducts(category.id) : null;
    if (cached != null) {
      final combined = HealthierEquivalents.select(
        productKey: data.productKey,
        nutriscore: nutriscore,
        categoryGroup: data.categoryGroup,
        offCandidates: [for (final p in cached) p.toEquivalentCandidate()],
        scannedProductKeys: data.scannedProductKeys,
      );
      if (mounted) {
        setState(() {
          _equivalents = combined;
          _equivalentsLoading = false;
          _equivalentsNetworkError = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _equivalents = household;
        _equivalentsLoading = true;
        _equivalentsNetworkError = false;
      });
    }

    try {
      final offProducts = await (widget.categorySearch ?? _offService.searchByCategory)(category.id);
      if (!mounted || token != _equivalentsLoadToken) return;
      final combined = HealthierEquivalents.select(
        productKey: data.productKey,
        nutriscore: nutriscore,
        categoryGroup: data.categoryGroup,
        offCandidates: [for (final p in offProducts) p.toEquivalentCandidate()],
        scannedProductKeys: data.scannedProductKeys,
      );
      setState(() {
        _equivalents = combined;
        _equivalentsLoading = false;
        _equivalentsNetworkError = false;
      });
    } catch (_) {
      if (!mounted || token != _equivalentsLoadToken) return;
      setState(() {
        _equivalents = household;
        _equivalentsLoading = false;
        _equivalentsNetworkError = true;
      });
    }
  }

  Future<void> _addEquivalentToList(HealthierEquivalent eq) async {
    final current = widget.repository.shoppingListQuantity(eq.productKey);
    final quantity = await showShoppingListQuantitySheet(
      context,
      productName: eq.name,
      initialQuantity: current ?? 1,
      alreadyInList: current != null,
    );
    if (quantity == null || !mounted) return;
    await widget.repository.addToShoppingList(
      productId: eq.productId,
      name: eq.name,
      brand: eq.brand,
      imageUrl: eq.imageUrl,
      barcode: eq.barcode,
      quantity: quantity,
    );
    await widget.onChanged?.call();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('« ${eq.name} » dans ta liste (×${formatAmount(quantity)})'),
        duration: const Duration(seconds: 2),
      ));
    }
  }

  Future<void> _handleStoreDeleted(String storeName) async {
    // Supprimer le magasin du produit
    try {
      await widget.repository.removeStoreFromProduct(storeName, widget.productId);
      
      // Recharger l'analyse pour mettre à jour l'UI
      await _loadAnalysis();
      await widget.onChanged?.call();
      
      // Afficher un message de confirmation
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text('« $storeName » retiré de ce produit'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      debugPrint('Erreur suppression magasin: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Erreur lors de la suppression du magasin: $e'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// Supprime le produit (tous ses scans) après confirmation
  Future<void> _deleteProduct() async {
    final count = widget.repository.countProductArticles(widget.productId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        title: Text('Supprimer « ${widget.productName} » ?'),
        content: Text(
          '$count scan${count > 1 ? 's' : ''} de ce produit ${count > 1 ? 'seront retirés' : 'sera retiré'} '
          'de l\'historique et du tableau de bord. Tu ne pourras pas annuler.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Annuler')),
          FilledButton(
            key: const ValueKey('confirm_delete_product'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final removed = await widget.repository.deleteProduct(widget.productId);
    await widget.onChanged?.call();
    navigator.pop(true);
    messenger.showSnackBar(SnackBar(
      content: Text('« ${widget.productName} » supprimé ($removed scan${removed > 1 ? 's' : ''})'),
      duration: const Duration(seconds: 3),
    ));
  }

  /// Rattache le produit à une autre fiche Open Food Facts
  Future<void> _rematchProduct() async {
    final search = widget.offSearch ??
        (OpenFoodFactsService()..setRepository(widget.repository)).searchProducts;
    final chosen = await showOffMatchSheet(context, initialQuery: widget.productName, search: search);
    if (chosen == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final updated = await widget.repository.rematchProduct(
      widget.productId,
      name: chosen.name,
      brand: chosen.brand.isEmpty ? null : chosen.brand,
      barcode: chosen.barcode.isEmpty ? null : chosen.barcode,
      imageUrl: chosen.imageUrl,
      nutriscore: chosen.nutriscore,
      categories: chosen.categories.isEmpty ? null : chosen.categories,
      packQuantity: chosen.quantity,
      packUnit: chosen.unit,
    );
    // Catégorie Open Food Facts de la nouvelle fiche
    if (chosen.barcode.isNotEmpty && chosen.categoryId != null) {
      try {
        await CategoryService(widget.repository)
            .applyFromProduct(chosen.barcode, chosen)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // Taxonomie indisponible : la catégorie sera complétée plus tard
      }
    }
    await widget.onChanged?.call();

    // L'identifiant du produit a changé (nouveau code-barres) : rouvrir sa fiche
    navigator.pushReplacement(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        repository: widget.repository,
        productId: chosen.barcode.isNotEmpty ? chosen.barcode : chosen.name,
        productName: chosen.name,
        analysisService: widget.analysisService,
        offSearch: widget.offSearch,
        categorySearch: widget.categorySearch,
        onChanged: widget.onChanged,
      ),
    ));
    messenger.showSnackBar(SnackBar(
      content: Text('$updated scan${updated > 1 ? 's' : ''} rattaché${updated > 1 ? 's' : ''} à « ${chosen.name} »'),
      duration: const Duration(seconds: 3),
    ));
  }

  /// Modifie un scan précis (prix, date, magasin, quantité) via ArticleEditDialog
  Future<void> _handleEditPricePoint(PricePoint point) async {
    final item = widget.repository.getScannedItem(point.articleId);
    if (item == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de retrouver cet enregistrement')),
        );
      }
      return;
    }
    await _openEditDialogForItem(item);
  }

  /// Ouvre la boîte de dialogue d'édition pour un article donné
  Future<void> _openEditDialogForItem(ScannedItem item) async {
    final result = await showArticleEditDialog(
      context,
      item,
      knownStores: widget.repository.getAllKnownStores(),
    );
    if (result == null || !mounted) return;

    if (result is ArticleUpdated) {
      await widget.repository.updateArticle(result.item);
      await _loadAnalysis();
      await widget.onChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Enregistrement mis à jour : ${formatEuros(result.item.price)} (${result.item.storeName ?? "Sans magasin"})',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else if (result is ArticleDeleted) {
      await widget.repository.deleteArticle(item.id);
      await _loadAnalysis();
      await widget.onChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Scan supprimé'), duration: Duration(seconds: 2)),
        );
      }
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
  }

  /// Menu ⋮ « Modifier un magasin » : la feuille du magasin, après avoir
  /// choisi lequel si le produit en a plusieurs
  Future<void> _pickStoreToEdit() async {
    final stores = _analysisResult?.storeComparison.storesSortedByPrice.map((s) => s.storeName).toList() ?? [];
    if (stores.isEmpty) {
      _showMessage('Aucun magasin pour ce produit : ajoute un prix d\'abord');
      return;
    }
    final store = stores.length == 1
        ? stores.single
        : await showDialog<String>(
            context: context,
            builder: (dialogContext) => SimpleDialog(
              backgroundColor: AppTheme.surfaceDark,
              title: const Text('Quel magasin ?'),
              children: [
                for (final store in stores)
                  SimpleDialogOption(
                    key: ValueKey('pick_store_$store'),
                    onPressed: () => Navigator.of(dialogContext).pop(store),
                    child: Row(
                      children: [
                        const Icon(Icons.storefront_outlined, color: AppTheme.primary),
                        const SizedBox(width: 12),
                        Expanded(child: Text(store)),
                        Text(
                          formatEuros(_analysisResult!.storeComparison.storePrices[store]!.lastPrice),
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
    if (store != null && mounted) await _handleStoreCardEdit(store);
  }

  /// Ajoute un prix vu dans un magasin, sans scanner le produit
  Future<void> _addStorePrice() async {
    final productStores = _analysisResult?.storeComparison.storePrices.keys.toList() ?? const <String>[];
    final result = await showAddStorePriceSheet(
      context,
      productName: _analysisResult?.productName ?? widget.productName,
      knownStores: widget.repository.getAllKnownStores(),
      productStores: productStores,
    );
    if (result == null || !mounted) return;
    final added = await widget.repository.addPriceForProduct(
      widget.productId,
      storeName: result.store,
      price: result.price,
    );
    await _loadAnalysis();
    await widget.onChanged?.call();
    _showMessage(added == null
        ? 'Impossible d\'ajouter ce prix'
        : 'Prix ajouté : ${formatEuros(result.price)} chez ${result.store}');
  }

  /// Ouvre une feuille listant tous les scans du produit pour en corriger un
  Future<void> _handleEditScansList() async {
    final articles = widget.repository.getArticlesForProduct(widget.productId);
    if (!mounted) return;
    if (articles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aucun scan trouvé pour ce produit')),
      );
      return;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Scans de ce produit (${articles.length})',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: AppTheme.textSecondary),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const Text(
                  'Touche un scan pour corriger son prix, sa quantité ou son magasin.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 12),
                const Divider(color: AppTheme.surfaceLight, height: 1),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: articles.length,
                    separatorBuilder: (_, _) => const Divider(color: AppTheme.surfaceLight, height: 1),
                    itemBuilder: (context, index) {
                      final item = articles[index];
                      final dateStr = '${item.scanDate.day}/${item.scanDate.month}/${item.scanDate.year}';
                      final storeStr = item.storeName ?? 'Magasin inconnu';
                      return ListTile(
                        key: ValueKey('product_scan_item_$index'),
                        contentPadding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.receipt_outlined, color: AppTheme.accent, size: 20),
                        ),
                        title: Text(
                          formatEuros(item.price),
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        subtitle: Text(
                          '$storeStr · $dateStr${item.formattedQuantity.isNotEmpty ? " · ${item.formattedQuantity}" : ""}',
                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.edit_outlined, color: AppTheme.accent, size: 18),
                        onTap: () async {
                          Navigator.of(context).pop();
                          await _openEditDialogForItem(item);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Feuille d'un magasin (carte de l'onglet Magasins ou menu ⋮) : changer
  /// de magasin pour ce produit, renommer le magasin partout, corriger le
  /// dernier prix ou retirer le magasin
  Future<void> _handleStoreCardEdit(String storeName) async {
    final info = _analysisResult?.storeComparison.storePrices[storeName];
    if (info == null) return;
    final isUnknown = storeName == ScanRepository.unknownStoreLabel;
    final action = await showStoreEditSheet(
      context,
      storeName: storeName,
      lastPrice: info.lastPrice,
      productScanCount: info.scanCount,
      storeScanCount: widget.repository.countStoreArticles(storeName),
      knownStores: widget.repository.getAllKnownStores(),
      canRename: !isUnknown,
      canRemove: !isUnknown,
    );
    if (action == null || !mounted) return;

    switch (action) {
      case StoreMoved(:final newStore):
        final count = await widget.repository.changeStoreForProduct(widget.productId, storeName, newStore);
        await _loadAnalysis();
        await widget.onChanged?.call();
        _showMessage('$count scan${count > 1 ? 's' : ''} déplacé${count > 1 ? 's' : ''} vers $newStore');
      case StoreRenamed(:final newName):
        final count = await widget.repository.renameStore(storeName, newName);
        await _loadAnalysis();
        await widget.onChanged?.call();
        _showMessage('« $storeName » renommé en « $newName » ($count scan${count > 1 ? 's' : ''})');
      case StoreLastPriceEdit():
        final articles = widget.repository
            .getArticlesForProduct(widget.productId)
            .where((a) => isUnknown ? (a.storeName?.trim().isEmpty ?? true) : a.storeName == storeName)
            .toList();
        if (articles.isNotEmpty) await _openEditDialogForItem(articles.first);
      case StoreRemoved():
        await _handleStoreDeleted(storeName);
    }
  }

  /// Section « Évolution du prix » (pour y ouvrir la page directement)
  final GlobalKey _evolutionKey = GlobalKey();
  bool _openedOnEvolution = false;

  /// Clé produit de la liste de courses (v2.5.0)
  String get _listKey =>
      _data?.productKey ??
      productKeyFor(barcode: widget.productId, name: widget.productName, brand: _offProduct?.brand);

  /// « + Ma liste » : choisit la quantité puis ajoute le produit à la liste
  Future<void> _toggleList() async {
    final current = widget.repository.shoppingListQuantity(_listKey);
    final quantity = await showShoppingListQuantitySheet(
      context,
      productName: _analysisResult?.productName ?? widget.productName,
      initialQuantity: current ?? 1,
      alreadyInList: current != null,
    );
    if (quantity == null || !mounted) return;
    await widget.repository.addToShoppingList(
      productId: widget.productId,
      name: _analysisResult?.productName ?? widget.productName,
      brand: _offProduct?.brand,
      imageUrl: _offProduct?.imageUrl,
      barcode: _offProduct?.barcode,
      quantity: quantity,
    );
    await widget.onChanged?.call();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('« ${_analysisResult?.productName ?? widget.productName} » dans ta liste (×${formatAmount(quantity)})'),
        duration: const Duration(seconds: 2),
      ));
    }
  }

  /// Prix du produit dans chaque magasin (dernier relevé), du moins cher au plus cher
  ProductStorePrices? get _storePrices {
    final analysis = _analysisResult;
    if (analysis == null || analysis.storeComparison.storePrices.isEmpty) return null;
    // Prix au kg / L du même relevé, s'il est connu
    final known = {for (final p in _data?.storePrices?.storePrices ?? const <StorePrice>[]) p.storeName: p};
    UnitPrice? unitPriceOf(String store, double price) {
      final match = known[store];
      return match != null && (match.price - price).abs() < 0.001 ? match.unitPrice : null;
    }

    return ProductStorePrices(
      productId: widget.productId,
      name: analysis.productName,
      storePrices: [
        for (final info in analysis.storeComparison.storesSortedByPrice)
          StorePrice(
            info.storeName,
            info.lastPrice,
            info.lastScanDate,
            unitPrice: unitPriceOf(info.storeName, info.lastPrice),
          ),
      ],
      size: _data?.size,
    );
  }

  /// « Modifier » : les corrections du produit, dans une feuille sous le pouce
  Future<void> _showEditSheet() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      // Hauteur du contenu (un petit écran fait défiler la liste)
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) {
        Widget item(String key, IconData icon, String title, String subtitle, {Color color = AppTheme.primary}) =>
            ListTile(
              key: ValueKey(key),
              leading: Icon(icon, color: color),
              title: Text(title, style: TextStyle(color: color == AppTheme.error ? color : AppTheme.textPrimary)),
              subtitle: Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
              onTap: () => Navigator.of(sheetContext).pop(key),
            );
        return SafeArea(
          child: SingleChildScrollView(
            key: const ValueKey('product_edit_sheet'),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item('edit_action_scans', Icons.edit_note, 'Corriger un prix', 'Prix, magasin ou contenance d\'un relevé',
                    color: AppTheme.accent),
                item('edit_action_store', Icons.storefront, 'Modifier un magasin', 'Le changer, le renommer ou le retirer'),
                item('edit_action_category', Icons.category_outlined, 'Changer la catégorie',
                    'Pour comparer avec les bons produits'),
                item('rematch_product', Icons.find_replace, 'Pas le bon produit ?', 'Choisir la bonne fiche Open Food Facts'),
                item('delete_product', Icons.delete_outline, 'Supprimer ce produit', 'Retire tous ses prix relevés',
                    color: AppTheme.error),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    switch (action) {
      case 'edit_action_scans':
        await _handleEditScansList();
      case 'edit_action_store':
        await _pickStoreToEdit();
      case 'edit_action_category':
        await _chooseCategory();
      case 'rematch_product':
        await _rematchProduct();
      case 'delete_product':
        await _deleteProduct();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return _buildLoadingState();
    }

    if (_error != null) {
      return _buildErrorState(_error!);
    }

    final analysis = _analysisResult;
    if (analysis == null) {
      return _buildEmptyState();
    }

    // Ouverte depuis une hausse : directement sur l'évolution du prix
    if (widget.openOnEvolution && !_openedOnEvolution) {
      _openedOnEvolution = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _evolutionKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300));
      });
    }

    final prices = _storePrices;
    final data = _data;

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        leading: const AppBackButton(),
        title: Text(
          analysis.productName.toUpperCase(),
          // Couleur explicite : le style de titre du thème n'en a pas (texte noir)
          style: const TextStyle(fontSize: 18, color: AppTheme.textPrimary),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ListView(
        key: const ValueKey('product_page'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Le produit
          _ProductHeader(
            product: _offProduct,
            name: analysis.productName,
            category: data?.category,
            size: data?.size,
            storeCount: prices?.storeCount ?? 0,
            listQuantity: widget.repository.shoppingListQuantity(_listKey),
            onChooseCategory: _chooseCategory,
            onEditContents: _editContents,
            onToggleList: _toggleList,
          ),
          const SizedBox(height: 16),

          // Où l'acheter : prix par magasin, un tap pour modifier un magasin
          if (prices != null)
            StorePricesCard(prices: prices, onStoreTap: _handleStoreCardEdit)
          else
            const _InfoCard(text: 'Aucun magasin pour ce produit : ajoute un prix pour comparer.'),
          const SizedBox(height: 24),

          // Évolution du prix
          _SectionTitle(key: _evolutionKey, icon: Icons.show_chart, title: 'Évolution du prix'),
          PriceEvolutionSection(analysis: analysis, onEditPricePoint: _handleEditPricePoint),
          const SizedBox(height: 24),

          // Mieux choisir : équivalents mieux notés quand Nutri-Score D ou E
          if (isPoorNutriscore(_offProduct?.nutriscore ?? analysis.nutriscore)) ...[
            const _SectionTitle(icon: Icons.eco_outlined, title: 'Mieux choisir'),
            HealthierEquivalentsSection(
              equivalents: _equivalents,
              isLoading: _equivalentsLoading,
              networkError: _equivalentsNetworkError,
              hasCategory: data?.category != null,
              listQuantityOf: widget.repository.shoppingListQuantity,
              onOpenHouseholdProduct: (eq) => _openProduct(eq.productId, eq.name),
              onAddToList: _addEquivalentToList,
            ),
            const SizedBox(height: 24),
          ],

          // Le moins cher dans la catégorie
          const _SectionTitle(icon: Icons.category_outlined, title: 'Moins cher dans la catégorie'),
          CategorySection(
            category: data?.category,
            group: data?.categoryGroup,
            productKey: data?.productKey ?? '',
            onChooseCategory: _chooseCategory,
            onOpenProduct: _openProduct,
            onOpenCategory: _openCategory,
          ),
          const SizedBox(height: 24),

          // Infos Open Food Facts, repliées
          Container(
            decoration: AppTheme.glassmorphism(),
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const ValueKey('product_info_section'),
                leading: const Icon(Icons.info_outline, color: AppTheme.primary),
                title: const Text('Infos produit', style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700)),
                subtitle: const Text(
                  'Nutri-Score, nutriments, ingrédients',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
                iconColor: AppTheme.primary,
                collapsedIconColor: AppTheme.textSecondary,
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [ProductInfoSection(product: _offProduct)],
              ),
            ),
          ),
        ],
      ),
      // Actions sous le pouce
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: MagicButton(
                  key: const ValueKey('add_store_price'),
                  text: 'AJOUTER UN PRIX',
                  icon: Icons.add,
                  height: 54,
                  onPressed: _addStorePrice,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  key: const ValueKey('product_edit'),
                  onPressed: _showEditSheet,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Modifier'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary,
                    side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.5)),
                    minimumSize: const Size.fromHeight(54),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Barre d'app des états chargement / erreur / vide : Retour et Accueil
  PreferredSizeWidget _simpleAppBar() {
    return AppBar(
      leading: const AppBackButton(),
      title: Text(
        widget.productName.toUpperCase(),
        style: const TextStyle(fontSize: 18, color: AppTheme.textPrimary),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildLoadingState() {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: _simpleAppBar(),
      body: const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
        ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: _simpleAppBar(),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.error,
                color: Colors.red,
                size: 40,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Erreur',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                error,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              onPressed: _loadAnalysis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: _simpleAppBar(),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.analytics,
                color: AppTheme.primary,
                size: 40,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Aucune donnée disponible',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                'Aucun scan trouvé pour ce produit',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// En-tête de la fiche : photo, nom, marque, Nutri-Score, catégorie, contenance
class _ProductHeader extends StatelessWidget {
  final OFFProduct? product;
  final String name;
  final ProductCategory? category;

  /// Contenance connue (relevés ou fiche), `null` si inconnue
  final PackageSize? size;
  final int storeCount;
  final double? listQuantity;
  final VoidCallback onChooseCategory;
  final VoidCallback onEditContents;
  final VoidCallback onToggleList;

  const _ProductHeader({
    required this.product,
    required this.name,
    required this.category,
    required this.size,
    required this.storeCount,
    required this.listQuantity,
    required this.onChooseCategory,
    required this.onEditContents,
    required this.onToggleList,
  });

  @override
  Widget build(BuildContext context) {
    final p = product;
    final image = p?.imageUrl;
    final hasImage = image != null && image.startsWith('http') && !image.contains('placeholder');
    // Contenance de la fiche telle qu'écrite (« 6 x 1,5 L »), sinon celle des relevés
    final size = this.size;
    final offContents = p?.quantity != null && p?.unit != null ? '${formatAmount(p!.quantity!)} ${p.unit}' : null;
    final contents = size == null || (offContents != null && parsePackageSize(p!.quantity, p.unit) == size)
        ? offContents
        : formatPackageSize(size);
    final brand = p?.brand;
    return Container(
      key: const ValueKey('product_header'),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassmorphism(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: hasImage ? 0.95 : 0.06),
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: hasImage
                ? Image.network(
                    image,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
                  )
                : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted, size: 38),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textPrimary, fontSize: 17, fontWeight: FontWeight.w800),
                ),
                if (brand != null && brand.isNotEmpty && brand != 'Marque inconnue')
                  Text(brand, style: const TextStyle(color: AppTheme.textSecondary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (p?.nutriscore != null) NutriScoreBadge(score: p!.nutriscore!),
                    _HeaderChip(
                      key: const ValueKey('header_category'),
                      icon: Icons.category_outlined,
                      text: category?.label ?? 'Choisir une catégorie',
                      color: category == null ? AppTheme.warning : AppTheme.accent,
                      onTap: onChooseCategory,
                    ),
                    _HeaderChip(
                      key: const ValueKey('header_contents'),
                      icon: Icons.scale_outlined,
                      text: contents ?? 'Ajouter la contenance',
                      color: contents == null ? AppTheme.warning : AppTheme.accent,
                      onTap: onEditContents,
                    ),
                    if (storeCount > 0)
                      _HeaderChip(
                        icon: Icons.storefront,
                        text: '$storeCount magasin${storeCount > 1 ? 's' : ''}',
                        color: AppTheme.success,
                      ),
                    _HeaderChip(
                      key: const ValueKey('header_toggle_list'),
                      icon: Icons.playlist_add,
                      text: listQuantity == null ? 'Ma liste' : 'Liste ×${formatAmount(listQuantity!)}',
                      color: listQuantity == null ? AppTheme.primary : AppTheme.success,
                      onTap: onToggleList,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  final VoidCallback? onTap;

  const _HeaderChip({super.key, required this.icon, required this.text, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 13),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.expand_more, color: color, size: 14),
          ],
        ],
      ),
    );
    return onTap == null ? chip : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: chip);
  }
}

/// Titre d'une section de la fiche
class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionTitle({super.key, required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.primary, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final String text;

  const _InfoCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassmorphism(),
      child: Text(text, style: const TextStyle(color: AppTheme.textSecondary)),
    );
  }
}
