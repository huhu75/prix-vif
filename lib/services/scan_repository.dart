import 'dart:async';

import 'package:hive_flutter/hive_flutter.dart';
import '../analytics/product_observation.dart';
import '../models.dart';
import '../models/hive_models.dart';
import '../models/product_category.dart';
import '../utils/dates.dart';
import '../utils/product_search.dart';
import '../utils/unit_price.dart';

// ===================================================
// Étape 3c — Couche Repository
// ===================================================
// ScanRepository : interface unique pour toutes les
// opérations de persistance (CRUD scans, articles, cache OFF)
// ===================================================

class ScanRepository {
  static const String _scansBoxName = 'scans';
  static const String _articlesBoxName = 'articles';
  static const String _productsBoxName = 'products_cache';
  static const String _mistralExtractionsBoxName = 'mistral_extractions';
  static const String _pendingOfflineScansBoxName = 'pending_offline_scans';
  static const String _settingsBoxName = 'settings';
  static const String _categoriesBoxName = 'product_categories';
  static const String _shoppingListBoxName = 'shopping_list';
  static const String _ticketLabelsBoxName = 'ticket_labels';

  late Box<Map> _scansBox;
  late Box<Map> _articlesBox;
  late Box<Map> _productsBox;
  late Box<Map> _mistralExtractionsBox;
  late Box<Map> _pendingOfflineScansBox;
  late Box<Map> _settingsBox;

  /// Catégorie de chaque produit, clé = clé produit (`bc_<EAN>` ou `name_<nom>_<marque>`)
  late Box<Map> _categoriesBox;

  /// Liste de courses (v2.5.0), clé = clé produit
  late Box<Map> _shoppingListBox;
  late Box<Map> _ticketLabelsBox;

  bool _isInitialized = false;
  final Completer<void> _ready = Completer<void>();

  /// Se termine quand [init] a ouvert toutes les boxes
  Future<void> get ready => _ready.future;

  /// Initialise Hive et ouvre les boxes
  Future<void> init() async {
    if (_isInitialized) return;

    _scansBox = await Hive.openBox<Map>(_scansBoxName);
    _articlesBox = await Hive.openBox<Map>(_articlesBoxName);
    _productsBox = await Hive.openBox<Map>(_productsBoxName);
    _mistralExtractionsBox = await Hive.openBox<Map>(_mistralExtractionsBoxName);
    _pendingOfflineScansBox = await Hive.openBox<Map>(_pendingOfflineScansBoxName);
    _settingsBox = await Hive.openBox<Map>(_settingsBoxName);
    _categoriesBox = await Hive.openBox<Map>(_categoriesBoxName);
    _shoppingListBox = await Hive.openBox<Map>(_shoppingListBoxName);
    _ticketLabelsBox = await Hive.openBox<Map>(_ticketLabelsBoxName);

    _isInitialized = true;

    // Réparer les sessions vidées par l'ancien comportement de « Enregistrer »
    await _purgeEmptyScans();

    if (!_ready.isCompleted) _ready.complete();
  }

  // ==========================================
  // Données de démo
  // ==========================================

  static const String _demoSeededKey = 'demo_seeded';

  /// Indique si les sessions de démo ont déjà été proposées une fois
  bool get isDemoSeeded => _settingsBox.get(_demoSeededKey)?['value'] == true;

  /// Mémorise que les sessions de démo ont été proposées (ne plus jamais les réinjecter)
  Future<void> markDemoSeeded() async {
    await _settingsBox.put(_demoSeededKey, {'value': true});
  }

  /// Indique si des sessions de démo sont encore présentes
  bool get hasDemoData => ScanSession.demoSessionIds.any(_scansBox.containsKey);

  static const String _demoKeptKey = 'demo_kept';

  /// Les exemples ont été gardés (« Annuler » après leur retrait automatique) :
  /// ils ne sont plus retirés tout seuls (v2.12.0)
  bool get isDemoKept => _settingsBox.get(_demoKeptKey)?['value'] == true;

  Future<void> keepDemoData() async {
    await _settingsBox.put(_demoKeptKey, {'value': true});
  }

  /// Supprime uniquement les sessions de démo (et leurs articles).
  /// Retourne le nombre de sessions supprimées.
  Future<int> removeDemoData() async {
    var removed = 0;
    for (final scanId in ScanSession.demoSessionIds) {
      if (_scansBox.containsKey(scanId)) {
        await deleteScan(scanId);
        removed += 1;
      }
    }
    return removed;
  }

  // ==========================================
  // Catégories des produits
  // ==========================================

  static const String _categoryLabelsKey = 'category_labels';

  /// Une catégorie absente d'Open Food Facts est recherchée de nouveau après ce délai
  static const Duration noCategoryRetryDelay = Duration(days: 30);

  /// Catégorie d'un produit, `null` si elle est inconnue
  ProductCategory? getProductCategory(String productKey) {
    if (!_isInitialized) return null;
    final raw = _categoriesBox.get(productKey);
    if (raw == null || raw['id'] == null) return null;
    return ProductCategory.fromMap(raw);
  }

  /// Toutes les catégories connues, par clé produit
  Map<String, ProductCategory> getAllProductCategories() {
    if (!_isInitialized) return {};
    return {
      for (final key in _categoriesBox.keys)
        if (_categoriesBox.get(key)?['id'] != null)
          key as String: ProductCategory.fromMap(_categoriesBox.get(key)!),
    };
  }

  /// Enregistre la catégorie d'un produit. Une catégorie choisie à la main
  /// n'est remplacée que par une autre catégorie choisie à la main.
  Future<void> setProductCategory(String productKey, ProductCategory category) async {
    final current = getProductCategory(productKey);
    if (current != null && current.manual && !category.manual) return;
    await _categoriesBox.put(productKey, category.toMap());
  }

