# CLAUDE.md — Règles et architecture de prix_vif (pour tous les assistants IA)

Ce fichier est **le seul fichier d'instructions** du dépôt. Ses règles sont **obligatoires** pour toute session de travail, quel que soit l'assistant :

| Assistant | Comment il lit ce fichier |
|---|---|
| Claude (Claude Code) | directement, `CLAUDE.md` |
| Mistral Vibe | `AGENTS.md`, un lien symbolique vers `CLAUDE.md` |
| Gemini (Gemini CLI) | `.gemini/settings.json` (`"context": {"fileName": "CLAUDE.md"}`) |

On ne modifie que `CLAUDE.md`. Ne jamais remplacer `AGENTS.md` par une copie, ni recréer un `AGENT.MD` ou un `GEMINI.md` séparé.

---

## 🎯 Règle 0 — Objectifs de l'app et ergonomie (à relire avant de toucher à un écran)

Décidés par le propriétaire de l'app le 2026-11-23. Toute modification d'interface doit servir ces objectifs et respecter ces règles.

### À quoi sert Prix Vif

1. **Savoir où acheter moins cher** : pour chaque produit, le magasin le moins cher et celui à éviter.
2. **Vérifier un prix en rayon** : produit en main, savoir tout de suite si le prix est bon ici ou s'il est moins cher ailleurs.
3. **Suivre les hausses de prix** : ce qui augmente ou baisse pour un même produit dans un même magasin.
4. **Bien choisir ses produits** : Nutri-Score, équivalent moins cher au kg / L dans la même catégorie.

Hors objectif : le suivi des dépenses ou du budget (onglet retiré en v1.17.0).

### Situation prioritaire : en magasin, produit en main

C'est là que l'app doit être la plus simple. Les autres usages (enregistrer un ticket après les courses, préparer ses courses, analyser les prix) passent après et ne doivent jamais rallonger ce parcours.

### Utilisateurs : le foyer

Quelques proches, pas forcément à l'aise avec la technique. L'app doit se comprendre sans explication.

### Règles d'ergonomie non négociables

1. **Le moins de taps possible.** Depuis l'ouverture de l'app, l'action principale (scanner un produit en rayon et voir où il est moins cher) se fait en 1 ou 2 taps. Une modification qui ajoute un écran, un tap ou un choix obligatoire sur ce parcours ne se fait pas.
2. **Utilisable à une main.** Les actions importantes sont en bas de l'écran (sous le pouce), avec de gros boutons et le moins de saisie au clavier possible. Une action importante ne doit pas être seulement dans le menu ⋮ ou derrière une petite icône en haut de l'écran.

### Avant d'ajouter ou de modifier un écran, un bouton ou un menu

- [ ] À quel objectif ci-dessus sert-il ? Si aucun : ne pas l'ajouter.
- [ ] Combien de taps sur le parcours « en magasin, produit en main », avant et après ? Le nombre ne doit pas augmenter.
- [ ] La fonction existe-t-elle déjà ailleurs dans l'app ? Si oui, améliorer cet endroit plutôt qu'ajouter un nouveau chemin.
- [ ] Le bouton est-il atteignable au pouce, téléphone tenu d'une main ?
- [ ] Un proche peu à l'aise avec la technique comprend-il l'écran sans explication ?
- [ ] En cas de doute sur l'ergonomie : proposer et demander avant de coder.

---

## 📌 Règle 1 — Versionner le README.md à chaque étape

**À chaque étape de travail terminée** (nouvelle fonctionnalité, correction de bug, refactor, changement de dépendance, etc.), le fichier `README.md` doit être mis à jour **et versionné**, en expliquant explicitement ce qui a changé à cette étape.

### Comment faire

1. **Créer la section `## 📋 Historique des versions` en haut du `README.md`** (juste après le titre et les badges) si elle n'existe pas encore. Cette section contient la liste des versions, **la plus récente en premier**. Ne jamais supprimer les entrées précédentes.

2. **Ajouter une entrée pour l'étape** dans cette section, au format exact :

   ```markdown
   ### vX.Y.Z — AAAA-MM-JJ — <titre court de l'étape>

   - **Ajouté** : ce qui a été ajouté
   - **Modifié** : ce qui a été changé
   - **Corrigé** : ce qui a été réparé
   - **Supprimé** : ce qui a été retiré (si applicable)
   ```

   N'utiliser que les catégories pertinentes (laisser tomber celles qui ne s'appliquent pas).

