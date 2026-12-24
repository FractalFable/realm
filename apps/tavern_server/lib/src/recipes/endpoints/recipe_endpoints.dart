import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/recipe_service.dart';

/// Registers the routes for recipes. All staff can read them, and admins change
/// them.
void registerRecipeEndpoints(
  RelicApp app,
  RecipeService recipes,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handleAs(
      getRecipes,
      SessionAuthenticator.anyone(auth),
      (_, _, _) async => Ok(await recipes.load()),
    )
    ..handleAs(
      saveRecipe,
      admin,
      (_, _, body) async =>
          (await recipes.save(body)).map((_) => const EmptyPayload()),
      // The longest recipe has 27,000 characters of up to 4 bytes each.
      maxBodyBytes: 256 * 1024,
    )
    ..handleAs(
      deleteRecipe,
      admin,
      (_, _, body) async =>
          (await recipes.delete(body.id)).map((_) => const EmptyPayload()),
    );
}
