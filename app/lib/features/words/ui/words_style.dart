// The word game's shared look (`PLAN-phase-11-words.md` §4.2).

import 'package:flutter/material.dart';

/// The glyph each pack's `icon` names.
///
/// A `const` map because Flutter's icon tree-shaking refuses an `IconData`
/// built from data. The content test fails on a pack naming a key not here.
const Map<String, IconData> wordTopicIcons = {
  'accessibility_new': Icons.accessibility_new,
  'checkroom': Icons.checkroom,
  'directions_bus': Icons.directions_bus,
  'home': Icons.home,
  'park': Icons.park,
  'pets': Icons.pets,
  'restaurant': Icons.restaurant,
  'school': Icons.school,
};

/// The glyph for [name], or a plain one for a name this build does not know.
IconData wordTopicIcon(String name) => wordTopicIcons[name] ?? Icons.abc;