  /// Retient qu'Open Food Facts n'a pas de catégorie pour ce produit
  /// (pour ne pas le redemander à chaque lancement)
  Future<void> markCategoryUnavailable(String productKey) async {
    if (getProductCategory(productKey) != null) return;
    await _categoriesBox.put(productKey, {'checkedAt': DateTime.now().toIso8601String()});
  }

  /// Catégories différentes déjà attribuées, par libellé
  List<ProductCategory> getKnownCategories() {
    final byId = <String, ProductCategory>{};
    for (final category in getAllProductCategories().values) {
      byId.putIfAbsent(category.id, () => category);
    }
    return byId.values.toList()..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  }

  /// Codes-barres des produits scannés dont la catégorie reste à chercher sur
  /// Open Food Facts (jamais cherchée, ou absente depuis plus de [noCategoryRetryDelay])
  List<String> barcodesMissingCategory({DateTime? now}) {
    final reference = now ?? DateTime.now();
    final barcodes = <String>{};
    for (final raw in _articlesBox.values) {
      final barcode = (raw['barcode'] as String?)?.trim();
      if (barcode == null || barcode.isEmpty || !RegExp(r'^\d+$').hasMatch(barcode)) continue;
      final entry = _categoriesBox.get('bc_$barcode');
      if (entry?['id'] != null) continue;
      final checkedAt = DateTime.tryParse(entry?['checkedAt'] as String? ?? '');
      if (checkedAt != null && reference.difference(checkedAt) < noCategoryRetryDelay) continue;
      barcodes.add(barcode);
    }
    return barcodes.toList();
  }

  /// Nom français mémorisé d'un identifiant de catégorie Open Food Facts
  String? getCategoryLabel(String categoryId) {
    if (!_isInitialized) return null;
    return _settingsBox.get(_categoryLabelsKey)?[categoryId] as String?;
  }

  Future<void> saveCategoryLabel(String categoryId, String label) async {
    final labels = Map<String, dynamic>.from(_settingsBox.get(_categoryLabelsKey) ?? {});
    labels[categoryId] = label;
    await _settingsBox.put(_categoryLabelsKey, labels);
  }

  static const String _frenchLabelsKey = 'category_labels_fr';

  /// Les noms de catégorie enregistrés avant la v2.8.0 ont été traduits en français
  bool get categoryLabelsInFrench => _settingsBox.get(_frenchLabelsKey)?['value'] == true;

  Future<void> markCategoryLabelsInFrench() => _settingsBox.put(_frenchLabelsKey, {'value': true});

  /// Renomme une catégorie pour tous ses produits (choisie à la main ou non)
  Future<void> renameCategory(String categoryId, String label) async {
    for (final entry in getAllProductCategories().entries) {
      final category = entry.value;
      if (category.id != categoryId || category.label == label) continue;
      await _categoriesBox.put(
        entry.key,
        ProductCategory(id: category.id, label: label, manual: category.manual).toMap(),
      );
    }
  }

  // ==========================================
  // Magasins
  // ==========================================

  /// Magasins proposés par défaut (scanner, Mes magasins, correction d'un article)
  static const List<String> defaultStores = [
    'Aldi', 'Auchan', 'Biocoop', 'Carrefour', 'Franprix',
    'Intermarché', 'Leclerc', 'Lidl', 'Monoprix', 'Super U',
  ];

  static const String _storesKey = 'stores';
  static const String _hiddenStoresKey = 'hidden_stores';
  static const String _selectedStoreKey = 'selected_store';

  /// Magasins ajoutés par l'utilisateur (en plus de la liste par défaut)
  List<String> getCustomStores() {
    if (!_isInitialized) return [];
    return (_settingsBox.get(_storesKey)?['names'] as List?)?.cast<String>() ?? [];
  }

  /// Magasins retirés de la liste proposée par l'utilisateur
  List<String> getHiddenStores() {
    if (!_isInitialized) return [];
    return (_settingsBox.get(_hiddenStoresKey)?['names'] as List?)?.cast<String>() ?? [];
  }

  /// Mémorise un magasin ajouté par l'utilisateur (et le rend à nouveau visible)
  Future<void> addCustomStore(String storeName) async {
    final lower = storeName.toLowerCase();
    final stores = getCustomStores();
    if (!stores.any((s) => s.toLowerCase() == lower)) {
      await _settingsBox.put(_storesKey, {'names': [...stores, storeName]});
    }
    final hidden = getHiddenStores().where((s) => s.toLowerCase() != lower).toList();
    await _settingsBox.put(_hiddenStoresKey, {'names': hidden});
  }

  /// Supprime un magasin de la liste proposée : les magasins personnalisés sont
  /// retirés et tout magasin (par défaut compris) est mémorisé comme masqué.
  /// Les prix déjà relevés dans ce magasin restent dans l'historique.
  /// Le dernier magasin choisi est oublié s'il s'agit de celui-là.
  Future<void> removeStore(String storeName) async {
    final lower = storeName.toLowerCase();
    final custom = getCustomStores().where((s) => s.toLowerCase() != lower).toList();
    await _settingsBox.put(_storesKey, {'names': custom});
    final hidden = getHiddenStores();
    if (!hidden.any((s) => s.toLowerCase() == lower)) {
      await _settingsBox.put(_hiddenStoresKey, {'names': [...hidden, storeName]});
    }
    if (getSelectedStore()?.toLowerCase() == lower) {
      await _settingsBox.delete(_selectedStoreKey);
    }
  }

  /// Dernier magasin sélectionné dans le scanner
  String? getSelectedStore() {
    if (!_isInitialized) return null;
    return _settingsBox.get(_selectedStoreKey)?['name'] as String?;
  }

