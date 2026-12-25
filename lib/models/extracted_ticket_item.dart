// Une ligne de ticket lue par Mistral, avec le produit qui lui est associé,
// avant l'import (confirmation du ticket)
import '../services/open_food_facts_service.dart';

class ExtractedTicketItem {
  /// Libellé tel qu'il est écrit sur le ticket
  final String rawName;

  /// Prix payé pour toute la ligne (celui demandé à Mistral)
  final double price;

  /// Nombre d'articles de la ligne
  final double quantity;
  OFFProduct? matchedProduct;
  List<OFFProduct> candidates;
  bool isSelected;

  /// Produit retrouvé grâce à un ticket précédent (v2.11.0)
  bool learned;

  /// Contenance d'un article (« 500 » « g ») : celle du produit, sinon celle
  /// que le foyer lui connaît, sinon saisie dans la confirmation (v2.11.0)
  double? contentsQuantity;
  String? contentsUnit;

  ExtractedTicketItem({
    required this.rawName,
    required this.price,
    required this.quantity,
    this.matchedProduct,
    required this.candidates,
    this.isSelected = true,
    this.learned = false,
    double? contentsQuantity,
    String? contentsUnit,
  })  : contentsQuantity = contentsUnit == null ? matchedProduct?.quantity : contentsQuantity,
        contentsUnit = contentsUnit ?? matchedProduct?.unit;

  /// Prix d'un seul article de la ligne
  double get articlePrice => quantity > 0 ? price / quantity : price;

  /// La contenance est connue
  bool get hasContents => contentsUnit != null && contentsUnit!.trim().isNotEmpty;
}
