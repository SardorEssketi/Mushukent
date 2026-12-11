import 'dart:typed_data';

// Native image_picker converts supported HEIF images before returning XFile.
Future<Uint8List?> normalizeHeifFromPicker(String path) async => null;

/// Native pickers already resize to the upload size, so there is no browser step.
const Future<Uint8List?> Function(String path)? browserImageDownscaler = null;