  Future<void> saveSelectedStore(String storeName) async {
    await _settingsBox.put(_selectedStoreKey, {'name': storeName});
  }

  // ==========================================
  // Paramètres (Settings)
  // ==========================================

  /// Sauvegarde la clé API Mistral
  Future<void> saveMistralApiKey(String key) async {
    await _settingsBox.put('mistral_api_key', {'key': key});
  }

  /// Récupère la clé API Mistral
  String? getMistralApiKey() {
    final data = _settingsBox.get('mistral_api_key');
    if (data == null) return null;
    return data['key'] as String?;
  }

  // ==========================================
  // CRUD — Scans (sessions)
  // ==========================================

  /// Sauvegarde une session complète (scan + articles)
  ///
  /// Si des articles étaient déjà rattachés à une autre session (cas du bouton
  /// « Enregistrer » qui regroupe des scans déjà sauvegardés automatiquement),
  /// ils sont déplacés dans cette session et les sessions d'origine devenues
  /// vides sont supprimées.
  Future<void> saveScan(ScanSession session) async {
    final previousScanIds = <String>{};
    for (final item in session.items) {
      final previousScanId = _articlesBox.get(item.id)?['scanId'] as String?;
      if (previousScanId != null && previousScanId != session.id) {
        previousScanIds.add(previousScanId);
      }
    }

    final storedScan = StoredScan(
      id: session.id,
      date: session.date,
      endDate: session.endDate,
      type: session.type,
      storeName: session.storeName,
      totalAmount: session.totalAmount,
    );

    // Persister le scan
    await _scansBox.put(session.id, storedScan.toMap());

    // Persister chaque article du scan
    for (final item in session.items) {
      await saveArticle(item, session.id);
    }

    // Supprimer les sessions d'origine qui n'ont plus aucun article
    for (final scanId in previousScanIds) {
      if (!_scanHasArticles(scanId)) {
        await _scansBox.delete(scanId);
      }
    }
  }

  bool _scanHasArticles(String scanId) =>
      _articlesBox.values.any((article) => article['scanId'] == scanId);

  /// Supprime les sessions qui n'ont plus aucun article
  Future<void> _purgeEmptyScans() async {
    final scanIdsWithArticles = _articlesBox.values
        .map((article) => article['scanId'])
        .toSet();
    final emptyScanKeys = _scansBox.keys
        .where((key) => !scanIdsWithArticles.contains(_scansBox.get(key)?['id']))
        .toList();
    if (emptyScanKeys.isNotEmpty) {
      await _scansBox.deleteAll(emptyScanKeys);
    }
  }

  /// Récupère toutes les sessions, triées par date décroissante
  Future<List<ScanSession>> getAllScans() async {
    final scans = <ScanSession>[];

    for (final key in _scansBox.keys) {
      final scanMap = _scansBox.get(key);
      if (scanMap == null) continue;

      final storedScan = StoredScan.fromMap(scanMap);

      // Récupérer les articles associés
      final articles = await getArticlesForScan(storedScan.id);

      scans.add(ScanSession(
        id: storedScan.id,
        items: articles,
        date: storedScan.date,
        endDate: storedScan.endDate,
        storeName: storedScan.storeName,
        type: storedScan.type,
      ));
    }

    // Tri par date décroissante
    scans.sort((a, b) => b.date.compareTo(a.date));
    return scans;
  }

  /// Supprime une session et ses articles associés
  Future<void> deleteScan(String scanId) async {
    await _scansBox.delete(scanId);

    // Supprimer les articles associés
    final keysToDelete = <dynamic>[];
    for (final key in _articlesBox.keys) {
      final articleMap = _articlesBox.get(key);
      if (articleMap != null && articleMap['scanId'] == scanId) {
        keysToDelete.add(key);
      }
    }
    for (final key in keysToDelete) {
      await _articlesBox.delete(key);
    }
  }

  /// Supprime toutes les sessions et tous les articles
  Future<void> clearAllScans() async {
    await _scansBox.clear();
    await _articlesBox.clear();
  }

  // ==========================================
  // CRUD — Articles
  // ==========================================

  /// Sauvegarde un article lié à un scan
  Future<void> saveArticle(ScannedItem item, String scanId) async {
    final storedArticle = StoredArticle(
      id: item.id,
      name: item.name,
      brand: item.brand,
      price: item.price,
      currency: item.currency,
      quantity: item.quantity,
      unit: item.unit,
      scanDate: item.scanDate,
      imageUrl: item.imageUrl,
      barcode: item.barcode,
      storeName: item.storeName,
      nutriscore: item.nutriscore,
      categories: item.categories,
      scanId: scanId,
    );

    await _articlesBox.put(item.id, storedArticle.toMap());
  }

  /// Met à jour un article déjà enregistré (prix, nom, contenance, magasin…)
  /// sans changer sa session
  Future<void> updateArticle(ScannedItem item) async {
    final scanId = _articlesBox.get(item.id)?['scanId'] as String?;
    if (scanId == null) return;
    await saveArticle(item, scanId);

    // Mettre à jour le montant total et le magasin de la session si applicable
    final scanMap = _scansBox.get(scanId);
    if (scanMap != null) {
      final sessionArticles = await getArticlesForScan(scanId);
      final newTotal = sessionArticles.fold(0.0, (sum, a) => sum + a.price);
      final updatedScanMap = Map<String, dynamic>.from(scanMap);
      updatedScanMap['totalAmount'] = newTotal;
      if (sessionArticles.length == 1 || scanMap['type'] == 'barcode') {
        updatedScanMap['storeName'] = item.storeName;
      }
      await _scansBox.put(scanId, updatedScanMap);
    }
  }