3. **Incrémenter la version sémantique** (SemVer `X.Y.Z`) selon la nature de l'étape :

   | Incrément | Quand l'utiliser | Exemple |
   |-----------|------------------|---------|
   | `MAJOR` (X.0.0) | Changement incompatible, grosse refonte de l'architecture | refonte complète du stockage |
   | `MINOR` (x.Y.0) | Nouvelle fonctionnalité rétrocompatible | nouvel onglet statistiques |
   | `PATCH` (x.y.Z) | Correction de bug, petit ajustement | fix du crash au lancement |

4. **Mettre à jour le pied de page du README** : la ligne `*Dernière mise à jour : ...*` doit refléter la date de l'étape, et la ligne `*Statut : ...*` doit résumer l'état courant.

5. **Synchroniser le contenu du README** : si l'étape a ajouté/modifié une fonctionnalité, mettre à jour les sections concernées (fonctionnalités, utilisation, structure, dépendances...) pour rester cohérent avec le code.

6. **Versionner = commiter** : la mise à jour du README fait partie de l'étape. Le commit git de l'étape doit inclure le `README.md` modifié (ne jamais livrer du code sans son entrée de changelog).

7. **Aligner la version de l'app** : la ligne `version:` de `pubspec.yaml` doit porter la même version `X.Y.Z` que la dernière entrée de l'historique (ex. `version: 1.5.2+1` pour `v1.5.2`). Le numéro de build après `+` n'est incrémenté que pour une publication sur les stores.

### Checklist avant chaque commit

- [ ] Changement d'interface : objectifs et règles d'ergonomie de la Règle 0 respectés
- [ ] Nouvelle entrée `### vX.Y.Z — AAAA-MM-JJ — <titre>` en tête de `## 📋 Historique des versions`
- [ ] Pied de page `*Dernière mise à jour : ...*` et `*Statut : ...*` à jour
- [ ] Sections du README concernées (fonctionnalités, utilisation, structure, dépendances) synchronisées avec le code
- [ ] `version:` de `pubspec.yaml` = version de la dernière entrée
- [ ] Section « Architecture technique » de ce fichier mise à jour si l'architecture a changé (Règle 2)
- [ ] Commit sur une branche au préfixe de l'assistant (Règle 3)

### Exemple d'entrée

```markdown
## 📋 Historique des versions

### v1.2.1 — 2026-07-18 — Fix crash dashboard au lancement

- **Corrigé** : crash de formatage locale (`intl`) dans `dashboard_screen.dart` au chargement des statistiques
- **Corrigé** : `setState` appelé dans `initState` lors de la construction des pages du `IndexedStack`
- **Modifié** : construction dynamique des pages dans `build()` avec clés explicites

### v1.2.0 — 2026-07-10 — Ajout du mode hors-ligne

- **Ajouté** : stockage des scans en attente quand pas de réseau (`PendingOfflineScan`)
- **Ajouté** : traitement automatique des scans en attente au retour de la connectivité
- **Modifié** : `connectivity_service.dart` notifie désormais l'UI des scans en attente
```

### Pourquoi cette règle

Le README est la vitrine du projet : toute personne qui clone le dépôt doit comprendre en 30 secondes ce que fait l'app **et ce qui vient de changer**. Un code livré sans README à jour est un travail incomplet.

---

## 📌 Règle 2 — La documentation technique est dans ce fichier

- La **documentation technique** (architecture, flux, choix internes) est la section « 🏗️ Architecture technique » ci-dessous. Pas de changelog ici.
- `README.md` est la **documentation utilisateur + changelog versionné**.
- Si une étape modifie l'architecture décrite ci-dessous, mettre à jour cette section dans le même commit que le code et le README.
- La section décrit l'app **telle qu'elle est** : remplacer ce qui devient faux, ne pas empiler l'historique (il est dans le README).

---

## 🌿 Règle 3 — Nom des branches : le préfixe de l'assistant

Toute branche ouverte par un assistant IA commence par le préfixe de **l'assistant qui l'ouvre** :

| Assistant | Préfixe | Exemple |
|---|---|---|
| Claude (Claude Code) | `claude/` | `claude/menage-v2-5-1` |
| Mistral Vibe | `vibe/` | `vibe/correction-prix-magasin` |
| Gemini (Gemini CLI) | `gemini/` | `gemini/fix-scan-ticket` |

