import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'photo_picker.dart' show PhotoUnreadable;

/// Sharp at the largest size shown, and only about 30 KB.
const _side = 320;

Future<Uint8List?> pickProfilePhoto() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*';
  final chosen = Completer<web.File?>();
  void finish(web.Event _) {
    if (!chosen.isCompleted) chosen.complete(input.files?.item(0));
  }

  input
    ..addEventListener('change', finish.toJS)
    ..addEventListener('cancel', finish.toJS)
    ..click();
  final file = await chosen.future;
  return file == null ? null : _squareJpeg(file);
}

/// The browser does the decoding, so phone photos keep their rotation.
Future<Uint8List> _squareJpeg(web.File file) async {
  final web.ImageBitmap picture;
  try {
    picture = await web.window.createImageBitmap(file).toDart;
  } catch (_) {
    throw const PhotoUnreadable();
  }
  final crop = math.min(picture.width, picture.height);
  final canvas = web.HTMLCanvasElement()
    ..width = _side
    ..height = _side;
  (canvas.getContext('2d')! as web.CanvasRenderingContext2D)
    ..fillStyle = '#ffffff'.toJS
    ..fillRect(0, 0, _side, _side)
    ..imageSmoothingQuality = 'high'
    ..drawImage(
      picture,
      (picture.width - crop) / 2,
      (picture.height - crop) / 2,
      crop,
      crop,
      0,
      0,
      _side,
      _side,
    );
  picture.close();
  final url = canvas.toDataURL('image/jpeg', .86.toJS);
  return base64Decode(url.substring(url.indexOf(',') + 1));
}
