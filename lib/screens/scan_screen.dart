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

  const ScanScreen({
    super.key,
    this.repository,
    this.onBack,
    this.onScanSaved,
    this.requestedBarcodeMode,
    this.lookupBarcode,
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

  /// Un code-barres lu : recherche du produit, puis Résultat du scan. Au
  /// retour, enregistre le prix s'il a été saisi et relance la caméra.
  @visibleForTesting
  Future<void> handleBarcode(String value) async {
    if (_isProcessingScan) return;
    _isProcessingScan = true;
    await _stopCamera();
    if (mounted) setState(() => _isLoadingProduct = true);

    OFFProduct? product;
    try {
      product = await (widget.lookupBarcode ?? _offService.lookupBarcode)(value);
    } catch (e) {
      debugPrint('Recherche Open Food Facts impossible : $e');
    }
    final knownPrices = await _knownPrices(value);
    final advise = await _buildAdvisor(value, product);
    if (!mounted) return;
    setState(() => _isLoadingProduct = false);

    final action = await Navigator.of(context).push<ScanResultAction>(MaterialPageRoute(
      builder: (_) => ScanResultScreen(
        barcode: value,
        product: product,
        knownPrices: knownPrices,
        initialStore: _lastStore,
        knownStores: _knownStores,
        advise: advise,
        onAddToList: (quantity) async {
          final repository = widget.repository;
          if (repository == null) return;
          final name = product?.name ?? knownPrices?.name ?? 'Produit inconnu';
          await repository.addToShoppingList(
            productId: value,
            name: name,
            brand: product?.brand,
            imageUrl: product?.imageUrl,
            barcode: value,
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
    if (action is ScanSaved) await _saveBarcodeScan(value, product, action.price, action.store);

    if (!mounted) return;
    setState(() => _isProcessingScan = false);
    // Produit suivant : la caméra repart tout de suite
    if (_isBarcodeMode) await _startCamera();
  }

  /// Derniers prix du produit [barcode] dans chaque magasin, `null` s'il n'a
  /// jamais été relevé
  Future<ProductStorePrices?> _knownPrices(String barcode) async {
    final repository = widget.repository;
    if (repository == null || barcode.trim().isEmpty) return null;
    try {
      final sessions = await repository.getAllScans();
      return ProductStorePrices.forProduct(sessions, 'bc_${barcode.trim()}');
    } catch (e) {
      debugPrint('Prix connus indisponibles : $e');
      return null;
    }
  }

  CategoryService? _categoryServiceInstance;
  CategoryService get _categoryService => _categoryServiceInstance ??= CategoryService(widget.repository!);

  /// Conseil d'achat du Résultat du scan (équivalent moins cher de la
  /// catégorie) pour le magasin et le prix saisis. Enregistre au passage la
  /// catégorie Open Food Facts du produit. `null` sans dépôt.
  Future<PriceAdvice Function(String store, double? price)?> _buildAdvisor(String barcode, OFFProduct? product) async {
    final repository = widget.repository;
    if (repository == null) return null;
    try {
      ProductCategory? category;
      if (product != null) {
        try {
          category = await _categoryService.applyFromProduct(barcode, product).timeout(const Duration(seconds: 3));
        } catch (_) {
          // Taxonomie lente ou hors-ligne : catégorie déjà connue, sinon aucune
        }
      }
      category ??= repository.getProductCategory('bc_${barcode.trim()}');
      final sessions = await repository.getAllScans();
      final categories = repository.getAllProductCategories();
      final key = productKeyFor(barcode: barcode, name: product?.name ?? barcode, brand: product?.brand);
      return (store, price) => PriceAdvice.calculate(
            sessions: sessions,
            categories: categories,
            productKey: key,
            store: store,
            price: price,
            quantity: product?.quantity,
            unit: product?.unit,
            category: category,
          );
    } catch (e) {
      debugPrint('Conseil d\'achat indisponible : $e');
      return null;
    }
  }

  /// Enregistre le prix saisi dans le Résultat du scan (sa propre session)
  Future<void> _saveBarcodeScan(String barcode, OFFProduct? product, double price, String store) async {
    final now = DateTime.now();
    final item = ScannedItem(
      id: now.millisecondsSinceEpoch.toString(),
      name: product?.name ?? 'Produit scanné ($barcode)',
      brand: product?.brand ?? 'Marque inconnue',
      price: price,
      quantity: product?.quantity,
      unit: product?.unit,
      scanDate: now,
      barcode: barcode,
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
                    OutlinedButton.icon(
                      key: const ValueKey('scan_from_photo'),
                      onPressed: _isProcessingScan ? null : _scanFromPhoto,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choisir une photo'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.black.withValues(alpha: 0.45),
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                    if (_saved.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _SessionBanner(count: _saved.length, onUndo: _undoLast),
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

/// « 3 prix enregistrés · Annuler le dernier »
class _SessionBanner extends StatelessWidget {
  final int count;
  final VoidCallback onUndo;

  const _SessionBanner({required this.count, required this.onUndo});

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
            child: Text(
              '$count prix enregistré${count > 1 ? 's' : ''}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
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
