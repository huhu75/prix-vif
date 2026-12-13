// Suppression immédiate avec « Annuler » quelques secondes (v2.12.0) : plus
// de question qui fait peur avant de supprimer, un tap pour revenir en arrière
import 'package:flutter/material.dart';

import '../theme.dart';

/// Temps laissé pour annuler une suppression
const Duration undoDuration = Duration(seconds: 5);

/// Au-dessus du bouton Scanner, qui dépasse de la barre du bas
const EdgeInsets _margin = EdgeInsets.fromLTRB(12, 0, 12, 40);

/// Message de suppression avec « Annuler » : [onUndo] remet ce qui a été
/// supprimé. Remplace le message affiché, disparaît seul après [undoDuration].
void showUndoSnackBar(
  ScaffoldMessengerState messenger,
  String message, {
  required Future<void> Function() onUndo,
}) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    key: const ValueKey('undo_snack_bar'),
    content: Text(message),
    duration: undoDuration,
    // Avec une action, un SnackBar reste affiché par défaut : on le veut temporaire
    persist: false,
    behavior: SnackBarBehavior.floating,
    margin: _margin,
    action: SnackBarAction(
      key: const ValueKey('undo_action'),
      label: 'Annuler',
      textColor: AppTheme.primary,
      onPressed: () async {
        await onUndo();
        messenger.showSnackBar(const SnackBar(
          key: ValueKey('undo_done'),
          content: Text('C\'est annulé'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          margin: _margin,
        ));
      },
    ),
  ));
}
