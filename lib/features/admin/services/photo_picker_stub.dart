import 'dart:typed_data';

/// The dashboard only ships for the web.
Future<Uint8List?> pickProfilePhoto() =>
    throw UnsupportedError('Choosing a photo needs a browser.');
