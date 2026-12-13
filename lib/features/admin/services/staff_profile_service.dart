import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Who is signed in to the dashboard.
class StaffProfile {
  const StaffProfile({required this.name, this.email = '', this.photo});

  /// Falls back to the email's first part for accounts without a name.
  factory StaffProfile.from({String? name, String? email, Uint8List? photo}) {
    final clean = (name ?? '').trim();
    final address = (email ?? '').trim();
    return StaffProfile(
      name: clean.isNotEmpty
          ? clean
          : address.isNotEmpty
          ? address.split('@').first
          : 'Manager',
      email: address,
      photo: photo,
    );
  }

  final String name;
  final String email;

  /// A small square picture, or null to show [initials].
  final Uint8List? photo;

  /// "MH" for Malik Hassan, "M" for Malik.
  String get initials {
    String first(String word) => String.fromCharCode(word.runes.first);
    final words = [
      for (final word in name.split(RegExp(r'\s+')))
        if (word.isNotEmpty) word,
    ];
    if (words.isEmpty) return '?';
    return [
      first(words.first),
      if (words.length > 1) first(words.last),
    ].join().toUpperCase();
  }
}

/// Reads and saves the signed-in manager's name and photo. The name lives on
/// the account itself; the photo is small enough to keep in the database, so
/// no paid file storage is needed.
class StaffProfileService {
  StaffProfileService(this._user);

  final User _user;

  DocumentReference<Map<String, dynamic>> get _document =>
      FirebaseFirestore.instance.collection('staffProfiles').doc(_user.uid);

  Future<Uint8List?> loadPhoto() async {
    final snapshot = await _document.get();
    return (snapshot.data()?['photo'] as Blob?)?.bytes;
  }

  Future<void> saveName(String name) => _user.updateDisplayName(name);

  /// Saves [photo], or removes the saved one when it is null.
  Future<void> savePhoto(Uint8List? photo) => photo == null
      ? _document.delete()
      : _document.set({
          'photo': Blob(photo),
          'updatedAt': FieldValue.serverTimestamp(),
        });
}
