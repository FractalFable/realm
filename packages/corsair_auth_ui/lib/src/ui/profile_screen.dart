import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/player_auth_cubit.dart';
import '../cubit/player_auth_state.dart';
import 'auth_validation.dart';
import 'change_password_card.dart';
import 'player_avatar_badge.dart';

/// Displays the signed-in Corsair player's profile, ratings, record, editable
/// handle and avatar seed form, and one-tap Sign Out action.
///
/// Expects a [PlayerAuthCubit] above it in the widget tree.
class CorsairProfileScreen extends StatefulWidget {
  /// Creates a Corsair player profile screen.
  const CorsairProfileScreen({super.key, this.confirmSignOut});

  /// Asks, if there is a reason to, before the player signs out. Without it, or
  /// when it returns `true`, they do.
  final Future<bool> Function()? confirmSignOut;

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

  Future<void> _signOut() async {
    final cubit = context.read<PlayerAuthCubit>();
    if (await widget.confirmSignOut?.call() ?? true) {
      await cubit.signOut();
    }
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
  Widget build(BuildContext context) => RealmPage(
    child: SafeArea(
      child: BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
        builder: (context, state) => switch (state) {
          PlayerAuthLoading() => const Center(
            child: RealmSpinner(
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
                style: context.texts.name,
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
    final colors = context.colors;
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
                  RealmCard(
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
                                        style: context.texts.heading,
                                        overflow: .ellipsis,
                                      ),
                                    ),
                                    Text(
                                      state.session.email,
                                      style: context.texts.body.copyWith(
                                        color: colors.ink,
                                      ),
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
                  RealmCard(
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
                                style: context.texts.heading,
                              ),
                            ),
                            Semantics(
                              identifier: 'corsair_profile_handle_field',
                              label: 'Player handle',
                              child: RealmTextField(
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
                                label: 'Player handle',
                                helper:
                                    '$minHandleLength–$maxHandleLength '
                                    'characters',
                              ),
                            ),
                            Semantics(
                              identifier: 'corsair_profile_avatar_seed_field',
                              label: 'Avatar seed',
                              child: RealmTextField(
                                key: const ValueKey(
                                  'corsair_profile_avatar_seed_field',
                                ),
                                controller: _seedController,
                                enabled: !isSaving,
                                keyboardType: .number,
                                textInputAction: .done,
                                validator: validateAvatarSeed,
                                onChanged: _onSeedTextChanged,
                                onSubmitted: (_) => _saveProfile(),
                                label: 'Avatar seed',
                                helper:
                                    'Pick a preset badge below or enter a '
                                    'number',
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
                                    color: colors.dangerSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      error,
                                      style: context.texts.body.copyWith(
                                        color: colors.onDangerSoft,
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
                                    color: colors.leafSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      success,
                                      style: context.texts.body.copyWith(
                                        color: colors.onLeafSoft,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Semantics(
                              identifier: 'corsair_profile_save_button',
                              child: RealmButton(
                                key: const ValueKey(
                                  'corsair_profile_save_button',
                                ),
                                onPressed: isSaving ? null : _saveProfile,
                                child: isSaving
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: RealmSpinner(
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
                  ChangePasswordCard(
                    key: ValueKey('password ${profile.accountId}'),
                    email: state.session.email,
                    padding: cardPadding,
                  ),
                  Semantics(
                    identifier: 'corsair_profile_sign_out_button',
                    child: RealmButton.outline(
                      key: const ValueKey('corsair_profile_sign_out_button'),
                      onPressed: isSaving ? null : () => unawaited(_signOut()),
                      icon: const Icon(RealmIcons.signOut),
                      child: const Text('Sign Out'),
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
    final colors = context.colors;
    return Semantics(
      label: '$label: $value',
      child: DecoratedBox(
        key: tileKey,
        decoration: BoxDecoration(
          color: colors.sunken,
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
                style: context.texts.small.copyWith(color: colors.ink),
              ),
              Text(
                value,
                style: context.texts.name.copyWith(color: colors.ink),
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
    final colors = context.colors;
    return MergeSemantics(
      child: Semantics(
        label: 'Select avatar seed $seed',
        child: RealmPressable(
          key: ValueKey('corsair_profile_avatar_seed_$seed'),
          corners: BorderRadius.circular(28),
          selected: selected,
          onPressed: enabled ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: .circle,
                border: Border.all(
                  color: selected ? colors.brand : colors.line,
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
      ),
    );
  }
}