- Après le préfixe : un nom court en minuscules, mots séparés par des tirets, qui dit ce que fait la branche.
- Jamais le préfixe d'un autre assistant.
- Une branche créée sans le bon préfixe est renommée (`git branch -m`) avant d'être poussée.
- Un assistant absent du tableau demande son préfixe au propriétaire avant de créer une branche.

---

## 🏗️ Architecture technique

App Flutter (Dart 3.10) pour Android et iOS ; le web (`flutter run -d web-server`) sert seulement à prévisualiser. Toutes les données restent sur le téléphone (Hive). La clé Mistral vient de `--dart-define-from-file=.env` (fichier ignoré par git), sinon de la box `settings`.

### Les deux flux de scan

```
Bouton Scanner (barre du bas) ─► ScanScreen plein écran
  ├─ Code-barres : mobile_scanner (ou « Taper ou chercher ») → Open Food Facts par EAN (cache d'abord),
  │                sinon le produit tel que le foyer l'a nommé (`knownProductFor`)
  │                → ScanResultScreen (comparatif des magasins, prix, magasin pré-rempli ; produit inconnu à nommer)
  │                → une session `barcode` d'un article (sans code-barres : produit identifié par son nom)
  └─ Ticket : photo → compression (≤ 1024 px, JPEG 80 %) → Mistral vision (JSON)
              → JSON brut persisté → `TicketMatcher` : ligne déjà validée (`ticket_labels`),
                sinon matching Open Food Facts par nom ; contenance du foyer, sinon de la fiche
              → TicketConfirmationSheet (magasin, candidats, contenances à valider) → une session `ticket`
              → lignes validées retenues pour le ticket suivant (`TicketMatcher.learn`)
Hors ligne : le ticket est mis en file (`pending_offline_scans`) et importé au retour du réseau.
```

### Où est quoi (`lib/`)

