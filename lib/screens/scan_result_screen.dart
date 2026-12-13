// Résultat d'un scan de code-barres : le verdict en une phrase (bon prix ici
// ou combien de moins ailleurs), le produit, où l'acheter moins cher, puis le
// prix ici avec le magasin déjà rempli. Un produit inconnu se nomme ici (nom,
// contenance, ou sa fiche Open Food Facts) : on n'est jamais bloqué.
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../services/open_food_facts_service.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/price_format.dart';
import '../utils/unit_price.dart';
import '../widgets/magic_button.dart';
import '../widgets/magic_title.dart';
import '../widgets/nav_buttons.dart';
import '../widgets/off_match_sheet.dart';
import '../widgets/price_advice_card.dart';
import '../widgets/price_card.dart';
import '../widgets/scan/scan_verdict_card.dart';
import '../widgets/scan/store_picker_sheet.dart';
import '../widgets/contents_field.dart';
import '../widgets/healthier_equivalents_card.dart';
import '../widgets/scan/unknown_product_card.dart';
import '../widgets/shopping_list_quantity_sheet.dart';
import '../widgets/store_prices_card.dart';

/// Ce que l'utilisateur fait du résultat d'un scan
sealed class ScanResultAction {
  const ScanResultAction();
}

/// Prix enregistré dans ce magasin
class ScanSaved extends ScanResultAction {
  final double price;
  final String store;

  /// Le produit à enregistrer : la fiche reçue, celle choisie ici, ou le nom et
  /// la contenance saisis ; `null` pour un produit inconnu laissé sans nom
  final OFFProduct? product;

  const ScanSaved({required this.price, required this.store, this.product});
}

/// Rien à enregistrer : retour à la caméra pour le produit suivant
class ScanSkipped extends ScanResultAction {
  const ScanSkipped();
}

/// Écran plein du résultat d'un scan. Retourne une [ScanResultAction], ou
/// `null` si l'utilisateur revient en arrière (comme [ScanSkipped]).
class ScanResultScreen extends StatefulWidget {
  /// Code-barres scanné ou tapé, vide pour un produit sans code-barres
  final String barcode;

  /// Fiche Open Food Facts (ou tirée des relevés du foyer), `null` si le produit est inconnu
  final OFFProduct? product;

  /// Nom déjà tapé pour un nouveau produit (« Créer « Bananes » » au scanner)
  final String? initialName;

  /// Recherche Open Food Facts par nom pour « Chercher sa fiche », `null` pour la masquer
  final Future<List<OFFProduct>> Function(String query)? searchProducts;

  /// Derniers prix du produit dans chaque magasin, `null` s'il n'a jamais été relevé
  final ProductStorePrices? knownPrices;

  /// Magasin pré-rempli (le dernier utilisé), `null` s'il faut le choisir
  final String? initialStore;
  final List<String> knownStores;

  /// Conseil d'achat pour un magasin et un prix saisi (équivalent moins cher de la catégorie)
  final PriceAdvice Function(String store, double? price)? advise;

  /// Ajoute le produit scanné à la liste de courses avec la quantité choisie
  /// (v2.5.0) ; reçoit le produit tel qu'il est nommé à ce moment
  final Future<void> Function(double quantity, OFFProduct? product)? onAddToList;

  /// Équivalents mieux notés déjà disponibles (foyer ou cache Open Food Facts)
  final List<HealthierEquivalent> healthierEquivalents;

  /// Chargement asynchrone des équivalents (foyer + Open Food Facts)
  final Future<List<HealthierEquivalent>> Function()? loadHealthierEquivalents;

  /// Quantité déjà présente dans Ma liste pour un équivalent
  final double? Function(String productKey)? shoppingListQuantity;

  /// Ajoute un équivalent mieux noté à Ma liste
  final Future<void> Function(HealthierEquivalent equivalent, double quantity)? onAddEquivalentToList;

