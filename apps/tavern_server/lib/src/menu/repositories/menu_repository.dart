import 'dart:convert';
import 'dart:io';

import 'package:tavern_protocol/tavern_protocol.dart';

/// Where the server reads the venue's menu from.
abstract interface class MenuRepository {
  /// The current menu, including sold-out items.
  Future<MenuDto> load();
}

/// Serves a menu held in memory. The default is an empty menu.
final class InMemoryMenuRepository implements MenuRepository {
  /// Creates a repository that always returns [menu].
  InMemoryMenuRepository([MenuDto? menu])
    : _menu = menu ?? MenuDto(categories: const []);

  /// Reads the menu from a JSON [file] in the `getMenu` response format.
  ///
  /// Throws a [FormatException] naming the file if it is not a valid menu, so
  /// the server stops at startup instead of showing guests a broken menu.
  factory InMemoryMenuRepository.fromFile(File file) {
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is! Map<String, Object?>) {
        throw const FormatException('Expected a JSON object.');
      }
      return InMemoryMenuRepository(MenuDto.fromJson(json));
      // Realm's fromJson factories report bad data as ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (e) {
      throw FormatException('${file.path}: $e');
    } on FormatException catch (e) {
      throw FormatException('${file.path}: ${e.message}');
    }
  }

  final MenuDto _menu;

  @override
  Future<MenuDto> load() async => _menu;
}