| Dossier | Contenu |
|---|---|
| `main.dart` | `MainScreen` : navigation, chargement des sessions, ouverture des écrans |
| `screens/` | un fichier par écran (accueil, produits, ma liste, profil, scanner, résultat du scan, fiche produit, catégorie, page d'un magasin, historique, Mes magasins) |
| `widgets/` | composants ; sous-dossiers par écran : `scan/`, `product_detail/`, `my_list/`, `dashboard/` (cartes communes, `StoresTab`) |
| `analytics/` | tous les calculs de prix, sans widget, testés seuls (`test/analytics/`) |
| `services/` | `ScanRepository` (Hive), Open Food Facts, Mistral, `TicketMatcher` (le ticket qui apprend), catégories, connectivité, caméra, export CSV, `ProductAnalysisService` (données de la fiche) |
| `models/` | modèles Hive (`hive_models.dart`), catégorie, modèles de la fiche produit, ligne de ticket à confirmer (`extracted_ticket_item.dart`) ; `models.dart` : `ScannedItem`, `ScanSession` |
| `utils/` | compression d'image, prix au kg / L (`unit_price.dart`), recherche (`product_search.dart`), formats de prix (`price_format.dart`), âge d'un prix (`dates.dart`) |

Règles de découpage :
- Tout nouveau calcul va dans `lib/analytics/` avec ses tests ; les écrans ne font qu'afficher.
- Les écrans gardent l'état et les flux ; les widgets ne reçoivent que des valeurs et des callbacks.
- Les prix s'affichent toujours avec `formatEuros` / `formatSignedEuros` / `formatPriceNumber` (« 1,20 € ») ; les champs de saisie acceptent la virgule et le point.

### Stockage (Hive, `ScanRepository`)

- Boxes : `scans` (`StoredScan`), `articles` (`StoredArticle`, avec `scanId`), `products_cache` (`CachedProduct`, fiches OFF), `mistral_extractions` (JSON brut Mistral), `pending_offline_scans`, `settings` (magasin choisi, magasins ajoutés ou masqués, clé Mistral, drapeaux `demo_seeded` et `demo_kept`, affichage « Par magasin » `shopping_list_by_store`, « Je suis chez X » `shopping_list_here` avec son jour), `product_categories`, `shopping_list` (`ShoppingListItem` avec sa case `checked`, clé = clé produit), `ticket_labels` (`StoredTicketLabel` : ligne de ticket validée → produit et contenance, clé = libellé normalisé par `normalizeForSearch`).
- Sérialisation en `Map`, sans `TypeAdapter` ni `build_runner`.
- Données de démo injectées une seule fois (`demo_seeded`) ; `removeDemoData` ne retire que les sessions de démo (`ScanSession.isDemo`, `demoSessionIds`). Séparées des vraies (v2.12.0) : tant qu'il n'y a qu'elles (`ScanSession.onlyDemo`), l'Accueil (carte « EXEMPLES ») et Produits (`_DemoBanner`) le disent ; dès qu'un vrai prix existe (`demoMixedWithReal`), `MainScreen._retireDemoIfRealPrices` (appelé par `_reloadSessions`, pas tant que le scanner est ouvert : `_scannerOpen`) les retire avec « Annuler », qui les garde ensuite (`keepDemoData`, `demo_kept`).
- Suppressions annulables (v2.12.0) : `undoable(action)` copie les boîtes `scans`, `articles`, `shopping_list`, `settings`, `product_categories`, `ticket_labels`, exécute la suppression et ne retient que les entrées qu'elle a changées (`UndoableChange`) ; `undo` les remet sans toucher à ce qui a changé ailleurs entre-temps. Toute suppression passe par là et `showUndoSnackBar` (`lib/widgets/undo_snack_bar.dart` : 5 s, `persist: false` car un SnackBar avec action reste affiché sinon, marge au-dessus du bouton Scanner). Le rappel « Annuler » capture dépôt et rappels avant de quitter l'écran (la fiche se ferme après « Supprimer ce produit »). Seul « Tout supprimer » l'historique garde une question.
- `saveScan` déplace les articles déjà rattachés à une autre session et supprime les sessions devenues vides.

### Produits, magasins, catégories

- Identité d'un produit : `productKeyOf` = `bc_<EAN>`, sinon nom + marque ; la fiche reçoit le code-barres, sinon le nom (jamais l'id d'un article). Un produit scanné jamais nommé s'enregistre « Produit scanné (<EAN>) » (`placeholderProductName`, reconnu par `isPlaceholderProductName`) ; une fiche Open Food Facts choisie pour un code inconnu garde le code scanné. Corrections et suppressions au niveau produit (`deleteProduct`, `rematchProduct`, `changeStoreForProduct`…) passent par `_matchesProduct` : ce qui est affiché sur la fiche est exactement ce qui est modifié.
- Un magasin n'est qu'un nom (`storeName` de l'article et de la session). `defaultStores` est la seule liste par défaut. `renameStore` change articles et sessions puis masque l'ancien nom ; une session ne prend un nouveau magasin que si tous ses articles y sont (`_syncScanStore`). `unknownStoreLabel` (« Inconnu ») = article sans magasin.
- Magasin pré-rempli au scan et au ticket : le dernier utilisé (`getSelectedStore`). Un ticket ne s'importe pas sans magasin.
- Catégories : `CategoryService` remplit la catégorie depuis Open Food Facts (`applyFromProduct`, `fillMissing`) ; une catégorie choisie à la main (`ProductCategory.custom`, `manual`) n'est jamais écrasée.

### Calculs (`lib/analytics/`)

- `ProductObservation` (un article + sa clé produit + son magasin résolu), `groupByProduct`, `latestByStore` : briques de tous les calculs. `DashboardStats.fromSessions` regroupe ce que lisent l'Accueil, Produits et Ma liste.
- Comparaison d'un **même** produit (magasins, évolution) : par article. Entre produits **différents** (catégorie, conseil) : au kg / L / unité quand les contenances sont connues et de même nature, jamais en mélangeant les deux. Une ligne de ticket « N articles de X » devient un pack `N x X` (`ticketLineQuantity`).
- Prix d'une ligne de ticket (v2.13.1) : `ScannedItem.price` est toujours le prix **payé** pour toute la ligne (celui que Mistral lit) ; l'historique, les totaux, l'export CSV et la correction d'un article le montrent. Tout ce qui se **compare** passe par `ProductObservation.price` (`PricePoint.price` sur la fiche), le prix d'**un** article = `paidPrice / articleCount`. `articleCount` vient de `ticketLineCount` (« 2 » « x 1 L », « 3 » « unité » ; moins de 1 pour un article au poids) et vaut 1 hors d'une session `ticket` et pour un pack vendu tel quel (« 6 x 1,5 L », sans quantité). Le prix au kg / L se calcule sur le prix payé et la contenance de la ligne : ne pas diviser deux fois.
- `ProductStorePrices` : dernier prix par magasin, du moins cher au plus cher. `buildStorePriceRows` (`store_price_rows.dart`) en fait les lignes du comparatif avec leur rôle : `best`, `avoid` (le plus cher, à plus d'un centime), `other`, `alone`, et `stale` pour un prix de plus de 60 jours (`stalePriceDays`) : affiché grisé « Prix ancien, à vérifier », placé à la fin, il ne sert plus à désigner le moins cher ni le magasin à éviter.
- Âge d'un prix : `formatAge` (`lib/utils/dates.dart`, « il y a 5 j », « il y a 3 mois ») par rapport à `appNow`, la date du jour, figée dans les tests.
- `KnownProduct` (`known_products.dart`) : un produit tel que le foyer l'a relevé (dernier vrai nom, contenance du dernier scan de code-barres, jamais celle d'un lot de ticket, prix le moins cher, magasins). `knownProductFor` reconnaît un code qu'Open Food Facts ignore ; `searchKnownProducts` sert « Taper ou chercher ».
- `ScanVerdict` (`scan_verdict.dart`) : la phrase du Résultat du scan (« Bon prix ici », « 0,14 € moins cher chez Leclerc », « Pas encore comparé »…), calculée avec le prix saisi sinon le dernier prix d'ici, l'évolution par rapport au dernier relevé ici (« +0,20 € (+8 %) depuis le 12/11 ici ») et le garde-fou `unusualPrice` : plus de 30 % (`unusualPriceRatio`) d'écart avec le dernier prix d'ici (sinon le plus récent ailleurs) → confirmation.
- `PriceChange` : dernier prix contre l'achat précédent **dans le même magasin**, écart de plus d'un centime.
- `BasketInflation` (`basket_inflation.dart`, v2.13.0), « Ton inflation » : par magasin, le total des mêmes produits avant et maintenant, sur 3 mois (`inflationMonths`). Prix d'avant = le relevé le plus proche du début de la période (jusqu'à 14 jours avant), sinon le premier depuis ; prix de maintenant = le dernier, s'il a moins de 60 jours (`stalePriceDays`) ; au moins 4 semaines entre les deux (`minInflationDays`) ; au moins 3 produits par magasin (`minCommonProducts`), sinon il est dans `pendingStores`. `months` = période vraiment couverte (médiane des produits, 1 à 3). Prix d'un article (`ProductObservation.price`).
- Panier (`ShoppingBasketAnalysis`) et Ma liste (`ShoppingListAnalysis`) : **aucun prix estimé**, seuls les prix réellement relevés comptent ; classement par indice de prix ; conclusion seulement à partir de 3 produits comparés en commun (`minCommonProducts`) ; panier panaché = chaque produit là où il est le moins cher.
- Ma liste en magasin (`shopping_list_in_store.dart`, v2.10.0) : `HereAdvice` dit ce que vaut un produit de la liste dans le magasin où l'on est (`best` : le moins cher ici à un centime près ou relevé seulement ici, `cheaperElsewhere`, `notSeenHere`, `noPrice`) ; `listSections` (liste simple, triée pour ce magasin dans cet ordre) et `storeSections` (« Par magasin » : chaque produit à prendre dans son magasin le moins cher, le magasin où l'on est en premier, puis sans prix) ; les cochés forment toujours le dernier groupe. Magasins comparés sans tenir compte des majuscules (`storeKeyIn`).
- `StoreCatalog` (`store_catalog.dart`, v2.14.0) : tout ce qui a été relevé dans un magasin, chaque produit avec son `StoreProductStatus` tiré de `buildStorePriceRows` (`best`, `cheaperElsewhere`, `onlyHere`, `stale`) et l'autre magasin le moins cher (`elsewhere`, prix récents seulement).
- `CategoryGroup` (moins cher de la catégorie, au kg / L) et `PriceAdvice` (conseil au scan).
- `HealthierEquivalents` (`healthier_equivalents.dart`, v2.9.0) : pour un Nutri-Score D ou E, jusqu'à 3 équivalents de la même catégorie mieux notés d'au moins une lettre — ceux du foyer avec leur prix d'abord, puis des candidats Open Food Facts (« prix pas encore relevé »).