  /// Récupère un article scanné par son identifiant
  ScannedItem? getScannedItem(String articleId) {
    final articleMap = _articlesBox.get(articleId);
    if (articleMap == null) return null;
    final stored = StoredArticle.fromMap(articleMap);
    return ScannedItem(
      id: stored.id,
      name: stored.name,
      brand: stored.brand,
      price: stored.price,
      currency: stored.currency,
      quantity: stored.quantity,
      unit: stored.unit,
      scanDate: stored.scanDate,
      imageUrl: stored.imageUrl,
      barcode: stored.barcode,
      storeName: stored.storeName,
      nutriscore: stored.nutriscore,
      categories: stored.categories,
    );
  }

  /// Récupère tous les articles scannés appartenant à un produit donné
  List<ScannedItem> getArticlesForProduct(String productId) {
    final items = <ScannedItem>[];
    for (final key in _articlesBox.keys) {
      final articleMap = _articlesBox.get(key);
      if (articleMap == null) continue;
      if (_matchesProduct(articleMap, productId)) {
        final stored = StoredArticle.fromMap(articleMap);
        items.add(ScannedItem(
          id: stored.id,
          name: stored.name,
          brand: stored.brand,
          price: stored.price,
          currency: stored.currency,
          quantity: stored.quantity,
          unit: stored.unit,
          scanDate: stored.scanDate,
          imageUrl: stored.imageUrl,
          barcode: stored.barcode,
          storeName: stored.storeName,
          nutriscore: stored.nutriscore,
          categories: stored.categories,
        ));
      }
    }
    // Trier par date décroissante
    items.sort((a, b) => b.scanDate.compareTo(a.scanDate));
    return items;
  }

  /// Nom affiché par la fiche produit pour les scans sans magasin
  static const String unknownStoreLabel = 'Inconnu';

  /// L'article est-il affiché sous [storeName] dans la fiche produit ?
  /// ([unknownStoreLabel] regroupe les articles sans magasin)
  static bool _isInStore(String? articleStore, String storeName) {
    final store = articleStore?.trim() ?? '';
    if (storeName == unknownStoreLabel) return store.isEmpty || store == unknownStoreLabel;
    return store == storeName.trim();
  }

