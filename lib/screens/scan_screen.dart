import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../theme.dart';
import '../models.dart';
import '../models/hive_models.dart';
import '../models/product_category.dart';
import '../analytics/analytics.dart';
import '../services/category_service.dart';
import '../utils/image_utils.dart';
import '../utils/price_format.dart';
import '../services/open_food_facts_service.dart';
import '../services/mistral_service.dart';
import '../services/scan_repository.dart';
import '../services/connectivity_service.dart';
import '../services/camera_service.dart';
import '../widgets/nav_buttons.dart';
import '../widgets/scan/product_lookup_sheet.dart';
import '../widgets/scan/scan_mode_selector.dart';
import '../widgets/scan/scan_viewfinder.dart';
import '../widgets/scan/ticket_confirmation_sheet.dart';
import '../widgets/scan/ticket_scan_zone.dart';
import 'scan_result_screen.dart';

/// Scanner plein écran, ouvert par le bouton Scanner de la barre du bas.
///
/// Code-barres : la caméra s'allume dès l'ouverture ; un code détecté ouvre le
/// Résultat du scan (comparatif, prix, magasin pré-rempli), puis la caméra
/// repart pour le produit suivant. Le magasin n'est demandé qu'au moment
/// d'enregistrer. Ticket : photo du ticket, lecture par Mistral, confirmation
/// des articles et du magasin.
class ScanScreen extends StatefulWidget {
  final ScanRepository? repository;

  /// Bouton Retour (ferme le scanner)
  final VoidCallback? onBack;

  /// Appelé après chaque enregistrement ou annulation (pour recharger l'app)
  final Future<void> Function()? onScanSaved;

  /// Mode à l'ouverture : `true` (ou `null`) code-barres, `false` ticket
  final bool? requestedBarcodeMode;

  /// Recherche Open Food Facts par code-barres (remplaçable dans les tests)
  final Future<OFFProduct?> Function(String barcode)? lookupBarcode;

  /// Recherche Open Food Facts par nom (remplaçable dans les tests)
  final Future<List<OFFProduct>> Function(String query)? searchProducts;

  /// Recherche d'équivalents Open Food Facts d'une catégorie (remplaçable dans les tests)
  final Future<List<OFFProduct>> Function(String categoryId)? searchCategory;

  const ScanScreen({
    super.key,
    this.repository,
    this.onBack,
    this.onScanSaved,
    this.requestedBarcodeMode,
    this.lookupBarcode,
    this.searchProducts,
    this.searchCategory,
  });

  @override
  State<ScanScreen> createState() => ScanScreenState();
}

class ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  bool _isBarcodeMode = true;

  /// Caméra du code-barres indisponible (message clair), `null` si elle marche
  String? _cameraError;

  /// Erreur du mode ticket (capture, compression, lecture)
  String? _errorMessage;

  // La caméra tournait avant que l'app passe en arrière-plan : la relancer au retour
  bool _resumeScanOnForeground = false;
  bool _isProcessingScan = false;
  bool _isLoadingProduct = false;

  // Magasins proposés et dernier magasin utilisé (pré-rempli à l'enregistrement)
  List<String> _knownStores = List.of(ScanRepository.defaultStores);
  String? _lastStore;

  /// Prix enregistrés depuis l'ouverture du scanner (bandeau, annulation)
  final List<ScannedItem> _saved = [];

  /// Articles enregistrés qui ont coché leur produit dans Ma liste (v2.10.0) :
  /// « Annuler le dernier » le décoche
  final Set<String> _checkedByScan = {};

  // Ticket
  XFile? _ticketImage;
  final ImagePicker _picker = ImagePicker();
  int? _originalSize;
  int? _compressedSize;
  Uint8List? _compressedImageBytes;
  bool _isCompressing = false;
  String? _compressionMessage;

  final OpenFoodFactsService _offService = OpenFoodFactsService();
  final ConnectivityService _connectivityService = ConnectivityService();
  final CameraService _cameraService = CameraService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isBarcodeMode = widget.requestedBarcodeMode ?? true;

    final repository = widget.repository;
    if (repository != null) {
      _offService.setRepository(repository);
      _connectivityService.setRepository(repository);
    }
    _connectivityService.setOffService(_offService);
    _connectivityService.onConnectivityChanged = (isOnline) {
      if (isOnline) _showPendingScansNotification();
    };
    _connectivityService.init();
    _loadStores();

    // Le tap sur le bouton Scanner suffit : la caméra s'allume tout de suite
    if (_isBarcodeMode) WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _resumeScanOnForeground = _cameraService.isScanning;
      _stopCamera();
    } else if (state == AppLifecycleState.resumed) {
      // Relancer la caméra au retour seulement si elle tournait
      if (_resumeScanOnForeground && _isBarcodeMode && !_isProcessingScan) _startCamera();
      _resumeScanOnForeground = false;
    }
  }

  /// Magasins proposés et dernier magasin utilisé (base ouverte)
  Future<void> _loadStores() async {
    final repository = widget.repository;
    if (repository == null) return;
    await repository.ready;
    if (!mounted) return;
    setState(() {
      _knownStores = repository.getAllKnownStores();
      _lastStore = repository.getSelectedStore();
    });
  }

  // ==================== CAMÉRA ====================

  Future<void> _startCamera() async {
    if (!mounted) return;
    try {
      await _cameraService.start();
      if (mounted) setState(() => _cameraError = null);
    } catch (e) {
      if (!mounted) return;
      setState(() => _cameraError = CameraService.friendlyError(e));
    }
  }

  /// Erreur signalée par l'aperçu de la caméra (refus d'accès, pas de caméra)
  void _onCameraError(String message) {
    if (mounted && _cameraError != message) setState(() => _cameraError = message);
  }

  Future<void> _stopCamera() async {
    try {
      await _cameraService.stop();
      if (mounted) setState(() {});
    } catch (_) {
      // Arrêt impossible : rien à faire
    }
  }

  Future<void> _toggleFlash() async {
    try {
      await _cameraService.toggleTorch();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _cameraError = 'Impossible d\'allumer le flash');
    }
  }

  /// Passe en mode code-barres (`true`) ou ticket (`false`)
  void _setBarcodeMode(bool barcode) {
    if (barcode == _isBarcodeMode) return;
    setState(() {
      _isBarcodeMode = barcode;
      if (barcode) _ticketImage = null;
    });
    if (barcode) {
      _startCamera();
    } else {
      _stopCamera();
    }
  }

  // ==================== CODE-BARRES ====================

  void _onDetect(List<Barcode> barcodes) {
    if (!_cameraService.isScanning || barcodes.isEmpty) return;
    final value = barcodes.first.rawValue ?? '';
    if (value.isNotEmpty) handleBarcode(value);
  }

  /// « Choisir une photo » : cherche un code-barres sur une photo de la galerie
  Future<void> _scanFromPhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      final capture = await _cameraService.controller.analyzeImage(image.path);
      final value = capture?.barcodes.firstOrNull?.rawValue ?? '';
      if (value.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('Aucun code-barres trouvé sur cette photo')));
        return;
      }
      await handleBarcode(value);
    } catch (e) {
      messenger.showSnackBar(const SnackBar(content: Text('Impossible de lire cette photo')));
    }
  }

  /// Un code-barres lu (ou tapé) : recherche du produit sur Open Food Facts,
  /// sinon dans les relevés du foyer (un produit nommé à un scan précédent),
  /// puis Résultat du scan
  @visibleForTesting
  Future<void> handleBarcode(String value) => _runScan(() async {
        OFFProduct? product;
        try {
          product = await (widget.lookupBarcode ?? _offService.lookupBarcode)(value);
        } catch (e) {
          debugPrint('Recherche Open Food Facts impossible : $e');
        }
        if (product == null) {
          final known = knownProductFor(await _allSessions(), 'bc_${value.trim()}');
          if (known != null && known.isNamed) product = _productFromKnown(known);
        }
        return (barcode: value.trim(), product: product, name: null);
      });

  /// « Taper ou chercher » : code-barres tapé, produit du foyer, fiche Open
  /// Food Facts ou nouveau produit, puis Résultat du scan comme après un scan
  Future<void> _openLookup() async {
    if (_isProcessingScan) return;
    // Pas de scan derrière la feuille pendant qu'on tape
    await _stopCamera();
    final sessions = await _allSessions();
    if (!mounted) return;
    final choice = await showProductLookupSheet(
      context,
      known: knownProducts(sessions),
      searchOff: widget.searchProducts ?? _offService.searchProducts,
    );
    if (!mounted) return;
    switch (choice) {
      case null:
        if (_isBarcodeMode) await _startCamera();
      case LookupBarcode(:final barcode):
        await handleBarcode(barcode);
      case LookupKnownProduct(:final product):
        // Avec un code-barres : comme un scan (fiche Open Food Facts à jour)
        if (product.barcode case final barcode?) {
          await handleBarcode(barcode);
        } else {
          await _runScan(() async => (barcode: '', product: _productFromKnown(product), name: null));
        }
      case LookupOffProduct(:final product):
        await _runScan(() async => (barcode: product.barcode.trim(), product: product, name: null));
      case LookupNewProduct(:final name):
        await _runScan(() async => (barcode: '', product: null, name: name));
    }
  }

  /// Trouve le produit ([resolve]), ouvre le Résultat du scan, enregistre le
  /// prix s'il a été saisi, puis relance la caméra pour le produit suivant
  Future<void> _runScan(Future<({String barcode, OFFProduct? product, String? name})> Function() resolve) async {
    if (_isProcessingScan) return;
    _isProcessingScan = true;
    await _stopCamera();
    if (mounted) setState(() => _isLoadingProduct = true);

    final target = await resolve();
    final barcode = target.barcode;
    final product = target.product;
    final sessions = await _allSessions();
    final key = barcode.isNotEmpty
        ? 'bc_$barcode'
        : product == null
            ? null
            : productKeyFor(name: product.name, brand: product.brand);
    final knownPrices = key == null ? null : ProductStorePrices.forProduct(sessions, key);
    final scanContext = await _resolveScanContext(barcode, product, sessions);
    if (!mounted) return;
    setState(() => _isLoadingProduct = false);

    final action = await Navigator.of(context).push<ScanResultAction>(MaterialPageRoute(
      builder: (_) => ScanResultScreen(
        barcode: barcode,
        product: product,
        initialName: target.name,
        searchProducts: widget.searchProducts ?? _offService.searchProducts,
        knownPrices: knownPrices,
        initialStore: _lastStore,
        knownStores: _knownStores,
        advise: scanContext.advise,
        healthierEquivalents: scanContext.equivalents,
        loadHealthierEquivalents: scanContext.loadEquivalents,
        shoppingListQuantity: widget.repository?.shoppingListQuantity,
        onAddEquivalentToList: (equivalent, quantity) async {
          final repository = widget.repository;
          if (repository == null) return;
          await repository.addToShoppingList(
            productId: equivalent.productId,
            name: equivalent.name,
            brand: equivalent.brand,
            imageUrl: equivalent.imageUrl,
            barcode: equivalent.barcode,
            quantity: quantity,
          );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('« ${equivalent.name} » dans ta liste (×${quantity.toInt() == quantity ? quantity.toInt() : quantity})'),
            duration: const Duration(seconds: 2),
          ));
          await widget.onScanSaved?.call();
        },
        onAddToList: (quantity, named) async {
          final repository = widget.repository;
          if (repository == null) return;
          final name = named?.name ?? knownPrices?.name ?? 'Produit inconnu';
          await repository.addToShoppingList(
            productId: barcode.isNotEmpty ? barcode : name,
            name: name,
            brand: _brandOf(named),
            imageUrl: named?.imageUrl,
            barcode: barcode.isEmpty ? null : barcode,
            quantity: quantity,
          );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('« $name » dans ta liste (×${quantity.toInt() == quantity ? quantity.toInt() : quantity})'),
            duration: const Duration(seconds: 2),
          ));
          // Recharge MainScreen : la liste est relue à la reconstruction
          await widget.onScanSaved?.call();
        },
      ),
    ));
    if (action is ScanSaved) await _saveBarcodeScan(barcode, action.product ?? product, action.price, action.store);

    if (!mounted) return;
    setState(() => _isProcessingScan = false);
    // Produit suivant : la caméra repart tout de suite
    if (_isBarcodeMode) await _startCamera();
  }

  /// Toutes les sessions enregistrées (vide sans dépôt ou en cas d'erreur)
  Future<List<ScanSession>> _allSessions() async {
    final repository = widget.repository;
    if (repository == null) return const [];
    try {
      return await repository.getAllScans();
    } catch (e) {
      debugPrint('Relevés indisponibles : $e');
      return const [];
    }
  }

  /// Fiche d'un produit à partir des relevés du foyer (nom, marque,
  /// contenance, photo et Nutri-Score du dernier relevé)
  static OFFProduct _productFromKnown(KnownProduct known) => OFFProduct(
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

  /// Marque à enregistrer : `null` quand il n'y en a pas
  static String? _brandOf(OFFProduct? product) {
    final brand = product?.brand.trim();
    return brand == null || brand.isEmpty ? null : brand;
  }

  CategoryService? _categoryServiceInstance;
  CategoryService get _categoryService => _categoryServiceInstance ??= CategoryService(widget.repository!);

  /// Conseil d'achat et équivalents mieux notés du Résultat du scan.
  /// Enregistre au passage la catégorie Open Food Facts du produit.
  Future<({
    PriceAdvice Function(String store, double? price)? advise,
    List<HealthierEquivalent> equivalents,
    Future<List<HealthierEquivalent>> Function()? loadEquivalents,
  })> _resolveScanContext(String barcode, OFFProduct? product, List<ScanSession> sessions) async {
    final repository = widget.repository;
    if (repository == null) {
      return (advise: null, equivalents: const <HealthierEquivalent>[], loadEquivalents: null);
    }
    try {
      final key = productKeyFor(barcode: barcode, name: product?.name ?? barcode, brand: product?.brand);
      ProductCategory? category;
      if (product != null && barcode.trim().isNotEmpty) {
        try {
          category = await _categoryService.applyFromProduct(barcode, product).timeout(const Duration(seconds: 3));
        } catch (_) {
          // Taxonomie lente ou hors-ligne : catégorie déjà connue, sinon aucune
        }
      }
      category ??= repository.getProductCategory(key);
      if (category == null && product?.categoryId != null) {
        category = ProductCategory(id: product!.categoryId!, label: humanizeCategoryId(product.categoryId!));
      }
      final categories = repository.getAllProductCategories();

      PriceAdvice advise(String store, double? price) => PriceAdvice.calculate(
            sessions: sessions,
            categories: categories,
            productKey: key,
            store: store,
            price: price,
            quantity: product?.quantity,
            unit: product?.unit,
            category: category,
          );

      var equivalents = const <HealthierEquivalent>[];
      Future<List<HealthierEquivalent>> Function()? loadEquivalents;

      final nutriscore = product?.nutriscore;
      if (isPoorNutriscore(nutriscore) && category != null) {
        final resolvedCategory = category;
        final group = CategoryGroup.forCategory(resolvedCategory.id, sessions, {
          ...categories,
          key: resolvedCategory,
        });
        final scannedKeys = ProductObservation.fromSessions(sessions).map((o) => o.key).toSet();
        final household = HealthierEquivalents.select(
          productKey: key,
          nutriscore: nutriscore,
          categoryGroup: group,
          scannedProductKeys: scannedKeys,
        );
        equivalents = household;

        final needsOff = !resolvedCategory.id.startsWith('perso:') &&
            household.length < HealthierEquivalents.defaultMaxCount;
        if (needsOff) {
          final cached = widget.searchCategory == null
              ? _offService.cachedCategoryProducts(resolvedCategory.id)
              : null;
          if (cached != null) {
            equivalents = HealthierEquivalents.select(
              productKey: key,
              nutriscore: nutriscore,
              categoryGroup: group,
              offCandidates: [for (final p in cached) p.toEquivalentCandidate()],
              scannedProductKeys: scannedKeys,
            );
          } else {
            loadEquivalents = () async {
              final off = await (widget.searchCategory ?? _offService.searchByCategory)(resolvedCategory.id);
              return HealthierEquivalents.select(
                productKey: key,
                nutriscore: nutriscore,
                categoryGroup: group,
                offCandidates: [for (final p in off) p.toEquivalentCandidate()],
                scannedProductKeys: scannedKeys,
              );
            };
          }
        }
      }

      return (advise: advise, equivalents: equivalents, loadEquivalents: loadEquivalents);
    } catch (e) {
      debugPrint('Conseil d\'achat indisponible : $e');
      return (advise: null, equivalents: const <HealthierEquivalent>[], loadEquivalents: null);
    }
  }

  /// Enregistre le prix saisi dans le Résultat du scan (sa propre session).
  /// [product] est la fiche, ou le nom et la contenance saisis ; un produit
  /// sans code-barres prend celui de la fiche choisie, s'il y en a un.
  Future<void> _saveBarcodeScan(String barcode, OFFProduct? product, double price, String store) async {
    final now = DateTime.now();
    if (barcode.isEmpty) barcode = product?.barcode.trim() ?? '';
    final item = ScannedItem(
      id: now.millisecondsSinceEpoch.toString(),
      name: product?.name ?? placeholderProductName(barcode),
      brand: product == null ? 'Marque inconnue' : _brandOf(product),
      price: price,
      quantity: product?.quantity,
      unit: product?.unit,
      scanDate: now,
      barcode: barcode.isEmpty ? null : barcode,
      imageUrl: product?.imageUrl ?? 'https://via.placeholder.com/150x150/CCCCCC/000000?text=📦',
      storeName: store,
      nutriscore: product?.nutriscore,
      categories: product?.categories,
    );
    final repository = widget.repository;
    if (repository != null) {
      await repository.saveScan(ScanSession(
        id: item.id,
        items: [item],
        date: now,
        endDate: now,
        storeName: store,
        type: 'barcode',
      ));
      await _rememberStore(store);
      // Ma liste en magasin : un produit scanné se coche tout seul (dit dans
      // le bandeau, pour ne pas cacher « Annuler le dernier »)
      if (await repository.checkScannedProduct(productKeyOf(item))) _checkedByScan.add(item.id);
      await widget.onScanSaved?.call();
    }
    if (mounted) setState(() => _saved.add(item));
  }

  /// Le magasin choisi devient le magasin pré-rempli ; un nouveau magasin
  /// rejoint la liste proposée
  Future<void> _rememberStore(String store) async {
    final repository = widget.repository;
    _lastStore = store;
    if (repository == null) return;
    await repository.saveSelectedStore(store);
    if (!_knownStores.any((s) => s.toLowerCase() == store.toLowerCase())) {
      await repository.addCustomStore(store);
      _knownStores = repository.getAllKnownStores();
    }
  }

  /// Bandeau : retire le dernier prix enregistré
  Future<void> _undoLast() async {
    if (_saved.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final item = _saved.removeLast();
    setState(() {});
    await widget.repository?.deleteArticle(item.id);
    if (_checkedByScan.remove(item.id)) {
      await widget.repository?.setShoppingListChecked(productKeyOf(item), false);
    }
    await widget.onScanSaved?.call();
    messenger.showSnackBar(SnackBar(
      content: Text('« ${item.name} » retiré (${formatEuros(item.price)})'),
      duration: const Duration(seconds: 2),
    ));
  }

  // ==================== TICKET ====================

  void _resetTicket() {
    setState(() {
      _ticketImage = null;
      _originalSize = null;
      _compressedSize = null;
      _compressedImageBytes = null;
      _compressionMessage = null;
    });
  }

  Future<void> _captureTicket(ImageSource source) async {
    try {
      final XFile? image = await _picker.pickImage(source: source, imageQuality: 100);
      if (image != null) {
        setState(() {
          _ticketImage = image;
          _originalSize = null;
          _compressedSize = null;
          _compressedImageBytes = null;
          _errorMessage = null;
          _compressionMessage = null;
        });
      }
    } catch (e) {
      setState(() => _errorMessage = 'Erreur lors de la capture : $e');
    }
  }

  Future<void> _compressTicketImage() async {
    if (_ticketImage == null || _isCompressing) return;
    setState(() {
      _isCompressing = true;
      _errorMessage = null;
      _compressionMessage = null;
    });

    try {
      final result = await prepareImageForMistral(_ticketImage!);
      if (!result.success) {
        throw Exception(result.error ?? 'Erreur inconnue lors de la préparation de l\'image');
      }
      final compressedBytes = base64Decode(result.base64!);
      setState(() {
        _originalSize = result.originalSize;
        _compressedSize = result.compressedSize;
        _compressedImageBytes = Uint8List.fromList(compressedBytes);
        _compressionMessage = getCompressionMessage(result);
        _isCompressing = false;
      });
      if (result.reductionPercent != null && result.reductionPercent! < 60) {
        debugPrint('⚠️ [ScanScreen] Réduction insuffisante : ${result.reductionPercent!.toStringAsFixed(1)}%');
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Erreur lors de la compression : $e';
        _isCompressing = false;
        _compressionMessage = null;
      });
    }
  }

  /// Stocke un ticket pour traitement hors-ligne, avec le dernier magasin
  /// utilisé (l'extraction Mistral a déjà été persistée sous [scanId])
  Future<void> _storeForOfflineProcessing(String scanId, String rawMistralJson) async {
    if (widget.repository == null || _compressedImageBytes == null) return;
    await _connectivityService.storeForOfflineProcessing(
      scanId: scanId,
      imageBase64: base64Encode(_compressedImageBytes!),
      rawMistralJson: rawMistralJson,
      isMistralExtracted: true,
      storeName: _lastStore,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        backgroundColor: AppTheme.textMuted,
        content: Text(
          'Pas de connexion Internet. Le ticket sera traité dès que le réseau sera de retour.',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        duration: Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  /// Notification quand des tickets en attente sont traités au retour du réseau
  void _showPendingScansNotification() {
    if (_connectivityService.pendingScanCount == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: AppTheme.secondary,
        content: Text(
          '${_connectivityService.pendingScanCount} ticket(s) en attente en cours de traitement…',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ));
    });
  }

  Future<void> _processTicketImage() async {
    if (_compressedImageBytes == null || _isLoadingProduct) return;
    setState(() {
      _isLoadingProduct = true;
      _errorMessage = null;
    });

    try {
      final extractionResult = await MistralService().extractArticles(_compressedImageBytes!);

      // 4b — JSON brut persisté avant le matching OFF (rejouable sans recréditer Mistral)
      String? scanId;
      if (widget.repository != null) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        scanId = 'ticket_$timestamp';
        await widget.repository!.saveMistralExtraction(StoredMistralExtraction(
          id: 'mistral_$timestamp',
          scanId: scanId,
          rawJson: extractionResult.rawJson,
          extractedAt: DateTime.now(),
          imageBase64: _compressionMessage != null ? base64Encode(_compressedImageBytes!) : null,
        ));
      }

      // 5c — Pas de réseau : ticket mis en attente une seule fois, rejoué au retour du réseau
      final connectivity = await Connectivity().checkConnectivity();
      if (!connectivity.any((result) => result != ConnectivityResult.none)) {
        await _storeForOfflineProcessing(
          scanId ?? 'ticket_${DateTime.now().millisecondsSinceEpoch}',
          extractionResult.rawJson,
        );
        if (mounted) {
          setState(() => _isLoadingProduct = false);
          _resetTicket();
        }
        return;
      }

      // Rapprochement Open Food Facts de chaque article (nom complet, puis nettoyé)
      final confirmationItems = <ExtractedTicketItem>[];
      for (final article in extractionResult.articles) {
        var candidates = <OFFProduct>[];
        try {
          candidates = await _offService.searchByNameWithTwoPasses(article.name);
        } catch (e) {
          debugPrint('⚠️ [ScanScreen] Erreur matching OFF pour ${article.name}: $e');
        }
        confirmationItems.add(ExtractedTicketItem(
          rawName: article.name,
          price: article.price,
          quantity: article.quantity,
          matchedProduct: candidates.isNotEmpty ? candidates.first : null,
          candidates: candidates,
          isSelected: true,
        ));
      }

      if (!mounted) return;
      setState(() => _isLoadingProduct = false);

      // Confirmation des articles et du magasin (pré-rempli avec le dernier utilisé)
      final imported = await showModalBottomSheet<List<ScannedItem>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => TicketConfirmationSheet(
          items: confirmationItems,
          initialStore: _lastStore,
          knownStores: _knownStores,
          offService: _offService,
        ),
      );
      if (imported == null || imported.isEmpty) return;

      final store = imported.first.storeName;
      if (widget.repository != null) {
        try {
          await widget.repository!.saveScan(ScanSession(
            id: scanId ?? 'ticket_${DateTime.now().millisecondsSinceEpoch}',
            items: List<ScannedItem>.from(imported),
            date: DateTime.now(),
            endDate: DateTime.now(),
            storeName: store,
            type: 'ticket',
          ));
          if (store != null) await _rememberStore(store);
          await widget.onScanSaved?.call();
        } catch (e) {
          debugPrint('⚠️ [4c] Erreur persistance session ticket: $e');
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: AppTheme.secondary,
        content: Text(
          'Ticket enregistré : ${imported.length} articles',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ));
      _resetTicket();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingProduct = false;
          _errorMessage = 'Erreur lors du traitement du ticket : $e';
        });
      }
    }
  }

  // ==================== AFFICHAGE ====================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _isBarcodeMode ? Colors.black : AppTheme.backgroundDark,
      body: _isBarcodeMode ? _buildBarcodeMode(context) : _buildTicketMode(),
    );
  }

  /// En haut : Retour, bascule Code-barres / Ticket, flash
  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          AppBackButton(onPressed: widget.onBack),
          const Spacer(),
          ScanModeSelector(isBarcodeMode: _isBarcodeMode, onChanged: _setBarcodeMode),
          const Spacer(),
          SizedBox(
            width: 48,
            child: _isBarcodeMode && _cameraService.isInitialized && _cameraError == null
                ? IconButton(
                    key: const ValueKey('scan_flash'),
                    tooltip: 'Flash',
                    onPressed: _toggleFlash,
                    icon: Icon(
                      _cameraService.isTorchEnabled ? Icons.flash_on : Icons.flash_off,
                      color: _cameraService.isTorchEnabled ? AppTheme.warning : Colors.white,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildBarcodeMode(BuildContext context) {
    return Stack(
      children: [
        // Caméra (ou message si elle n'est pas disponible)
        Positioned.fill(
          child: _cameraService.buildCameraPreview(onDetect: _onDetect, context: context, onError: _onCameraError),
        ),
        // Pas de viseur sur un écran noir : une icône, et le message en bas
        if (_cameraError == null)
          Positioned.fill(child: ScanViewfinder(active: _cameraService.isScanning))
        else
          const Center(child: Icon(Icons.videocam_off_outlined, size: 72, color: AppTheme.textMuted)),

        SafeArea(
          child: Column(
            children: [
              _topBar(),
              const Spacer(),
              // En bas, sous le pouce : consigne, photo, prix enregistrés
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _HintCard(
                      text: _cameraError ?? 'Vise le code-barres du produit',
                      isError: _cameraError != null,
                      onRetry: _cameraError != null ? _startCamera : null,
                    ),
                    const SizedBox(height: 10),
                    // Le code ne passe pas : le taper, chercher le produit, ou une photo
                    Row(
                      children: [
                        Expanded(
                          child: _ScanOptionButton(
                            key: const ValueKey('scan_type_or_search'),
                            icon: Icons.keyboard_alt_outlined,
                            label: 'Taper ou chercher',
                            highlighted: true,
                            onPressed: _isProcessingScan ? null : _openLookup,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ScanOptionButton(
                            key: const ValueKey('scan_from_photo'),
                            icon: Icons.photo_library_outlined,
                            label: 'Choisir une photo',
                            onPressed: _isProcessingScan ? null : _scanFromPhoto,
                          ),
                        ),
                      ],
                    ),
                    if (_saved.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _SessionBanner(
                        count: _saved.length,
                        onUndo: _undoLast,
                        lastCheckedInList: _checkedByScan.contains(_saved.last.id),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Recherche du produit
        if (_isLoadingProduct)
          Positioned.fill(
            child: Container(
              key: const ValueKey('scan_loading'),
              color: Colors.black.withValues(alpha: 0.75),
              alignment: Alignment.center,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 3.5),
                  SizedBox(height: 20),
                  Text(
                    'Recherche du produit…',
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTicketMode() {
    return SafeArea(
      child: Column(
        children: [
          _topBar(),
          const SizedBox(height: 8),
          Expanded(
            child: TicketScanZone(
              ticketImage: _ticketImage,
              originalSize: _originalSize,
              compressedSize: _compressedSize,
              compressedImageBytes: _compressedImageBytes,
              compressionMessage: _compressionMessage,
              isCompressing: _isCompressing,
              isProcessing: _isLoadingProduct,
              errorMessage: _errorMessage,
              onCapture: _captureTicket,
              onCompress: _compressTicketImage,
              onAnalyse: _processTicketImage,
              onReset: _resetTicket,
            ),
          ),
        ],
      ),
    );
  }
}

/// Consigne du scanner (ou erreur caméra, avec Réessayer)
class _HintCard extends StatelessWidget {
  final String text;
  final bool isError;
  final VoidCallback? onRetry;

  const _HintCard({required this.text, this.isError = false, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppTheme.error : AppTheme.accent;
    return Container(
      key: const ValueKey('scan_hint'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(isError ? Icons.videocam_off_outlined : Icons.center_focus_strong, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Réessayer')),
        ],
      ),
    );
  }
}

/// Bouton du bas du scanner (« Taper ou chercher », « Choisir une photo »)
class _ScanOptionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback? onPressed;

  const _ScanOptionButton({
    super.key,
    required this.icon,
    required this.label,
    this.highlighted = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? AppTheme.accent : Colors.white;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: Colors.black.withValues(alpha: 0.55),
        side: BorderSide(color: color.withValues(alpha: highlighted ? 0.7 : 0.25)),
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// « 3 prix enregistrés · Annuler le dernier »
class _SessionBanner extends StatelessWidget {
  final int count;
  final VoidCallback onUndo;

  /// Le dernier produit enregistré s'est coché dans Ma liste (v2.10.0)
  final bool lastCheckedInList;

  const _SessionBanner({required this.count, required this.onUndo, this.lastCheckedInList = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('scan_session_banner'),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppTheme.success.withValues(alpha: 0.35), AppTheme.success.withValues(alpha: 0.15)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.success.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: AppTheme.success, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count prix enregistré${count > 1 ? 's' : ''}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                if (lastCheckedInList)
                  const Text(
                    'coché dans ta liste',
                    key: ValueKey('scan_checked_in_list'),
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('scan_undo_last'),
            onPressed: onUndo,
            child: const Text('Annuler le dernier'),
          ),
        ],
      ),
    );
  }
}
