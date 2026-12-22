import 'dart:io';

import 'package:tavern_protocol/tavern_protocol.dart';

import '../../config/json_file.dart';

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

  final MenuDto _menu;

  @override
  Future<MenuDto> load() async => _menu;
}

/// Reads a menu from a JSON [file] in the `getMenu` response format.
///
/// Throws a [FormatException] naming the file if it is missing or not a valid
/// menu.
MenuDto readMenuFile(File file) => readJsonFile(file, MenuDto.fromJson);
