import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Which menu items are sold out. Managers switch them in the dashboard and
/// customers see the change straight away; the server refuses sold out items
/// as well, so an order can never slip through.
class MenuAvailability {
  MenuAvailability({this._firestore});

  final FirebaseFirestore? _firestore;

  /// What the customer screens show. The home screen keeps it up to date.
  static final soldOut = ValueNotifier<Set<String>>(const {});

  DocumentReference<Map<String, dynamic>> get _document =>
      (_firestore ?? FirebaseFirestore.instance)
          .collection('menu')
          .doc('availability');

  /// The ids of the items that are sold out, updating live.
  Stream<Set<String>> watch() => _document.snapshots().map(
    (snapshot) => {
      ...?(snapshot.data()?['soldOut'] as List?)?.whereType<String>(),
    },
  );

  Future<void> setSoldOut(String menuItemId, bool soldOut) => _document.set({
    'soldOut': soldOut
        ? FieldValue.arrayUnion([menuItemId])
        : FieldValue.arrayRemove([menuItemId]),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
}