### Open Food Facts et Mistral

- Open Food Facts : produit par EAN (`/api/v2/product/{ean}`), recherche par nom (`/cgi/search.pl`), avec repli sur Open Products Facts puis Open Beauty Facts. La recherche est limitée (~10 appels/min, HTTP 503 en rafale) : `_getWithRetry` réessaie après 1,5 s puis 3 s ; un résultat de repli n'est pas mis en cache. Recherche par catégorie pour les équivalents mieux notés (`searchByCategory`, v2.9.0) : cache mémoire partagé par catégorie (`_sharedCategoryCache`, `cachedCategoryProducts`) et appels en cours dédoublonnés (`_inFlightCategorySearches`) ; les catégories `perso:` ne sollicitent pas le réseau.
- Matching d'une ligne de ticket (`searchByNameWithTwoPasses`, trois passes) : nom complet, puis nom nettoyé (`cleanProductName` : contenances, mots génériques, abréviations de `ticketAbbreviations` développées), puis nom nettoyé moins un ou deux mots. Le cache (`name:<nom>`) ne sert qu'au matching automatique ; une recherche tapée interroge d'abord le réseau et lève `OFFSearchUnavailableException` si personne ne répond. Les candidats sont toujours montrés à l'utilisateur.
- Le ticket qui apprend (`TicketMatcher`, `lib/services/ticket_matcher.dart`, v2.11.0) : `matchLine` cherche d'abord la ligne dans `ticket_labels` (produit retenu, source `ticketMemorySource`, `learned`, aucun appel réseau), sinon Open Food Facts ; la contenance d'un article vient des relevés du foyer (`productContents`, hors lots et lignes comptées), sinon de la fiche (`contentsOf`). La confirmation montre « Déjà vu », la contenance (« + Contenance » en un tap, `showContentsSheet`) et, dans « Associer un produit », les produits du foyer (`searchKnownProducts`, `productFromKnown`) avant Open Food Facts. À l'import, `learn` retient chaque ligne cochée qui a une fiche ou une contenance (marque écrite comme à l'import, pour garder la même clé produit), oublie une ligne importée sans les deux. `rematchProduct` (« Pas le bon produit ? ») met aussi à jour les lignes retenues du produit. Le rejeu hors-ligne passe par `matchLine` sans rien apprendre.
- Mistral : modèle `mistral-small-latest` (vision), réponse JSON `{"articles": [{"nom", "prix", "quantite"}]}`, produits non alimentaires compris, abréviations écrites en toutes lettres.
- Coûts Mistral : toujours compresser l'image (l'envoi est bloqué si la compression échoue), persister le JSON brut pour rejouer le matching sans nouvel appel, mettre en cache les EAN et libellés déjà trouvés, utiliser des réponses simulées dans les tests.

