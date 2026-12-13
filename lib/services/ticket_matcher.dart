// Le ticket qui apprend (v2.11.0) : chaque ligne d'un ticket est d'abord
// cherchée parmi les lignes déjà validées sur un ticket précédent (sans appel
// à Open Food Facts), puis sur Open Food Facts. Sa contenance vient de ce que
// le foyer connaît du produit, sinon de la fiche. À l'import, les lignes
// validées sont retenues pour le ticket suivant.
import '../analytics/analytics.dart';
import '../models.dart';
import '../models/extracted_ticket_item.dart';
import '../models/hive_models.dart';
import 'open_food_facts_service.dart';
import 'scan_repository.dart';

/// Source d'un produit retrouvé grâce à un ticket précédent
const String ticketMemorySource = 'Ticket précédent';

/// Marque d'une ligne de ticket importée sans fiche
const String unknownBrand = 'Marque inconnue';

/// Un produit du foyer sous forme de fiche (pour l'associer ou l'ouvrir).
/// La marque est celle enregistrée, telle quelle : la clé produit d'un
/// produit sans code-barres en dépend.
OFFProduct productFromKnown(KnownProduct known) => OFFProduct(
      barcode: known.barcode ?? '',
      name: known.name,
      brand: known.item.brand ?? '',
      nutriscore: known.item.nutriscore,
      categories: known.item.categories ?? const [],
      imageUrl: known.item.imageUrl,
      quantity: known.quantity,
      unit: known.unit,
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
      source: 'Tes relevés',
    );

class TicketMatcher {
  final ScanRepository? repository;

  /// Recherche Open Food Facts d'un libellé de ticket
  final Future<List<OFFProduct>> Function(String rawName) searchByName;

  final Map<String, List<ProductObservation>> _groups;

  TicketMatcher({
    this.repository,
    required this.searchByName,
    List<ScanSession> sessions = const [],
  }) : _groups = groupByProduct(ProductObservation.fromSessions(sessions));

  /// Associe une ligne de ticket à un produit
  Future<ExtractedTicketItem> matchLine({
    required String rawName,
    required double price,
    required double quantity,
  }) async {
    final learned = repository?.getTicketLabel(rawName);
    if (learned != null) {
      final product = _productFromLabel(learned);
      final contents = contentsOf(product);
      return ExtractedTicketItem(
        rawName: rawName,
        price: price,
        quantity: quantity,
        matchedProduct: product,
        candidates: [product],
        learned: true,
        contentsQuantity: contents?.quantity,
        contentsUnit: contents?.unit,
      );
    }

    var candidates = <OFFProduct>[];
    try {
      candidates = await searchByName(rawName);
    } catch (_) {
      // Recherche indisponible : la ligne reste sans fiche, à associer à la main
    }
    final product = candidates.firstOrNull;
    final contents = product == null ? null : contentsOf(product);
    return ExtractedTicketItem(
      rawName: rawName,
      price: price,
      quantity: quantity,
      matchedProduct: product,
      candidates: candidates,
      contentsQuantity: contents?.quantity,
      contentsUnit: contents?.unit,
    );
  }

  /// Contenance d'un article du produit : celle que le foyer lui connaît (ses
  /// relevés, contenance corrigée comprise), sinon celle de la fiche
  ({double? quantity, String unit})? contentsOf(OFFProduct product) {
    final key = productKeyFor(barcode: product.barcode, name: product.name, brand: product.brand);
    final known = productContents(_groups[key] ?? const []);
    if (known != null) return known;
    final unit = product.unit?.trim();
    return unit == null || unit.isEmpty ? null : (quantity: product.quantity, unit: unit);
  }

  /// Retient les lignes importées pour le ticket suivant : le produit associé
  /// et la contenance. Une ligne importée sans fiche ni contenance est oubliée
  /// (association refusée) ; une ligne décochée ne change rien.
  Future<int> learn(Iterable<ExtractedTicketItem> items) async {
    final repository = this.repository;
    if (repository == null) return 0;
    var learned = 0;
    for (final item in items.where((i) => i.isSelected)) {
      final product = item.matchedProduct;
      if (product == null && !item.hasContents) {
        await repository.forgetTicketLabel(item.rawName);
        continue;
      }
      await repository.rememberTicketLabel(StoredTicketLabel(
        label: item.rawName,
        barcode: product?.barcode.trim() ?? '',
        name: product?.name ?? item.rawName,
        // Marque telle que l'import l'écrit : même clé produit au ticket suivant
        brand: product == null ? unknownBrand : product.brand,
        imageUrl: product?.imageUrl,
        nutriscore: product?.nutriscore,
        categories: product?.categories ?? const [],
        quantity: item.hasContents ? item.contentsQuantity : null,
        unit: item.hasContents ? item.contentsUnit!.trim() : null,
        learnedAt: DateTime.now(),
      ));
      learned++;
    }
    return learned;
  }

  static OFFProduct _productFromLabel(StoredTicketLabel label) => OFFProduct(
        barcode: label.barcode,
        name: label.name,
        brand: label.brand ?? '',
        nutriscore: label.nutriscore,
        categories: label.categories,
        imageUrl: label.imageUrl,
        quantity: label.quantity,
        unit: label.unit,
        allergens: const [],
        nutrientLevels: const {},
        nutriments: const {},
        source: ticketMemorySource,
      );
}
