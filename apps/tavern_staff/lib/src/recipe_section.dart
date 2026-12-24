import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

/// The recipes. Everyone reads them, and admins write them.
class RecipeSection extends StatelessWidget {
  /// Creates the section. It needs a [RecipeRepository] above it.
  const RecipeSection({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final recipes = RecipesCubit(
          context.read<RecipeRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(recipes.load());
        return recipes;
      },
      child: BlocSelector<SessionCubit, SessionState, bool>(
        selector: (state) => state is SignedIn && state.session.role == .admin,
        builder: (_, isAdmin) => RecipesScreen(isAdmin: isAdmin),
      ),
    );
  }
}