### Navigation (v2)

- `MainScreen` : `IndexedStack` de 4 onglets (Accueil 0, Produits 1, Ma liste 2, Profil 3) et `AppNavBar` avec le bouton Scanner central (`nav_scan`). Le scanner, la fiche produit, la page Catégorie, la page d'un magasin, l'historique, le détail d'une session et Mes magasins sont poussés (`Navigator.push`). Bouton retour d'Android : revient à l'Accueil (`PopScope`).
- Accueil (`home_screen.dart`) : recherche fixée en haut, raccourcis de catégorie (à partir de 3) ouvrant la page Catégorie, carte du panier (seulement si concluante ; un tap ouvre Produits « Magasins »), Où économiser, derniers scans, « Ton inflation » (3 magasins au plus, seulement si concluante ; un tap ouvre Produits « En hausse »), hausses ; `_FirstScanCard` seulement sans aucun scan.
- Produits (`products_screen.dart`) : une seule liste, puces `ProductsFilter` (Tous, Magasins, En hausse, En baisse, Catégories), recherche `ProductSearchQuery` en bas (sous le pouce). En tête de la puce En hausse, `InflationCard` (`lib/widgets/dashboard/inflation_card.dart`) : une ligne par magasin (`InflationStoreRow`, partagée avec l'Accueil) qui se déplie sur ses produits ; pas assez de relevés : une phrase après la liste ; masquée pendant une recherche. La puce Magasins (v2.14.0, en deuxième pour être visible sans faire défiler les puces) : une ligne par magasin, son écart avec le moins cher seulement à partir de 3 produits en commun, puis `BasketCard` ; elle ouvre `StoreProductsScreen` (`store_products_screen.dart`, à ne pas confondre avec `StoresScreen`, « Mes magasins » du Profil, qui renomme et retire). La puce Catégories liste les catégories (moins cher au kg / L) et ouvre la page Catégorie (`CategoryScreen`). `MainScreen` recrée l'écran à chaque demande (`_productsRequest`) avec `initialFilter`, `focusSearch`, `initialQuery`.
- Scanner (`scan_screen.dart`) : caméra allumée dès l'ouverture en mode code-barres, arrêtée en mode ticket, pendant le Résultat du scan, sous « Taper ou chercher » et en arrière-plan. `handleBarcode` (`@visibleForTesting`) et les choix de « Taper ou chercher » passent par `_runScan` → `ScanResultScreen` → `ScanSaved` (avec le produit nommé) / `ScanSkipped` ; bandeau « N prix enregistrés · Annuler le dernier ». Erreur caméra : `CameraService.friendlyError`, sans masquer le mode ticket ni « Taper ou chercher ».
- « Taper ou chercher » (`product_lookup_sheet.dart`, v2.7.0) : champ en bas ; 8 à 14 chiffres → `LookupBarcode` ; un nom → tes produits (`LookupKnownProduct`), Open Food Facts seulement à la demande (`LookupOffProduct`, la recherche est limitée), sinon « Créer » (`LookupNewProduct`, produit sans code-barres).
- Résultat du scan (`scan_result_screen.dart`, v2.6.0) : le verdict en gros tout en haut (`ScanVerdictCard`, `lib/widgets/scan/`), puis le produit (inconnu : `UnknownProductCard`, nom, contenance avec unité en un tap, « Chercher sur Open Food Facts » ; rien d'obligatoire sauf le nom d'un produit sans code-barres), le comparatif sans sa phrase de conclusion (`StorePricesCard(showVerdict: false)`, prix au kg / L sous chaque prix quand la contenance est connue), le prix et le magasin. Contenance demandée en un tap quand elle manque (`ContentsField`) ; si le Nutri-Score est D ou E, carte compacte des équivalents mieux notés (`HealthierEquivalentsCompactCard`, chargement paresseux via `loadHealthierEquivalents`). En bas : « Toujours 1,20 € » (dernier prix d'ici, remplit le prix sans clavier) au-dessus d'« Enregistrer le prix » ; à l'enregistrement, le garde-fou fait confirmer un prix inhabituel (« Corriger » / « Oui, 12,50 € »).
- Fiche produit (`product_detail_screen.dart`) : une seule page (en-tête, `StorePricesCard` avec `onStoreTap`, `PriceEvolutionSection`, `CategorySection`, `ProductInfoSection` repliée). Si le Nutri-Score est D ou E, section « Mieux choisir » (`HealthierEquivalentsSection`) : équivalents du foyer puis Open Food Facts, cache mémoire par catégorie d'abord. En bas : « Ajouter un prix » et « Modifier » (feuille : corriger un prix, modifier un magasin, catégorie, pas le bon produit, supprimer). `openOnEvolution` fait défiler jusqu'à l'évolution.
- Ma liste (`my_list_screen.dart`) : liste vide → panier habituel (`StoresTab`) ; sinon `ShoppingListView` (synthèse `ListSynthesisCard`, puis la liste par groupes, puis une barre fixée en bas au-dessus du bouton Scanner : « Retirer les cochés (N) » dès qu'un produit est coché, « Je suis chez… » et la puce « Par magasin »). Chaque ligne : case à cocher, photo, prix (ou ce qu'il vaut ici), quantité − / + dont le « − » devient la corbeille à 1. « Je suis chez X » (feuille `showStorePickerSheet`) vaut pour le jour où il est choisi (`getShoppingHere`) et devient aussi le magasin pré-rempli au scan. Un produit de la liste dont le prix est enregistré au scanner se coche (`checkScannedProduct`) ; le bandeau du scanner le dit, « Annuler le dernier » le décoche. « + Ma liste » est sur la fiche et sur le Résultat du scan ; un produit ajouté à nouveau redevient à prendre.
- Recherche (`product_search.dart`) : sans accents ni ponctuation ; chaque mot tapé doit correspondre (début de mot, milieu de mot dès 3 lettres, une faute de frappe dès 5 lettres), pondéré par champ (nom, marque, catégorie, magasin, code-barres).

### Décisions prises

- Style : on garde l'identité visuelle (titres néon, verre dépoli, dégradés, `MagicButton`). Une proposition d'interface se montre avec les vrais composants (prototype Flutter et captures), pas en maquette plate.
- Magasin : demandé au moment d'enregistrer le prix, pré-rempli ; vérifier un prix n'en a pas besoin.
- Suppression : tout de suite, avec « Annuler » quelques secondes, jamais une question ; sauf « Tout supprimer » l'historique (question, puis « Annuler »). Décidé le 2026-12-13.
- Exemples du premier lancement : signalés tant qu'ils sont seuls, retirés tout seuls au premier vrai prix (avec « Annuler »). Décidé le 2026-12-13.
- Caméra : allumée au tap sur Scanner, jamais à l'ouverture de l'app.
- Hors périmètre : distance et carte des magasins, disponibilité, avis, recommandations « IA », alertes push, favoris, compte utilisateur.

### Points ouverts

- Recherche de l'onglet Produits : en bas (sous le pouce) ; à remonter si l'usage le demande.
- Catégories Open Food Facts sans nom français ni nom français de catégorie parente : affichées en anglais (« Confectionary based spreads »).
- Données de démo : un seul produit relevé dans deux magasins, donc pas de conclusion du panier. Leurs codes-barres sont de vrais EAN (celui du « Pain de Mie » est celui du Nutella) : sans importance maintenant qu'elles partent au premier vrai prix.
- Prix d'une ligne de ticket : la consigne donnée à Mistral demande le prix total de la ligne, jamais vérifié sur un vrai ticket de plusieurs articles. S'il renvoyait un prix à l'unité, la confirmation le montrerait (« 2 x » la moitié du prix).
- Scan en rayon jamais essayé avec la caméra d'un vrai téléphone (le navigateur la bloque).

### Tests

- `flutter test` et `flutter analyze` avant chaque commit.
- `test/flutter_test_config.dart` fige la date du jour (`appNow` = 1/12/2026) : l'âge des prix ne dépend pas du jour où les tests tournent.
- Tests avec Hive réel : les écritures se font dans `tester.runAsync` (sinon le `Hive.deleteFromDisk` du `tearDown` bloque). Une feuille dont le choix écrit dans Hive s'ouvre avec `await tester.runAsync(() => tester.tap(...))` : la suite de l'action tourne là où la feuille a été ouverte. Garder les tests d'app complète et ceux du dépôt réel dans des fichiers séparés.
- `MagicButton` s'anime en continu : ne jamais utiliser `pumpAndSettle` sur un écran qui en contient un.
- « Annuler » d'un SnackBar écrit dans Hive : le toucher avec `await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('undo_action'))))`, puis laisser finir les écritures.

---

## 🗺️ Plan d'action v2.6 → v2.13 (décidé le 2026-12-12)

Rassemblé à partir des propositions de plusieurs assistants, dédoublonné et vérifié dans le code. Une version par étape, une branche `claude/…` par version, des captures avant le commit.

| Version | Contenu | État |
|---|---|---|
| v2.6.0 | En rayon, le verdict tout de suite : phrase en haut du Résultat du scan, évolution ici, « Toujours X € », garde-fou, âge des prix | ✅ fait |
| v2.7.0 | En rayon, jamais bloqué : produit inconnu (nom, contenance, chercher une fiche) sur le Résultat du scan ; « Taper le code / chercher » sur le scanner | ✅ fait |
| v2.8.0 | Comparer au kg / L : à côté de chaque prix (comparatif, Produits, Ma liste), contenance demandée quand elle manque, vraie page Catégorie (moins cher au kg / L en tête, Nutri-Score), catégories en français | ✅ fait |
| v2.9.0 | Mieux choisir : pour un Nutri-Score D ou E, 3 équivalents de la même catégorie mieux notés d'au moins une lettre (ceux du foyer avec leur prix, puis Open Food Facts, « prix pas encore relevé », + Ma liste), sur la fiche et en court sur le Résultat du scan | ✅ fait |
| v2.10.0 | Ma liste en magasin : cases à cocher, « Retirer les cochés », vue « Par magasin », « Je suis chez X », coche automatique au scan | ✅ fait |
| v2.11.0 | Le ticket qui apprend : associations ligne de ticket → produit et contenances retenues | ✅ fait |
| v2.12.0 | Confiance : suppression immédiate avec « Annuler » quelques secondes, données de démo séparées des vraies | ✅ fait |
| v2.13.0 | Ton inflation : évolution du panier habituel par magasin sur 3 mois | ✅ fait |

Seuils retenus : prix ancien après 60 jours ; garde-fou au-delà de 30 % d'écart ; équivalents proposés à partir d'un Nutri-Score D ou E.

Écarté : la mini-courbe sur le Résultat du scan (la fiche produit l'a déjà). En réserve : prix publics d'Open Food Facts (Open Prices), base commune au foyer, vibration au scan, sauvegarde et restauration, raccourci Scanner sur l'icône, magasin détecté par la position.
