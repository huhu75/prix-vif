import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/product_category.dart';
import 'open_food_facts_service.dart';
import 'scan_repository.dart';

/// Attribue une catégorie aux produits scannés à partir d'Open Food Facts
/// (`compared_to_category`) et traduit son identifiant en français.
class CategoryService {
  final ScanRepository repository;
  final http.Client _client;
  final List<OFFProviderConfig> providers;
  bool _filling = false;

  CategoryService(this.repository, {http.Client? httpClient, List<OFFProviderConfig>? providers})
      : _client = httpClient ?? http.Client(),
        providers = providers ?? OpenFoodFactsService.defaultProviders;

  static const Map<String, String> _headers = {'User-Agent': 'PrixVif - Flutter Scan App - Version 1.0'};
  static const String _offHost = 'world.openfoodfacts.org';

  /// Nom français d'une catégorie (« en:apple-juices » → « Jus de pomme »),
  /// demandé à la taxonomie du fournisseur [host] puis d'Open Food Facts et
  /// mémorisé. Une catégorie sans nom français prend celui de sa catégorie
  /// parente (« Confectionary based spreads » → « Produits à tartiner
  /// sucrés »), sinon son nom anglais. Sans réponse, un libellé tiré de
  /// l'identifiant (non mémorisé, pour réessayer plus tard). [refresh] ignore
  /// le nom mémorisé.
  Future<String> labelFor(String categoryId, {String? host, bool refresh = false}) async {
    return await _fetchLabel(categoryId, host: host, refresh: refresh) ?? humanizeCategoryId(categoryId);
  }

  /// Nom de la catégorie, `null` si aucun hôte n'a répondu
  Future<String?> _fetchLabel(String categoryId, {String? host, bool refresh = false}) async {
    if (!refresh) {
      final cached = repository.getCategoryLabel(categoryId);
      if (cached != null) return cached;
    }
    if (categoryId.startsWith('perso:')) return humanizeCategoryId(categoryId);

    for (final h in {host ?? _offHost, _offHost}) {
      final entries = await _taxonomy(h, [categoryId]);
      final entry = entries?[categoryId];
      if (entry == null) continue;
      var label = entry.fr;
      // Pas de nom français : celui d'une catégorie parente
      if (label == null && entry.parents.isNotEmpty) {
        final parents = await _taxonomy(h, entry.parents);
        label = [for (final parent in entry.parents) parents?[parent]?.fr].nonNulls.firstOrNull;
      }
      label ??= entry.en;
      if (label != null) {
        await repository.saveCategoryLabel(categoryId, label);
        return label;
      }
    }
    return null;
  }

  /// Noms français et anglais et parents de catégories, `null` si [host] ne répond pas
  Future<Map<String, ({String? fr, String? en, List<String> parents})>?> _taxonomy(
    String host,
    List<String> ids,
  ) async {
    try {
      final url = Uri.https(host, '/api/v2/taxonomy', {
        'tagtype': 'categories',
        'tags': ids.join(','),
        'lc': 'fr,en',
        'fields': 'name,parents',
      });
      final response = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map) return null;
      String? text(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;
      return {
        for (final id in ids)
          if (data[id] case final Map entry)
            id: (
              fr: text(entry['name'] is Map ? entry['name']['fr'] : null),
              en: text(entry['name'] is Map ? entry['name']['en'] : null),
              parents: [
                if (entry['parents'] case final List parents)
                  for (final parent in parents)
                    if (parent is String) parent,
              ],
            ),
      };
    } catch (_) {
      // Réseau indisponible ou réponse illisible
      return null;
    }
  }

  /// Une fois : redemande en français le nom des catégories enregistrées
  /// avant la v2.8.0 (certaines l'étaient en anglais). Réessaie au prochain
  /// lancement si Open Food Facts ne répond pas.
  Future<bool> translateStoredLabels() async {
    await repository.ready;
    if (repository.categoryLabelsInFrench) return false;
    final ids = {
      for (final category in repository.getAllProductCategories().values)
        if (!category.id.startsWith('perso:')) category.id,
    };
    var changed = false;
    for (final id in ids) {
      final label = await _fetchLabel(id, refresh: true);
      if (label == null) return changed; // hors ligne : on réessaiera
      final before = repository.getAllProductCategories().values.where((c) => c.id == id && c.label != label);
      if (before.isNotEmpty) changed = true;
      await repository.renameCategory(id, label);
    }
    await repository.markCategoryLabelsInFrench();
    return changed;
  }

  /// Enregistre la catégorie d'un produit trouvé au scan, si Open Food Facts en
  /// donne une (une catégorie choisie à la main est conservée).
  Future<ProductCategory?> applyFromProduct(String barcode, OFFProduct product) async {
    final key = 'bc_${barcode.trim()}';
    final existing = repository.getProductCategory(key);
    final id = product.categoryId;
    if (id == null || (existing != null && (existing.manual || existing.id == id))) return existing;
    final category = ProductCategory(id: id, label: await labelFor(id, host: _hostForSource(product.source)));
    await repository.setProductCategory(key, category);
    return category;
  }

  /// Cherche la catégorie des produits scannés qui n'en ont pas encore (au
  /// plus [max] produits par appel). Retourne le nombre de catégories trouvées.
  Future<int> fillMissing({int max = 40}) async {
    if (_filling) return 0;
    _filling = true;
    var found = 0;
    try {
      await repository.ready;
      for (final barcode in repository.barcodesMissingCategory().take(max)) {
        final result = await _fetchCategoryId(barcode);
        if (result == null) break; // aucun fournisseur ne répond : réessayer plus tard
        final key = 'bc_$barcode';
        final id = result.id;
        if (id == null) {
          await repository.markCategoryUnavailable(key);
          continue;
        }
        await repository.setProductCategory(key, ProductCategory(id: id, label: await labelFor(id, host: result.host)));
        found += 1;
      }
    } finally {
      _filling = false;
    }
    return found;
  }

  String? _hostForSource(String source) {
    for (final provider in providers) {
      if (provider.name == source) return Uri.parse(provider.productBaseUrl).host;
    }
    return null;
  }

  /// Catégorie d'un code-barres et hôte du fournisseur qui la donne. `id` vaut
  /// `null` si aucun fournisseur ne la connaît ; le résultat vaut `null` si
  /// aucun fournisseur n'a répondu (hors-ligne).
  Future<({String? id, String? host})?> _fetchCategoryId(String barcode) async {
    var answered = false;
    for (final provider in providers) {
      try {
        final url = Uri.parse('${provider.productBaseUrl}/$barcode?fields=compared_to_category,categories_tags');
        final response = await _client.get(url, headers: _headers).timeout(const Duration(seconds: 8));
        // 404 : produit inconnu de ce fournisseur, essayer le suivant
        if (response.statusCode == 404) {
          answered = true;
          continue;
        }
        if (response.statusCode != 200) continue;
        answered = true;
        final data = jsonDecode(response.body);
        if (data is Map && data['status'] == 1 && data['product'] is Map) {
          final id = OFFProduct.comparedCategoryOf(Map<String, dynamic>.from(data['product'] as Map));
          // Produit trouvé : sa catégorie (ou son absence) fait foi
          return (id: id, host: id == null ? null : Uri.parse(provider.productBaseUrl).host);
        }
      } catch (_) {
        // Erreur réseau avec ce fournisseur : essayer le suivant
      }
    }
    return answered ? (id: null, host: null) : null;
  }
}