  const ScanResultScreen({
    super.key,
    required this.barcode,
    this.product,
    this.initialName,
    this.searchProducts,
    this.knownPrices,
    this.initialStore,
    this.knownStores = const [],
    this.advise,
    this.onAddToList,
    this.healthierEquivalents = const [],
    this.loadHealthierEquivalents,
    this.shoppingListQuantity,
    this.onAddEquivalentToList,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  final TextEditingController _price = TextEditingController();
  final FocusNode _priceFocus = FocusNode();
  late String? _store = widget.initialStore;

  /// Fiche du produit : celle reçue, ou celle choisie ici avec « Chercher sa fiche »
  late OFFProduct? _product = widget.product;
  bool _productChosenHere = false;

  // Produit inconnu : nom et contenance saisis ; produit connu sans
  // contenance : contenance saisie après « Ajouter la contenance »
  late final TextEditingController _name = TextEditingController(text: widget.initialName ?? '');
  final TextEditingController _amount = TextEditingController();
  String? _unit;
  bool _showContents = false;

  late List<HealthierEquivalent> _equivalents = widget.healthierEquivalents;
  bool _loadingEquivalents = false;
  final Map<String, double> _addedEquivalents = {};

  @override
  void initState() {
    super.initState();
    _loadEquivalents();
  }

  Future<void> _loadEquivalents() async {
    final loader = widget.loadHealthierEquivalents;
    if (loader == null) return;
    setState(() => _loadingEquivalents = true);
    try {
      final result = await loader();
      if (!mounted) return;
      setState(() {
        _equivalents = result;
        _loadingEquivalents = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingEquivalents = false);
    }
  }

  @override
  void dispose() {
    _price.dispose();
    _priceFocus.dispose();
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  double? get _typedPrice {
    final value = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    return value != null && value > 0 ? value : null;
  }

  bool get _isUnknown => _product == null;

  /// Contenance saisie (« 500 » + « g »), `null` si incomplète
  ({double quantity, String unit})? get _typedContents => parseContents(_amount.text, _unit);

  /// Contenance connue du produit : sa fiche, sinon ses relevés
  PackageSize? get _knownSize =>
      parsePackageSize(_product?.quantity, _product?.unit) ?? widget.knownPrices?.size;

  /// Le produit tel qu'il sera enregistré : sa fiche, sinon le nom et la
  /// contenance saisis, sinon `null` (produit inconnu laissé sans nom)
  OFFProduct? get _identity {
    final product = _product;
    final contents = _typedContents;
    if (product != null) {
      // Contenance ajoutée ici : enregistrée avec le prix
      if (contents == null || _knownSize != null) return product;
      return product.copyWith(quantity: contents.quantity, unit: contents.unit);
    }
    final name = _name.text.trim();
    if (name.isEmpty && contents == null) return null;
    return OFFProduct(
      barcode: widget.barcode,
      name: name.isEmpty ? placeholderProductName(widget.barcode) : name,
      brand: '',
      categories: const [],
      quantity: contents?.quantity,
      unit: contents?.unit,
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
      source: 'Saisi',
    );
  }

  /// Un produit sans code-barres n'existe que par son nom
  bool get _hasIdentity => widget.barcode.isNotEmpty || _product != null || _name.text.trim().isNotEmpty;

  /// « Chercher sa fiche » : la fiche choisie garde le code-barres scanné
  Future<void> _findProduct() async {
    final search = widget.searchProducts;
    if (search == null) return;
    final chosen = await showOffMatchSheet(
      context,
      initialQuery: _product?.name ?? _name.text.trim(),
      search: search,
      title: 'Trouver ce produit',
      description: 'Tape son nom ou sa marque, puis touche le bon produit.',
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _product = widget.barcode.isEmpty ? chosen : chosen.copyWith(barcode: widget.barcode);
      _productChosenHere = true;
    });
  }

  Future<void> _pickStore() async {
    final chosen = await showStorePickerSheet(context, stores: widget.knownStores, current: _store);
    if (chosen != null && mounted) setState(() => _store = chosen);
  }

  /// Dernier prix relevé dans le magasin choisi (pour « Toujours 1,20 € »)
  StorePrice? get _lastPriceHere {
    final store = _store;
    if (store == null) return null;
    return widget.knownPrices?.storePrices.where((p) => p.storeName == store).firstOrNull;
  }

  /// « Toujours 1,20 € » : reprend le dernier prix d'ici, sans clavier
  void _useLastPrice(StorePrice last) {
    _price.text = formatPriceNumber(last.price);
    _priceFocus.unfocus();
    setState(() {});
  }

  Future<void> _save() async {
    final price = _typedPrice;
    final store = _store;
    if (price == null || store == null || !_hasIdentity) return;
    // Garde-fou : un prix très éloigné du dernier relevé est sans doute une faute de frappe
    final reference = ScanVerdict.unusualPrice(widget.knownPrices, store: store, typed: price);
    if (reference != null && !await _confirmUnusualPrice(price, reference)) {
      if (!mounted) return;
      _priceFocus.requestFocus();
      _price.selection = TextSelection(baseOffset: 0, extentOffset: _price.text.length);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(ScanSaved(price: price, store: store, product: _identity));
  }

  Future<bool> _confirmUnusualPrice(double price, StorePrice reference) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('price_check_dialog'),
        backgroundColor: AppTheme.surfaceDark,
        title: Text('${formatEuros(price)} ?', style: const TextStyle(color: AppTheme.textPrimary)),
        content: Text(
          'Dernier relevé : ${formatEuros(reference.price)} chez ${reference.storeName}, '
          '${formatAge(reference.date)}. C\'est bien le bon prix ?',
          style: const TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            key: const ValueKey('price_check_fix'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Corriger'),
          ),
          FilledButton(
            key: const ValueKey('price_check_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Oui, ${formatEuros(price)}'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// « Dans ma liste » : quantité choisie, puis ajout via [widget.onAddToList]
  Future<void> _addToList() async {
    final onAdd = widget.onAddToList;
    if (onAdd == null) return;
    final identity = _identity;
    final name = identity?.name ?? widget.knownPrices?.name ?? 'Produit inconnu';
    final quantity = await showShoppingListQuantitySheet(
      context,
      productName: name,
      initialQuantity: 1,
      alreadyInList: false,
    );
    if (quantity == null || !mounted) return;
    await onAdd(quantity, identity);
  }

  Future<void> _addEquivalentToList(HealthierEquivalent eq) async {
    final current = widget.shoppingListQuantity?.call(eq.productKey) ?? _addedEquivalents[eq.productKey];
    final quantity = await showShoppingListQuantitySheet(
      context,
      productName: eq.name,
      initialQuantity: current ?? 1,
      alreadyInList: current != null,
    );
    if (quantity == null || !mounted) return;
    await widget.onAddEquivalentToList?.call(eq, quantity);
    if (mounted) setState(() => _addedEquivalents[eq.productKey] = quantity);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final product = _product;
    final prices = widget.knownPrices;
    final image = product?.imageUrl;
    final hasImage = image != null && image.startsWith('http') && !image.contains('placeholder');
    final typed = _typedPrice;
    final typedContents = _typedContents;
    final size = _knownSize ??
        (typedContents == null ? null : parsePackageSize(typedContents.quantity, typedContents.unit));
    final unitPrice = typed == null || size == null || size.amount <= 0 ? null : UnitPrice(typed / size.amount, size.unit);
    final knownSize = _knownSize;
    final contents = knownSize == null ? null : formatPackageSize(knownSize);
    final store = _store;
    final verdict = ScanVerdict.calculate(prices, currentStore: store, typedPrice: typed);
    final lastHere = _lastPriceHere;
    final advice = store == null ? null : widget.advise?.call(store, typed);
    // Avec le comparatif, le conseil ne sert plus que pour l'équivalent moins cher
    final showAdvice = advice != null && (prices == null || advice.cheaperEquivalent != null);

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        leading: const AppBackButton(),
        title: NeonTitle(
          text: !_isUnknown
              ? 'PRODUIT RECONNU'
              : widget.barcode.isEmpty
              ? 'NOUVEAU PRODUIT'
              : 'PRODUIT INCONNU',
          fontSize: 18,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          // Le verdict, en premier : c'est ce qu'on vient chercher en rayon
          if (verdict != null) ...[ScanVerdictCard(verdict: verdict), const SizedBox(height: 14)],

          // Le produit : inconnu, on le nomme ici ; connu, sa fiche
          if (_isUnknown)
            UnknownProductCard(
              barcode: widget.barcode,
              name: _name,
              amount: _amount,
              unit: _unit,
              onUnitChanged: (unit) => setState(() => _unit = unit),
              onChanged: () => setState(() {}),
              onFindProduct: widget.searchProducts == null ? null : _findProduct,
            )
          else
            Container(
              key: const ValueKey('scan_result_product'),
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.glassmorphism(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Row(
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: hasImage ? 0.95 : 0.06),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: hasImage
                        ? Image.network(
                            image,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
                          )
                        : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted, size: 36),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product!.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (product.brand case final brand when brand.isNotEmpty && brand != 'Marque inconnue')
                          Text(brand, style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (product.nutriscore != null) NutriScoreBadge(score: product.nutriscore!),
                            if (prices != null)
                              _Pill(
                                icon: Icons.verified,
                                text: 'Déjà vu dans ${prices.storeCount} magasin${prices.storeCount > 1 ? 's' : ''}',
                                color: AppTheme.success,
                              ),
                            if (contents != null)
                              _Pill(icon: Icons.scale_outlined, text: contents, color: AppTheme.accent),
                            if (unitPrice != null)
                              _Pill(icon: Icons.calculate_outlined, text: unitPrice.format(), color: AppTheme.accent),
                          ],
                        ),
                        // Contenance inconnue : facultative, pour comparer au kg / L
                        if (knownSize == null && !_showContents)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const ValueKey('scan_result_add_contents'),
                              onPressed: () => setState(() => _showContents = true),
                              icon: const Icon(Icons.scale_outlined, size: 18),
                              label: const Text('Ajouter la contenance'),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ),
                        // Fiche choisie ici : on peut se raviser
                        if (_productChosenHere)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const ValueKey('scan_result_change_product'),
                              onPressed: _findProduct,
                              icon: const Icon(Icons.swap_horiz, size: 18),
                              label: const Text('Pas le bon ? Changer'),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_showContents && knownSize == null) ...[
                const SizedBox(height: 12),
                Text(
                  'Contenance (pour comparer au kg / L)',
                  style: theme.textTheme.labelLarge?.copyWith(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 6),
                ContentsField(
                  amount: _amount,
                  unit: _unit,
                  onUnitChanged: (unit) => setState(() => _unit = unit),
                  onChanged: () => setState(() {}),
                ),
              ],
                ],
              ),
            ),
          const SizedBox(height: 14),

          // Où l'acheter moins cher, dès le scan
          if (prices != null) ...[
            StorePricesCard(
              prices: prices,
              currentStore: store,
              typedPrice: typed,
              size: size,
              showVerdict: false,
            ),
            const SizedBox(height: 14),
          ],
          if (showAdvice) ...[PriceAdviceCard(advice: advice), const SizedBox(height: 14)],

          // Le prix ici
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            decoration: AppTheme.glassmorphism().copyWith(
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('Ton prix ici', style: theme.textTheme.titleSmall?.copyWith(color: AppTheme.textPrimary)),
                    const SizedBox(width: 12),
                    // Le magasin prend toute la place restante (nom lisible en entier)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: InkWell(
                          key: const ValueKey('scan_result_store'),
                          onTap: _pickStore,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppTheme.primary.withValues(alpha: store == null ? 0.45 : 0.3),
                                  AppTheme.primary.withValues(alpha: 0.1),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppTheme.primary.withValues(alpha: store == null ? 0.9 : 0.5)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.storefront, color: AppTheme.primary, size: 16),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    store == null ? 'Choisir le magasin' : 'chez $store',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const Icon(Icons.expand_more, color: AppTheme.primary, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                TextField(
                  key: const ValueKey('scan_result_price'),
                  controller: _price,
                  focusNode: _priceFocus,
                  // Produit inconnu : rien à comparer, on saisit le prix tout de suite
                  autofocus: prices == null,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: AppTheme.accent),
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: '0,00 €',
                    hintStyle: TextStyle(color: AppTheme.textMuted.withValues(alpha: 0.5)),
                    suffixText: '€',
                    suffixStyle: const TextStyle(fontSize: 26, color: AppTheme.accent),
                  ),
                ),
                // Contenance saisie ici : le prix au kg / L dès qu'elle est complète
                if ((_isUnknown || _showContents) && unitPrice != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'soit ${unitPrice.format()}',
                      key: const ValueKey('scan_result_unit_price'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
          if (isPoorNutriscore(product?.nutriscore) && (_equivalents.isNotEmpty || _loadingEquivalents)) ...[
            const SizedBox(height: 14),
            HealthierEquivalentsCompactCard(
              currentNutriscore: product!.nutriscore!,
              equivalents: _equivalents,
              isLoading: _loadingEquivalents,
              listQuantityOf: (key) => widget.shoppingListQuantity?.call(key) ?? _addedEquivalents[key],
              onAddToList: _addEquivalentToList,
            ),
          ],
        ],
      ),
      // Actions sous le pouce
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Prix inchangé : un tap au lieu du clavier, sous le pouce
              if (lastHere != null && typed == null) ...[
                _SamePriceButton(last: lastHere, onTap: () => _useLastPrice(lastHere)),
                const SizedBox(height: 8),
              ],
              MagicButton(
                key: const ValueKey('scan_result_save'),
                text: 'ENREGISTRER LE PRIX',
                icon: Icons.check,
                onPressed: typed == null || store == null || !_hasIdentity ? null : _save,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (widget.onAddToList != null)
                    Flexible(
                      child: TextButton.icon(
                        key: const ValueKey('scan_result_add_to_list'),
                        onPressed: _addToList,
                        icon: const Icon(Icons.playlist_add, size: 18),
                        label: const Text('Dans ma liste', overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  Flexible(
                    child: TextButton.icon(
                      key: const ValueKey('scan_result_skip'),
                      onPressed: () => Navigator.of(context).pop(const ScanSkipped()),
                      icon: const Icon(Icons.qr_code_scanner, size: 18),
                      label: const Text('Scanner le suivant sans enregistrer', overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// « Toujours 1,20 € · relevé il y a 5 j » : gros bouton sous le pouce, au-dessus d'Enregistrer
class _SamePriceButton extends StatelessWidget {
  final StorePrice last;
  final VoidCallback onTap;

  const _SamePriceButton({required this.last, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('scan_result_same_price'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [AppTheme.accent.withValues(alpha: 0.22), AppTheme.primary.withValues(alpha: 0.10)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.6)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.replay, color: AppTheme.accent, size: 18),
              const SizedBox(width: 8),
              Text(
                'Toujours ${formatEuros(last.price)}',
                style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'relevé ${formatAge(last.date)}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Pill({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 12),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
