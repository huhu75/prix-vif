// Résultat d'un scan de code-barres : le verdict en une phrase (bon prix ici
// ou combien de moins ailleurs), le produit, où l'acheter moins cher, puis le
// prix ici avec le magasin déjà rempli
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
import '../widgets/price_advice_card.dart';
import '../widgets/price_card.dart';
import '../widgets/scan/scan_verdict_card.dart';
import '../widgets/scan/store_picker_sheet.dart';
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
  const ScanSaved({required this.price, required this.store});
}

/// Rien à enregistrer : retour à la caméra pour le produit suivant
class ScanSkipped extends ScanResultAction {
  const ScanSkipped();
}

/// Écran plein du résultat d'un scan. Retourne une [ScanResultAction], ou
/// `null` si l'utilisateur revient en arrière (comme [ScanSkipped]).
class ScanResultScreen extends StatefulWidget {
  final String barcode;

  /// Fiche Open Food Facts, `null` si le produit est inconnu
  final OFFProduct? product;

  /// Derniers prix du produit dans chaque magasin, `null` s'il n'a jamais été relevé
  final ProductStorePrices? knownPrices;

  /// Magasin pré-rempli (le dernier utilisé), `null` s'il faut le choisir
  final String? initialStore;
  final List<String> knownStores;

  /// Conseil d'achat pour un magasin et un prix saisi (équivalent moins cher de la catégorie)
  final PriceAdvice Function(String store, double? price)? advise;

  /// Ajoute le produit scanné à la liste de courses avec la quantité choisie (v2.5.0)
  final Future<void> Function(double quantity)? onAddToList;

  const ScanResultScreen({
    super.key,
    required this.barcode,
    this.product,
    this.knownPrices,
    this.initialStore,
    this.knownStores = const [],
    this.advise,
    this.onAddToList,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  final TextEditingController _price = TextEditingController();
  final FocusNode _priceFocus = FocusNode();
  late String? _store = widget.initialStore;

  @override
  void dispose() {
    _price.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  double? get _typedPrice {
    final value = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    return value != null && value > 0 ? value : null;
  }

  bool get _isUnknown => widget.product == null && widget.knownPrices == null;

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
    if (price == null || store == null) return;
    // Garde-fou : un prix très éloigné du dernier relevé est sans doute une faute de frappe
    final reference = ScanVerdict.unusualPrice(widget.knownPrices, store: store, typed: price);
    if (reference != null && !await _confirmUnusualPrice(price, reference)) {
      if (!mounted) return;
      _priceFocus.requestFocus();
      _price.selection = TextSelection(baseOffset: 0, extentOffset: _price.text.length);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(ScanSaved(price: price, store: store));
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
    final name = widget.product?.name ?? widget.knownPrices?.name ?? 'Produit inconnu';
    final quantity = await showShoppingListQuantitySheet(
      context,
      productName: name,
      initialQuantity: 1,
      alreadyInList: false,
    );
    if (quantity == null || !mounted) return;
    await onAdd(quantity);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final product = widget.product;
    final prices = widget.knownPrices;
    final image = product?.imageUrl;
    final hasImage = image != null && image.startsWith('http') && !image.contains('placeholder');
    final typed = _typedPrice;
    final unitPrice = typed == null ? null : UnitPrice.of(typed, product?.quantity, product?.unit);
    final contents = product?.quantity == null || product?.unit == null
        ? null
        : '${formatAmount(product!.quantity!)} ${product.unit}';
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
        title: NeonTitle(text: _isUnknown ? 'PRODUIT INCONNU' : 'PRODUIT RECONNU', fontSize: 18),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          // Le verdict, en premier : c'est ce qu'on vient chercher en rayon
          if (verdict != null) ...[
            ScanVerdictCard(verdict: verdict),
            const SizedBox(height: 14),
          ],

          // Le produit
          Container(
            key: const ValueKey('scan_result_product'),
            padding: const EdgeInsets.all(14),
            decoration: AppTheme.glassmorphism(),
            child: Row(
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
                          errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
                        )
                      : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted, size: 36),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product?.name ?? prices?.name ?? 'Produit inconnu',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if ((product?.brand ?? prices?.brand) case final brand? when brand.isNotEmpty)
                        Text(brand, style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary)),
                      if (_isUnknown)
                        Text(
                          'Code-barres ${widget.barcode} : pas trouvé sur Open Food Facts',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textMuted),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (product?.nutriscore != null) NutriScoreBadge(score: product!.nutriscore!),
                          if (prices != null)
                            _Pill(
                              icon: Icons.verified,
                              text: 'Déjà vu dans ${prices.storeCount} magasin${prices.storeCount > 1 ? 's' : ''}',
                              color: AppTheme.success,
                            ),
                          if (contents != null) _Pill(icon: Icons.scale_outlined, text: contents, color: AppTheme.accent),
                          if (unitPrice != null)
                            _Pill(icon: Icons.calculate_outlined, text: unitPrice.format(), color: AppTheme.accent),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Où l'acheter moins cher, dès le scan
          if (prices != null) ...[
            StorePricesCard(prices: prices, currentStore: store, typedPrice: typed, showVerdict: false),
            const SizedBox(height: 14),
          ],
          if (showAdvice) ...[
            PriceAdviceCard(advice: advice),
            const SizedBox(height: 14),
          ],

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
                              gradient: LinearGradient(colors: [
                                AppTheme.primary.withValues(alpha: store == null ? 0.45 : 0.3),
                                AppTheme.primary.withValues(alpha: 0.1),
                              ]),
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
              ],
            ),
          ),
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
                onPressed: typed == null || store == null ? null : _save,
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
            gradient: LinearGradient(colors: [
              AppTheme.accent.withValues(alpha: 0.22),
              AppTheme.primary.withValues(alpha: 0.10),
            ]),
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
          Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
