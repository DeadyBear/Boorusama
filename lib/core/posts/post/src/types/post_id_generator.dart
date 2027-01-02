// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:crypto/crypto.dart';

/// A number for the ID of a post that is always the same, for sites with IDs
/// that aren't numbers. What is remembered by number, such as hidden posts,
/// still fits after a restart then.
int numberOfPostId(String id) => int.tryParse(id) ?? _numberOf(id);

// Far above the numbers that sites give, and still exact in JSON.
int _numberOf(String text) => sha1
    .convert(utf8.encode(text))
    .bytes
    .take(6)
    .fold(1, (number, byte) => number * 256 + byte);

class PostIdGenerator {
  final Set<int> _generatedIds = {};

  int generateId() {
    final id = _generatedIds.length + 1;
    _generatedIds.add(id);
    return id;
  }
}
