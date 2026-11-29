// Onglet Ma liste (v2.5.0) : la vraie liste de courses avec sa synthèse
// (meilleur magasin unique, panier panaché). Liste vide : le panier habituel,
// comme avant.
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../models.dart';
import '../services/scan_repository.dart';
import '../theme.dart';
import '../widgets/dashboard/empty_dashboard_state.dart';
import '../widgets/dashboard/stores_tab.dart';
import '../widgets/magic_title.dart';
import '../widgets/my_list/shopping_list_view.dart';
import 'home_screen.dart' show ProductTap;

class MyListScreen extends StatelessWidget {
  final List<ScanSession> sessions;
  final ProductTap onProductTap;
  final ScanRepository repository;

  /// Appelé après une modification de la liste (pour recharger l'app)
  final Future<void> Function()? onListChanged;

  static const int _storesTab = 2;

  const MyListScreen({
    super.key,
    required this.sessions,
    required this.onProductTap,
    required this.repository,
    this.onListChanged,
  });

  @override
  Widget build(BuildContext context) {
    final list = repository.getShoppingList();
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(title: const NeonTitle(text: 'MA LISTE', fontSize: 20)),
      body: list.isEmpty
          ? _BasketBody(sessions: sessions, onProductTap: onProductTap)
          : ShoppingListView(
              sessions: sessions,
              repository: repository,
              onProductTap: (id, name) => onProductTap(id, name, initialTabIndex: _storesTab),
              onChanged: onListChanged,
            ),
    );
  }
}

/// Liste vide : le panier habituel (où faire ses courses), comme avant v2.5.0
class _BasketBody extends StatelessWidget {
  final List<ScanSession> sessions;
  final ProductTap onProductTap;

  const _BasketBody({required this.sessions, required this.onProductTap});

  @override
  Widget build(BuildContext context) {
    final stats = sessions.isEmpty ? null : DashboardStats.fromSessions(sessions);
    return stats == null
        ? const EmptyDashboardState()
        : StoresTab(
            basket: stats.shoppingBasket,
            cheapestByStore: stats.cheapestByStore,
            onProductTap: (id, name) => onProductTap(id, name, initialTabIndex: 2),
          );
  }
}
