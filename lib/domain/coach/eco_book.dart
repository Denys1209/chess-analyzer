import 'dart:convert';

import 'package:flutter/services.dart';

/// A single ECO opening classification entry.
class EcoEntry {
  const EcoEntry({
    required this.eco,
    required this.name,
  });

  final String eco;
  final String name;

  factory EcoEntry.fromJson(Map<String, dynamic> json) {
    return EcoEntry(
      eco: (json['eco'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is EcoEntry && eco == other.eco && name == other.name;
  }

  @override
  int get hashCode => Object.hash(eco, name);

  @override
  String toString() => 'EcoEntry($eco: $name)';
}

/// Bundled ECO opening book keyed by normalized 3-field FEN strings
/// (`piecePlacement activeColor castling`) with en passant squares stripped.
class EcoBook {
  EcoBook._(this._entries);

  /// Empty opening book (useful in tests or when no asset is loaded).
  factory EcoBook.empty() => EcoBook._(const <String, EcoEntry>{});

  /// Builds an [EcoBook] from a decoded JSON string.
  factory EcoBook.fromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map<String, dynamic>) {
      return EcoBook.empty();
    }
    final map = <String, EcoEntry>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (value is Map<String, dynamic>) {
        final key = normalizeFenKey(entry.key);
        if (key.isNotEmpty) {
          map[key] = EcoEntry.fromJson(value);
        }
      }
    }
    return EcoBook._(map);
  }

  /// Loads the bundled ECO opening book from Flutter assets.
  static Future<EcoBook> loadFromAssets({
    String assetPath = 'lib/data/assets/eco_openings.json',
    AssetBundle? bundle,
  }) async {
    final source = bundle ?? rootBundle;
    final raw = await source.loadString(assetPath);
    return EcoBook.fromJsonString(raw);
  }

  final Map<String, EcoEntry> _entries;

  /// Number of indexed ECO positions.
  int get length => _entries.length;

  /// Normalizes any full or partial FEN into its 3-field lookup key:
  /// `piecePlacement activeColor castling` (stripping the en passant square
  /// and move counters so double-pawn pushes never cause false ECO misses).
  static String normalizeFenKey(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 3) return fen.trim();
    return '${parts[0]} ${parts[1]} ${parts[2]}';
  }

  /// Looks up the [EcoEntry] for any full or partial [fen].
  EcoEntry? lookup(String fen) {
    return _entries[normalizeFenKey(fen)];
  }
}
