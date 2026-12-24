import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/player_auth_cubit.dart';
import '../cubit/player_auth_state.dart';
import 'auth_validation.dart';
import 'player_avatar_badge.dart';

/// Displays the signed-in Corsair player's profile, ratings, record, editable
/// handle and avatar seed form, and one-tap Sign Out action.
///
/// Expects a [PlayerAuthCubit] above it in the widget tree.
class CorsairProfileScreen extends StatefulWidget {
  /// Creates a Corsair player profile screen.
  const CorsairProfileScreen({super.key});

  @override
  State<CorsairProfileScreen> createState() => _CorsairProfileScreenState();
}

class _CorsairProfileScreenState extends State<CorsairProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _handleController = TextEditingController();
  final _seedController = TextEditingController();

  String? _syncedAccountId;
  String? _syncedHandle;
  int? _syncedAvatarSeed;
  int _previewSeed = 1;

  @override
  void dispose() {
    _handleController.dispose();
    _seedController.dispose();
    super.dispose();
  }

  void _syncFromProfile(PlayerProfileDto profile) {
    final accountChanged = _syncedAccountId != profile.accountId;
    final profileChanged =
        _syncedHandle != profile.handle ||
        _syncedAvatarSeed != profile.avatarSeed;
    if (!accountChanged && !profileChanged) {
      return;
    }
    _syncedAccountId = profile.accountId;
    _syncedHandle = profile.handle;
    _syncedAvatarSeed = profile.avatarSeed;
    _handleController.text = profile.handle;
    _seedController.text = '${profile.avatarSeed}';
    _previewSeed = profile.avatarSeed;
  }

  void _selectSeed(int seed) {
    setState(() {
      _previewSeed = seed;
      _seedController.text = '$seed';
    });
    context.read<PlayerAuthCubit>().clearMessages();
  }

  void _onSeedTextChanged(String text) {
    final parsed = int.tryParse(text.trim());
    if (parsed != null && parsed >= 0 && parsed != _previewSeed) {
      setState(() => _previewSeed = parsed);
    }
    context.read<PlayerAuthCubit>().clearMessages();
  }

  void _saveProfile() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final seed = int.parse(_seedController.text.trim());
    unawaited(
      context.read<PlayerAuthCubit>().updateProfile(
        handle: _handleController.text,
        avatarSeed: seed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
        builder: (context, state) => switch (state) {
          PlayerAuthLoading() => const Center(
            child: CircularProgressIndicator(
              key: ValueKey('corsair_profile_loading'),
              semanticsLabel: 'Loading player profile',
            ),
          ),
          PlayerAuthSignedOut() => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'You are signed out.',
                key: const ValueKey('corsair_profile_signed_out'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          final PlayerAuthSignedIn signedIn => _buildSignedIn(
            context,
            signedIn,
          ),
        },
      ),
    ),
  );

  Widget _buildSignedIn(BuildContext context, PlayerAuthSignedIn state) {
    _syncFromProfile(state.profile);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = state.profile;
    final isSaving = state.savingProfile;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isExpanded = constraints.maxWidth >= 600;
        final outerPadding = isExpanded ? 32.0 : 16.0;
        final cardPadding = isExpanded ? 24.0 : 16.0;

        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(outerPadding),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  Card(
                    child: Padding(
                      padding: EdgeInsets.all(cardPadding),
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 16,
                        children: [
                          Row(
                            spacing: 16,
                            children: [
                              PlayerAvatarBadge(
                                key: const ValueKey(
                                  'corsair_profile_avatar_badge',
                                ),
                                avatarSeed: _previewSeed,
                                size: 64,
                                semanticsLabel:
                                    'Avatar badge for ${profile.handle}, '
                                    'seed $_previewSeed',
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: .start,
                                  spacing: 4,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        profile.handle,
                                        key: const ValueKey(
                                          'corsair_profile_handle_heading',
                                        ),
                                        style: theme.textTheme.headlineSmall,
                                        overflow: .ellipsis,
                                      ),
                                    ),
                                    Text(
                                      state.session.email,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: scheme.onSurface),
                                      overflow: .ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          _StatsGrid(isExpanded: isExpanded, profile: profile),
                        ],
                      ),
                    ),
                  ),
                  Card(
                    child: Padding(
                      padding: EdgeInsets.all(cardPadding),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: .stretch,
                          spacing: 16,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'Edit Profile',
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            Semantics(
                              identifier: 'corsair_profile_handle_field',
                              label: 'Player handle',
                              child: TextFormField(
                                key: const ValueKey(
                                  'corsair_profile_handle_field',
                                ),
                                controller: _handleController,
                                enabled: !isSaving,
                                textInputAction: .next,
                                validator: validatePlayerHandle,
                                onChanged: (_) => context
                                    .read<PlayerAuthCubit>()
                                    .clearMessages(),
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: 'Player handle',
                                  helperText:
                                      '$minHandleLength–$maxHandleLength '
                                      'characters',
                                ),
                              ),
                            ),
                            Semantics(
                              identifier: 'corsair_profile_avatar_seed_field',
                              label: 'Avatar seed',
                              child: TextFormField(
                                key: const ValueKey(
                                  'corsair_profile_avatar_seed_field',
                                ),
                                controller: _seedController,
                                enabled: !isSaving,
                                keyboardType: .number,
                                textInputAction: .done,
                                validator: validateAvatarSeed,
                                onChanged: _onSeedTextChanged,
                                onFieldSubmitted: (_) => _saveProfile(),
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  labelText: 'Avatar seed',
                                  helperText:
                                      'Pick a preset badge below or enter a '
                                      'number',
                                ),
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final seed
                                    in PlayerAvatarBadge.presetSeeds)
                                  _SeedChoiceButton(
                                    seed: seed,
                                    selected: _previewSeed == seed,
                                    enabled: !isSaving,
                                    onPressed: () => _selectSeed(seed),
                                  ),
                              ],
                            ),
                            if (state.errorMessage case final error?)
                              Semantics(
                                liveRegion: true,
                                child: DecoratedBox(
                                  key: const ValueKey(
                                    'corsair_profile_error_banner',
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      error,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: scheme.onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            if (state.successMessage case final success?)
                              Semantics(
                                liveRegion: true,
                                child: DecoratedBox(
                                  key: const ValueKey(
                                    'corsair_profile_success_banner',
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      success,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: scheme.onSecondaryContainer,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            Semantics(
                              identifier: 'corsair_profile_save_button',
                              child: FilledButton(
                                key: const ValueKey(
                                  'corsair_profile_save_button',
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: isSaving ? null : _saveProfile,
                                child: isSaving
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          semanticsLabel: 'Saving profile',
                                        ),
                                      )
                                    : const Text('Save Profile'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    identifier: 'corsair_profile_sign_out_button',
                    child: OutlinedButton.icon(
                      key: const ValueKey('corsair_profile_sign_out_button'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: isSaving
                          ? null
                          : () => unawaited(
                              context.read<PlayerAuthCubit>().signOut(),
                            ),
                      icon: const Icon(Icons.logout_outlined),
                      label: const Text('Sign Out'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.isExpanded, required this.profile});

  final bool isExpanded;
  final PlayerProfileDto profile;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _StatTile(
        tileKey: const ValueKey('corsair_profile_casual_mmr'),
        label: 'Casual MMR',
        value: '${profile.mmrCasual}',
      ),
      _StatTile(
        tileKey: const ValueKey('corsair_profile_ranked_mmr'),
        label: 'Ranked MMR',
        value: '${profile.mmrRanked}',
      ),
      _StatTile(
        tileKey: const ValueKey('corsair_profile_record'),
        label: 'Wins / Losses',
        value: '${profile.wins}W – ${profile.losses}L',
      ),
    ];

    if (isExpanded) {
      return Row(
        spacing: 12,
        children: [for (final tile in tiles) Expanded(child: tile)],
      );
    }

    return Column(crossAxisAlignment: .stretch, spacing: 8, children: tiles);
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.tileKey,
    required this.label,
    required this.value,
  });

  final Key tileKey;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: '$label: $value',
      child: DecoratedBox(
        key: tileKey,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 4,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeedChoiceButton extends StatelessWidget {
  const _SeedChoiceButton({
    required this.seed,
    required this.selected,
    required this.enabled,
    required this.onPressed,
  });

  final int seed;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Select avatar seed $seed',
      child: InkWell(
        key: ValueKey('corsair_profile_avatar_seed_$seed'),
        borderRadius: BorderRadius.circular(28),
        onTap: enabled ? onPressed : null,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: .circle,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 2.5 : 1,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: PlayerAvatarBadge(
                avatarSeed: seed,
                size: 40,
                semanticsLabel: 'Avatar preset $seed',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
