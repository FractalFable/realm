import 'package:realm_protocol/realm_protocol.dart';

import 'menu_editing.dart';
import 'menu_import.dart';

/// `POST /api/v1/menu/items/availability`: marks an item as sold out, or as
/// available again. Everyone who is signed in can do this.
const setMenuItemAvailability =
    Endpoint<SetAvailabilityRequest, EmptyPayload>.post(
      '/api/v1/menu/items/availability',
      decodeRequest: SetAvailabilityRequest.fromJson,
      encodeRequest: _encodeAvailability,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/menu/items/save`: adds or changes an item. This and all
/// below need an admin.
const saveMenuItem = Endpoint<SaveMenuItemRequest, EmptyPayload>.post(
  '/api/v1/menu/items/save',
  decodeRequest: SaveMenuItemRequest.fromJson,
  encodeRequest: _encodeItem,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/items/move`: moves an item within its category.
const moveMenuItem = Endpoint<MoveMenuEntryRequest, EmptyPayload>.post(
  '/api/v1/menu/items/move',
  decodeRequest: MoveMenuEntryRequest.fromJson,
  encodeRequest: _encodeMove,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/items/delete`: takes an item off the menu for good.
const deleteMenuItem = Endpoint<MenuEntryIdRequest, EmptyPayload>.post(
  '/api/v1/menu/items/delete',
  decodeRequest: MenuEntryIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/categories/save`: adds or renames a category.
const saveMenuCategory = Endpoint<SaveMenuCategoryRequest, EmptyPayload>.post(
  '/api/v1/menu/categories/save',
  decodeRequest: SaveMenuCategoryRequest.fromJson,
  encodeRequest: _encodeCategory,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/categories/move`: moves a category.
const moveMenuCategory = Endpoint<MoveMenuEntryRequest, EmptyPayload>.post(
  '/api/v1/menu/categories/move',
  decodeRequest: MoveMenuEntryRequest.fromJson,
  encodeRequest: _encodeMove,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/categories/delete`: deletes a category, which has to
/// be empty.
const deleteMenuCategory = Endpoint<MenuEntryIdRequest, EmptyPayload>.post(
  '/api/v1/menu/categories/delete',
  decodeRequest: MenuEntryIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/options/availability`: marks an option, such as oat milk,
/// as sold out, or as available again. Everyone who is signed in can do this.
const setMenuOptionAvailability =
    Endpoint<SetAvailabilityRequest, EmptyPayload>.post(
      '/api/v1/menu/options/availability',
      decodeRequest: SetAvailabilityRequest.fromJson,
      encodeRequest: _encodeAvailability,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/menu/options/save`: adds or changes a group of options.
const saveOptionGroup = Endpoint<SaveOptionGroupRequest, EmptyPayload>.post(
  '/api/v1/menu/options/save',
  decodeRequest: SaveOptionGroupRequest.fromJson,
  encodeRequest: _encodeGroup,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/options/delete`: deletes a group with its options. Items
/// that had it stay on the menu without that choice.
const deleteOptionGroup = Endpoint<MenuEntryIdRequest, EmptyPayload>.post(
  '/api/v1/menu/options/delete',
  decodeRequest: MenuEntryIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/menu/import`: looks at a menu from a spreadsheet, and imports
/// it once an admin has accepted what that does. The answer says if it did.
const importMenu = Endpoint<MenuImportRequest, MenuImportResult>.post(
  '/api/v1/menu/import',
  decodeRequest: MenuImportRequest.fromJson,
  encodeRequest: _encodeImport,
  decodeResponse: MenuImportResult.fromJson,
  encodeResponse: _encodeImportResult,
);

Map<String, Object?> _encodeImport(MenuImportRequest value) => value.toJson();

Map<String, Object?> _encodeImportResult(MenuImportResult value) =>
    value.toJson();

Map<String, Object?> _encodeGroup(SaveOptionGroupRequest value) =>
    value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeAvailability(SetAvailabilityRequest value) =>
    value.toJson();

Map<String, Object?> _encodeItem(SaveMenuItemRequest value) => value.toJson();

Map<String, Object?> _encodeMove(MoveMenuEntryRequest value) => value.toJson();

Map<String, Object?> _encodeId(MenuEntryIdRequest value) => value.toJson();

Map<String, Object?> _encodeCategory(SaveMenuCategoryRequest value) =>
    value.toJson();
