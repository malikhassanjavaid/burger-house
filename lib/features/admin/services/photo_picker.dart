import 'dart:typed_data';

import 'photo_picker_stub.dart'
    if (dart.library.js_interop) 'photo_picker_web.dart'
    as platform;

typedef PickPhoto = Future<Uint8List?> Function();

/// The chosen file isn't a picture the browser can open.
class PhotoUnreadable implements Exception {
  const PhotoUnreadable();
}

/// Asks for a picture and returns it as a small square JPEG, or null when
/// nothing was chosen.
Future<Uint8List?> pickProfilePhoto() => platform.pickProfilePhoto();