  /// Magasin d'une session : celui de ses articles s'ils sont tous du même
  /// magasin (sinon il ne change pas, ex. un ticket corrigé article par article)
  Future<void> _syncScanStore(String scanId) async {
    final scanMap = _scansBox.get(scanId);
    if (scanMap == null) return;
    final stores = _articlesBox.values
        .where((a) => a['scanId'] == scanId)
        .map((a) => (a['storeName'] as String?)?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();
    if (stores.length != 1 || scanMap['storeName'] == stores.single) return;
    await _scansBox.put(scanId, {...Map<String, dynamic>.from(scanMap), 'storeName': stores.single});
  }

  /// Change le magasin de tous les scans d'un produit (ou ceux associés à un magasin particulier)
  Future<int> changeStoreForProduct(String productId, String? oldStore, String newStore) async {
    final cleanNewStore = newStore.trim();
    if (cleanNewStore.isEmpty) return 0;

    final allArticles = getAllStoredArticles();
    int count = 0;
    final touchedScans = <String>{};

    for (final article in allArticles) {
      if (_matchesProduct(article.toMap(), productId)) {
        if (oldStore != null && oldStore.isNotEmpty && !_isInStore(article.storeName, oldStore)) {
          continue;
        }

        final updatedArticle = StoredArticle(
          id: article.id,
          name: article.name,
          brand: article.brand,
          price: article.price,
          currency: article.currency,
          quantity: article.quantity,
          unit: article.unit,
          scanDate: article.scanDate,
          imageUrl: article.imageUrl,
          barcode: article.barcode,
          storeName: cleanNewStore,
          nutriscore: article.nutriscore,
          categories: article.categories,
          scanId: article.scanId,
        );

        await _articlesBox.put(article.id, updatedArticle.toMap());
        touchedScans.add(article.scanId);
        count++;
      }
    }
    // Sessions dont tous les articles sont maintenant dans le nouveau magasin
    for (final scanId in touchedScans) {
      await _syncScanStore(scanId);
    }
    // Nouveau magasin proposé ensuite dans le scanner
    if (count > 0) await addCustomStore(cleanNewStore);
    return count;
  }

  /// Nombre d'articles (tous produits confondus) enregistrés dans [storeName]
  int countStoreArticles(String storeName) =>
      _articlesBox.values.where((a) => _isInStore(a['storeName'] as String?, storeName)).length;

  /// Renomme un magasin partout : articles, sessions, liste du scanner et
  /// dernier magasin choisi. Renommer vers un magasin existant fusionne les
  /// deux (ex. corriger « Carefour » en « Carrefour »).
  /// Retourne le nombre d'articles modifiés.
  Future<int> renameStore(String oldName, String newName) async {
    final from = oldName.trim();
    final to = newName.trim();
    if (from.isEmpty || to.isEmpty || from == to || from == unknownStoreLabel) return 0;

    var count = 0;
    for (final key in _articlesBox.keys.toList()) {
      final map = _articlesBox.get(key);
      if (map == null || (map['storeName'] as String?)?.trim() != from) continue;
      await _articlesBox.put(key, {...Map<String, dynamic>.from(map), 'storeName': to});
      count++;
    }
    for (final key in _scansBox.keys.toList()) {
      final map = _scansBox.get(key);
      if (map == null || (map['storeName'] as String?)?.trim() != from) continue;
      await _scansBox.put(key, {...Map<String, dynamic>.from(map), 'storeName': to});
    }

    // Liste du scanner : l'ancien nom disparaît, le nouveau le remplace (dans
    // cet ordre : un simple changement de majuscules reste visible)
    final wasSelected = getSelectedStore()?.trim().toLowerCase() == from.toLowerCase();
    await removeStore(from);
    await addCustomStore(to);
    if (wasSelected) await saveSelectedStore(to);
    return count;
  }

  /// Enregistre un prix relevé sans scanner (depuis la fiche produit) : un
  /// nouvel article copié du scan le plus récent du produit, dans sa propre
  /// session. Retourne `null` si le produit n'a aucun scan.
  Future<ScannedItem?> addPriceForProduct(
    String productId, {
    required String storeName,
    required double price,
    DateTime? date,
  }) async {
    final store = storeName.trim();
    if (store.isEmpty) return null;
    final articles = getArticlesForProduct(productId);
    if (articles.isEmpty) return null;
    // Référence : de préférence un scan d'un seul article (la contenance d'une
    // ligne de ticket « 2 x 1 L » ou « 3 unité » ne vaut pas pour un prix à l'unité)
    bool isLine(ScannedItem a) =>
        (a.unit?.trim().startsWith('x ') ?? false) || ticketLineCount(a.quantity, a.unit) != 1;
    final reference = articles.firstWhere((a) => !isLine(a), orElse: () => articles.first);
    final isPack = isLine(reference);
    final when = date ?? DateTime.now();
    final id = 'manual_${when.microsecondsSinceEpoch}';
    final item = ScannedItem(
      id: id,
      name: reference.name,
      brand: reference.brand,
      price: price,
      currency: reference.currency,
      quantity: isPack ? null : reference.quantity,
      unit: isPack ? null : reference.unit,
      scanDate: when,
      imageUrl: reference.imageUrl,
      barcode: reference.barcode,
      storeName: store,
      nutriscore: reference.nutriscore,
      categories: reference.categories,
    );
    await saveScan(ScanSession(
      id: id,
      items: [item],
      date: when,
      endDate: when,
      storeName: store,
      type: 'barcode',
    ));
    await addCustomStore(store);
    return item;
  }

  /// Récupère la liste de tous les magasins connus (historique + personnalisés + courants),
  /// hors magasins supprimés par l'utilisateur
  List<String> getAllKnownStores() {
    final hidden = getHiddenStores().map((s) => s.toLowerCase()).toSet();
    final stores = <String>{};
    // Magasins courants
    stores.addAll(defaultStores);
    // Magasins personnalisés
    stores.addAll(getCustomStores());
    // Magasins trouvés dans les articles enregistrés
    for (final article in getAllStoredArticles()) {
      if (article.storeName != null && article.storeName!.trim().isNotEmpty) {
        stores.add(article.storeName!.trim());
      }
    }
    final list = stores
        .where((s) => !hidden.contains(s.toLowerCase()))
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  /// Supprime un article ; sa session est supprimée si elle devient vide
  Future<void> deleteArticle(String articleId) async {
    final scanId = _articlesBox.get(articleId)?['scanId'] as String?;
    await _articlesBox.delete(articleId);
    if (scanId != null && !_scanHasArticles(scanId)) {
      await _scansBox.delete(scanId);
    }
  }

  /// Récupère les articles d'un scan donné
  Future<List<ScannedItem>> getArticlesForScan(String scanId) async {
    final items = <ScannedItem>[];

    for (final key in _articlesBox.keys) {
      final articleMap = _articlesBox.get(key);
      if (articleMap == null) continue;
      if (articleMap['scanId'] != scanId) continue;

      final stored = StoredArticle.fromMap(articleMap);
      items.add(ScannedItem(
        id: stored.id,
        name: stored.name,
        brand: stored.brand,
        price: stored.price,
        currency: stored.currency,
        quantity: stored.quantity,
        unit: stored.unit,
        scanDate: stored.scanDate,
        imageUrl: stored.imageUrl,
        barcode: stored.barcode,
        storeName: stored.storeName,
        nutriscore: stored.nutriscore,
        categories: stored.categories,
      ));
    }

    return items;
  }

  // ==========================================
  // Cache — Produits OFF
  // ==========================================

  /// Récupère un produit du cache par EAN
  CachedProduct? getCachedProduct(String ean) {
    final map = _productsBox.get(ean);
    if (map == null) return null;
    return CachedProduct.fromMap(map);
  }

  /// Met en cache un produit OFF (clé = EAN)
  Future<void> cacheProduct(CachedProduct product) async {
    await _productsBox.put(product.ean, product.toMap());
  }

  /// Nombre total de scans persistés
  int get scanCount => _scansBox.length;

  // ==========================================
  // Extractions Mistral — Pour rejouer sans coût
  // ==========================================

  /// Sauvegarde une extraction Mistral brute
  Future<void> saveMistralExtraction(StoredMistralExtraction extraction) async {
    await _mistralExtractionsBox.put(extraction.id, extraction.toMap());
  }

  // ==========================================
  // Scans en attente — Mode hors-ligne (Étape 5c)
  // ==========================================

  /// Sauvegarde un scan en attente de traitement (hors-ligne)
  Future<void> savePendingOfflineScan(PendingOfflineScan scan) async {
    await _pendingOfflineScansBox.put(scan.id, scan.toMap());
  }

  /// Récupère tous les scans en attente
  List<PendingOfflineScan> getAllPendingOfflineScans() {
    final pending = <PendingOfflineScan>[];
    for (final key in _pendingOfflineScansBox.keys) {
      final map = _pendingOfflineScansBox.get(key);
      if (map != null) {
        pending.add(PendingOfflineScan.fromMap(map));
      }
    }
    // Tri par date croissante (FIFO)
    pending.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return pending;
  }

  /// Supprime un scan en attente
  Future<void> deletePendingOfflineScan(String id) async {
    await _pendingOfflineScansBox.delete(id);
  }

  /// Vérifie s'il y a des scans en attente
  bool hasPendingOfflineScans() {
    return _pendingOfflineScansBox.isNotEmpty;
  }

  /// Nombre de scans en attente
  int get pendingOfflineScanCount => _pendingOfflineScansBox.length;

  // ==========================================
  // Analyse par produit — Étape 6
  // ==========================================

  /// Récupère tous les articles avec leurs informations complètes
  List<StoredArticle> getAllStoredArticles() {
    final allArticles = <StoredArticle>[];
    for (final key in _articlesBox.keys) {
      final articleMap = _articlesBox.get(key);
      if (articleMap != null) {
        allArticles.add(StoredArticle.fromMap(articleMap));
      }
    }
    return allArticles;
  }

  /// Récupère l'historique des prix d'un produit dans tous les magasins
  /// Retourne une map : storeName to List of PricePoint
  Map<String, List<Map<String, dynamic>>> getPriceHistoryByStore(String productId) {
    final historyByStore = <String, List<Map<String, dynamic>>>{};
    
    for (final key in _articlesBox.keys) {
      final articleMap = _articlesBox.get(key);
      if (articleMap == null) continue;
      
      final articleStore = articleMap['storeName'] as String? ?? 'Inconnu';
      
      if (_matchesProduct(articleMap, productId)) {
        if (!historyByStore.containsKey(articleStore)) {
          historyByStore[articleStore] = [];
        }
        historyByStore[articleStore]!.add({
          'id': key,
          'date': articleMap['scanDate'],
          'price': articleMap['price'],
          'quantity': articleMap['quantity'],
          'unit': articleMap['unit'],
          // Une ligne de ticket « 2 × Lait » porte le prix des deux
          'articleCount': _scansBox.get(articleMap['scanId'])?['type'] == 'ticket'
              ? ticketLineCount((articleMap['quantity'] as num?)?.toDouble(), articleMap['unit'] as String?)
              : 1.0,
        });
      }
    }
    
    // Tri chaque liste par date
    for (final store in historyByStore.keys) {
      historyByStore[store]!.sort((a, b) => 
          DateTime.parse(a['date'] as String).compareTo(
              DateTime.parse(b['date'] as String)));
    }
    
    return historyByStore;
  }

  /// Supprime un magasin de tous les articles d'un produit
  /// Met à jour le storeName à null pour tous les articles correspondants
  Future<void> removeStoreFromProduct(String storeName, String productId) async {
    final allArticles = getAllStoredArticles();
    
    for (final article in allArticles) {
      if (_matchesProduct(article.toMap(), productId) && article.storeName == storeName) {
        // Créer une copie modifiée de l'article
        final updatedArticle = StoredArticle(
          id: article.id,
          name: article.name,
          brand: article.brand,
          price: article.price,
          currency: article.currency,
          quantity: article.quantity,
          unit: article.unit,
          scanDate: article.scanDate,
          imageUrl: article.imageUrl,
          barcode: article.barcode,
          storeName: null, // Supprimer le magasin
          nutriscore: article.nutriscore,
          categories: article.categories,
          scanId: article.scanId,
        );
        
        // Sauvegarder l'article modifié
        await _articlesBox.put(article.id, updatedArticle.toMap());
      }
    }
  }

  // ==========================================
  // Corrections au niveau d'un produit
  // ==========================================

  /// Un article appartient au produit [productId] s'il a cet id, ce code-barres
  /// ou ce nom (même règle que l'historique affiché par la fiche produit)
  static bool _matchesProduct(Map article, String productId) =>
      article['id'] == productId || article['barcode'] == productId || article['name'] == productId;

  /// Nombre d'articles (scans) enregistrés pour un produit
  int countProductArticles(String productId) =>
      _articlesBox.values.where((a) => _matchesProduct(a, productId)).length;

  /// Supprime tous les articles d'un produit ; les sessions devenues vides sont supprimées.
  /// Retourne le nombre d'articles supprimés.
  Future<int> deleteProduct(String productId) async {
    final ids = _articlesBox.values
        .where((a) => _matchesProduct(a, productId))
        .map((a) => a['id'] as String)
        .toList();
    for (final id in ids) {
      await deleteArticle(id);
    }
    return ids.length;
  }

  /// Associe tous les articles d'un produit à une autre fiche Open Food Facts
  /// (correspondance erronée). Le prix, la date et le magasin de chaque scan
  /// sont conservés ; une ligne de ticket de N articles reste un pack de N.
  /// Retourne le nombre d'articles modifiés.
  Future<int> rematchProduct(
    String productId, {
    required String name,
    String? brand,
    String? barcode,
    String? imageUrl,
    String? nutriscore,
    List<String>? categories,
    double? packQuantity,
    String? packUnit,
  }) async {
    final articles = _articlesBox.values
        .where((a) => _matchesProduct(a, productId))
        .map(StoredArticle.fromMap)
        .toList();
    for (final article in articles) {
      final lineQuantity = _lineQuantity(article, packQuantity, packUnit);

      await _articlesBox.put(
        article.id,
        StoredArticle(
          id: article.id,
          name: name,
          brand: brand,
          price: article.price,
          currency: article.currency,
          quantity: lineQuantity.quantity,
          unit: lineQuantity.unit,
          scanDate: article.scanDate,
          imageUrl: imageUrl,
          barcode: barcode,
          storeName: article.storeName,
          nutriscore: nutriscore,
          categories: categories,
          scanId: article.scanId,
        ).toMap(),
      );
    }
    await _rematchTicketLabels(
      productId,
      name: name,
      brand: brand,
      barcode: barcode,
      imageUrl: imageUrl,
      nutriscore: nutriscore,
      categories: categories,
      packQuantity: packQuantity,
      packUnit: packUnit,
    );
    return articles.length;
  }

  /// « Pas le bon produit » corrige aussi les lignes de ticket retenues pour
  /// ce produit : le ticket suivant prend le bon (v2.11.0)
  Future<void> _rematchTicketLabels(
    String productId, {
    required String name,
    String? brand,
    String? barcode,
    String? imageUrl,
    String? nutriscore,
    List<String>? categories,
    double? packQuantity,
    String? packUnit,
  }) async {
    final entries = _ticketLabelsBox.toMap().entries.where((e) => _matchesProduct(e.value, productId)).toList();
    for (final entry in entries) {
      final label = StoredTicketLabel.fromMap(entry.value);
      final hasPack = packUnit != null && packUnit.trim().isNotEmpty;
      await _ticketLabelsBox.put(
        entry.key,
        StoredTicketLabel(
          label: label.label,
          barcode: barcode?.trim() ?? '',
          name: name,
          brand: brand,
          imageUrl: imageUrl,
          nutriscore: nutriscore,
          categories: categories ?? const [],
          quantity: hasPack ? packQuantity : null,
          unit: hasPack ? packUnit.trim() : null,
          learnedAt: label.learnedAt,
        ).toMap(),
      );
    }
  }

  /// Quantité et unité d'un article pour une contenance [packQuantity]
  /// [packUnit] : le nombre d'articles d'une ligne (pack « x … » ou unités
  /// d'un ticket) est conservé
  static ({double? quantity, String? unit}) _lineQuantity(StoredArticle article, double? packQuantity, String? packUnit) {
    final unit = article.unit?.trim();
    final isPack = unit != null && unit.toLowerCase().startsWith('x ');
    final isCount = unit == null || unit.isEmpty || unit == 'unité';
    final count = (isPack || isCount) ? (article.quantity ?? 1) : 1.0;
    return ticketLineQuantity(count: count, packQuantity: packQuantity, packUnit: packUnit);
  }

  /// Donne la contenance [quantity] [unit] (« 500 » « g ») à tous les articles
  /// du produit, pour comparer ses prix au kg / L. Retourne le nombre d'articles modifiés.
  Future<int> setProductContents(String productId, double quantity, String unit) async {
    final articles = _articlesBox.values
        .where((a) => _matchesProduct(a, productId))
        .map(StoredArticle.fromMap)
        .toList();
    for (final article in articles) {
      final lineQuantity = _lineQuantity(article, quantity, unit);
      final map = article.toMap()
        ..['quantity'] = lineQuantity.quantity
        ..['unit'] = lineQuantity.unit;
      await _articlesBox.put(article.id, map);
    }
    return articles.length;
  }

  // ==========================================
  // Liste de courses (v2.5.0)
  // ==========================================

  /// La liste de courses, dans l'ordre d'ajout (la plus récente en dernier)
  List<ShoppingListItem> getShoppingList() {
    if (!_isInitialized) return [];
    return [
      for (final key in _shoppingListBox.keys)
        if (key is String && _shoppingListBox.get(key) != null)
          ShoppingListItem.fromMap(key, _shoppingListBox.get(key)!),
    ]..sort((a, b) => a.addedAt.compareTo(b.addedAt));
  }

  /// Quantité de [productKey] dans la liste, `null` s'il n'y est pas
  double? shoppingListQuantity(String productKey) {
    if (!_isInitialized) return null;
    final raw = _shoppingListBox.get(productKey);
    if (raw == null) return null;
    return ShoppingListItem.fromMap(productKey, raw).quantity;
  }

  /// Ajoute un produit à la liste (ou met à jour sa quantité s'il y est déjà)
  Future<ShoppingListItem> addToShoppingList({
    required String productId,
    required String name,
    String? brand,
    String? imageUrl,
    String? barcode,
    double quantity = 1,
  }) async {
    final key = productKeyFor(barcode: barcode, name: name, brand: brand);
    final existing = _shoppingListBox.get(key);
    final previous = existing == null ? null : ShoppingListItem.fromMap(key, existing);
    final item = previous == null
        ? ShoppingListItem(
            productKey: key,
            productId: productId,
            name: name,
            brand: brand,
            imageUrl: imageUrl,
            quantity: quantity,
            addedAt: DateTime.now(),
          )
        : previous.copyWith(
            quantity: quantity,
            name: name,
            brand: brand,
            imageUrl: imageUrl ?? previous.imageUrl,
            checked: false, // ajouté à nouveau : de nouveau à prendre
          );
    await _shoppingListBox.put(key, item.toMap());
    return item;
  }

  /// Change la quantité d'un produit de la liste (<= 0 le retire)
  Future<void> setShoppingListQuantity(String productKey, double quantity) async {
    final existing = _shoppingListBox.get(productKey);
    if (existing == null) return;
    if (quantity <= 0) {
      await _shoppingListBox.delete(productKey);
    } else {
      await _shoppingListBox.put(
        productKey,
        ShoppingListItem.fromMap(productKey, existing).copyWith(quantity: quantity).toMap(),
      );
    }
  }

  /// Retire un produit de la liste
  Future<void> removeFromShoppingList(String productKey) async {
    await _shoppingListBox.delete(productKey);
  }

  /// Vide la liste de courses
  Future<void> clearShoppingList() async {
    await _shoppingListBox.clear();
  }

  /// Coche ou décoche un produit de la liste (v2.10.0)
  Future<void> setShoppingListChecked(String productKey, bool checked) async {
    final existing = _shoppingListBox.get(productKey);
    if (existing == null) return;
    await _shoppingListBox.put(
      productKey,
      ShoppingListItem.fromMap(productKey, existing).copyWith(checked: checked).toMap(),
    );
  }

  /// Un produit scanné en magasin se coche tout seul : `true` s'il était dans
  /// la liste et pas encore coché (v2.10.0)
  Future<bool> checkScannedProduct(String productKey) async {
    if (!_isInitialized) return false;
    final existing = _shoppingListBox.get(productKey);
    if (existing == null || ShoppingListItem.fromMap(productKey, existing).checked) return false;
    await setShoppingListChecked(productKey, true);
    return true;
  }

  /// Fin des courses : retire les produits cochés, renvoie leur nombre (v2.10.0)
  Future<int> removeCheckedFromShoppingList() async {
    final checked = getShoppingList().where((item) => item.checked).map((item) => item.productKey).toList();
    await _shoppingListBox.deleteAll(checked);
    return checked.length;
  }

  static const String _listByStoreKey = 'shopping_list_by_store';
  static const String _listHereKey = 'shopping_list_here';

  /// Ma liste affichée « Par magasin » plutôt qu'en liste simple (v2.10.0)
  bool get shoppingListByStore => _isInitialized && _settingsBox.get(_listByStoreKey)?['value'] == true;

  Future<void> setShoppingListByStore(bool byStore) => _settingsBox.put(_listByStoreKey, {'value': byStore});

  /// « Je suis chez X » : le magasin où l'on fait ses courses, valable le jour
  /// où il a été choisi (le lendemain, la liste reprend son ordre) (v2.10.0)
  String? getShoppingHere() {
    if (!_isInitialized) return null;
    final raw = _settingsBox.get(_listHereKey);
    final name = raw?['name'] as String?;
    final day = DateTime.tryParse(raw?['day'] as String? ?? '');
    if (name == null || day == null || daysAgo(day) != 0) return null;
    return name;
  }

  Future<void> setShoppingHere(String? store) async {
    if (store == null) {
      await _settingsBox.delete(_listHereKey);
    } else {
      await _settingsBox.put(_listHereKey, {'name': store, 'day': appNow().toIso8601String()});
    }
  }

  // ==========================================
  // Le ticket qui apprend (v2.11.0)
  // ==========================================

  /// Clé d'un libellé de ticket : sans accents, ponctuation ni majuscules
  static String ticketLabelKey(String rawName) => normalizeForSearch(rawName);

  /// Le produit associé à cette ligne de ticket sur un ticket précédent
  StoredTicketLabel? getTicketLabel(String rawName) {
    if (!_isInitialized) return null;
    final key = ticketLabelKey(rawName);
    if (key.isEmpty) return null;
    final raw = _ticketLabelsBox.get(key);
    return raw == null ? null : StoredTicketLabel.fromMap(raw);
  }

  /// Retient le produit (et la contenance) d'une ligne de ticket validée
  Future<void> rememberTicketLabel(StoredTicketLabel label) async {
    final key = ticketLabelKey(label.label);
    if (key.isEmpty) return;
    await _ticketLabelsBox.put(key, label.toMap());
  }

  /// Oublie une ligne de ticket (importée sans fiche)
  Future<void> forgetTicketLabel(String rawName) async {
    final key = ticketLabelKey(rawName);
    if (key.isNotEmpty) await _ticketLabelsBox.delete(key);
  }

  /// Nombre de lignes de ticket retenues
  int get ticketLabelCount => _isInitialized ? _ticketLabelsBox.length : 0;

  // ==========================================
  // Annuler une suppression (v2.12.0)
  // ==========================================

  /// Boîtes que les suppressions modifient (relevés, liste, réglages des
  /// magasins, catégories, lignes de ticket retenues)
  List<Box<Map>> get _undoableBoxes =>
      [_scansBox, _articlesBox, _shoppingListBox, _settingsBox, _categoriesBox, _ticketLabelsBox];

  /// Exécute [action] (une suppression) en notant ce qu'elle change, pour
  /// pouvoir tout remettre avec [undo]. Seules les entrées modifiées par
  /// [action] sont notées : ce qui change ensuite ailleurs n'est pas touché.
  Future<UndoableChange> undoable(Future<void> Function() action) async {
    final boxes = _undoableBoxes;
    final before = [for (final box in boxes) _copyBox(box)];
    await action();
    final entries = <(Box<Map>, dynamic, Map?)>[];
    for (var i = 0; i < boxes.length; i++) {
      final box = boxes[i];
      final old = before[i];
      for (final entry in old.entries) {
        final now = box.get(entry.key);
        if (now == null || !_sameValue(now, entry.value)) entries.add((box, entry.key, entry.value));
      }
      for (final key in box.keys) {
        if (!old.containsKey(key)) entries.add((box, key, null));
      }
    }
    return UndoableChange._(entries);
  }

  /// Remet ce que [change] avait retiré ou modifié
  Future<void> undo(UndoableChange change) async {
    for (final (box, key, value) in change._entries) {
      if (value == null) {
        await box.delete(key);
      } else {
        await box.put(key, value);
      }
    }
  }

  static Map<dynamic, Map> _copyBox(Box<Map> box) => {
        for (final key in box.keys)
          if (box.get(key) case final value?) key: _copyValue(value) as Map,
      };

  static Object? _copyValue(Object? value) => switch (value) {
        Map() => {for (final e in value.entries) e.key: _copyValue(e.value)},
        List() => [for (final v in value) _copyValue(v)],
        _ => value,
      };

  static bool _sameValue(Object? a, Object? b) {
    if (a is Map && b is Map) {
      return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _sameValue(a[k], b[k]));
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_sameValue(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}

/// Une suppression qu'on peut annuler (voir [ScanRepository.undoable])
class UndoableChange {
  final List<(Box<Map>, dynamic, Map?)> _entries;

  const UndoableChange._(this._entries);

  /// La suppression n'a rien changé
  bool get isEmpty => _entries.isEmpty;
}
