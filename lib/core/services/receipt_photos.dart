import 'dart:io' show Directory, File, FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final receiptPhotosProvider = Provider<ReceiptPhotos>(
  (_) => ReceiptPhotos(null),
);

/// History stores an opaque name because the iOS container can move. Only
/// files we created in the private directory are eligible for cleanup.
class ReceiptPhotos {
  ReceiptPhotos(this._root);

  final String? _root;
  static final _name = RegExp(r'^[a-f0-9]{32}\.photo$');
  Future<void>? _cleanup;

  static Future<ReceiptPhotos> open() async {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        const channel = MethodChannel('com.frigo.app/kitchen');
        return ReceiptPhotos(
          await channel.invokeMethod<String>('receiptDirectory'),
        );
      } on PlatformException {
        // A storage failure must not prevent opening the kitchen.
      } on MissingPluginException {
        // No native directory in previews.
      }
    }
    return ReceiptPhotos(null);
  }

  String? resolve(String? name) {
    if (name == null || !_name.hasMatch(name)) return name;
    return _root == null ? null : '$_root/$name';
  }

  Future<String?> keep(String? source) async {
    if (kIsWeb || _root == null || source == null || _name.hasMatch(source)) {
      return source;
    }
    await _cleanup;
    final id = const Uuid().v4().replaceAll('-', '');
    final name = '$id.photo';
    try {
      await Directory(_root).create(recursive: true);
      await File(source).copy(resolve(name)!);
      return name;
    } on FileSystemException {
      await remove(name);
      return source;
    }
  }

  Future<void> remove(String? name) async {
    if (kIsWeb || _root == null || name == null || !_name.hasMatch(name)) {
      return;
    }
    try {
      await File(resolve(name)!).delete();
    } on FileSystemException {
      // Already gone, or retry at next startup.
    }
  }

  // A process can exit while Undo is visible. Finish cleanup before saving
  // any new photo so the startup snapshot can never remove a new import.
  void reconcile(Set<String> retained) {
    _cleanup ??= _prune(retained);
  }

  Future<void> _prune(Set<String> retained) async {
    if (kIsWeb || _root == null) return;
    try {
      await for (final entry in Directory(_root).list(followLinks: false)) {
        if (entry is! File) continue;
        final name = entry.uri.pathSegments.last;
        if (!retained.contains(name)) await remove(name);
      }
    } on FileSystemException {
      // No directory on first launch or storage temporarily unavailable.
    }
  }
}
