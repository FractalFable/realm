import 'package:realm_protocol/realm_protocol.dart';

import 'menu.dart';

/// `GET /api/v1/menu`: the public guest menu, including sold-out items.
const getMenu = Endpoint<EmptyPayload, MenuDto>.get(
  '/api/v1/menu',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: MenuDto.fromJson,
  encodeResponse: _encodeMenu,
  requiresAuth: false,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeMenu(MenuDto value) => value.toJson();
