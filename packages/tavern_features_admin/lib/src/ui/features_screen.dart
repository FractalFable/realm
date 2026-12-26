import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/features_cubit.dart';
import 'feature_dialog.dart';
import 'features_strings.dart';

/// A switch for each optional part of Tavern.
class FeaturesScreen extends StatelessWidget {
  /// Creates the screen. It needs a [FeaturesCubit] above it.
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = FeaturesStrings.of(context);
    final cubit = context.watch<FeaturesCubit>();
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          strings.title,
                          style: context.texts.heading,
                        ),
                      ),
                    ),
                    featuresControl(
                      'refresh_button',
                      (key) => RealmIconButton(
                        key: key,
                        tooltip: strings.refresh,
                        icon: const Icon(RealmIcons.refresh),
                        onPressed: cubit.load,
                      ),
                    ),
                  ],
                ),
                ...switch (cubit.state) {
                  FeaturesLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: RealmSpinner(semanticsLabel: strings.loading),
                      ),
                    ),
                  ],
                  FeaturesFailure(:final error) => [
                    Text(strings.explain(error)),
                    Align(
                      alignment: .centerStart,
                      child: featuresControl(
                        'retry_button',
                        (key) => RealmButton(
                          key: key,
                          onPressed: cubit.load,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  final FeaturesReady state => [
                    Text(strings.intro),
                    for (final feature in TavernFeature.values)
                      _FeatureCard(
                        key: ValueKey(feature),
                        feature: feature,
                        state: state,
                      ),
                    const SizedBox(height: 16),
                  ],
                },
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.feature, required this.state, super.key});

  final TavernFeature feature;
  final FeaturesReady state;

  @override
  Widget build(BuildContext context) {
    final strings = FeaturesStrings.of(context);
    final features = state.features;
    final missing = strings.needs(features.needOf(feature));
    final isIdle = state.changing == null;
    final isOn = switch (state.changing) {
      // It shows already what it will be.
      ChangeFeatureRequest(feature: final changing, :final isOn)
          when changing == feature =>
        isOn,
      _ => features.isOn(feature),
    };
    final details = switch (feature) {
      .takeaway ||
      .reservations ||
      .lateChecklists ||
      .happyHour => features.timeZone,
      .weather => switch (features.weatherPlace) {
        null => null,
        final place =>
          '${place.text} · ${strings.sourceName(features.weatherSource)}',
      },
      _ => null,
    };
    return RealmCard(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          featuresControl(
            '${feature.name}_switch',
            (key) => RealmSwitchTile(
              key: key,
              title: Text(strings.names[feature]!),
              subtitle: Text(
                [strings.descriptions[feature]!, ?missing].join(' '),
              ),
              value: isOn,
              onChanged: isIdle && missing == null
                  ? (isOn) => unawaited(_switch(context, isOn: isOn))
                  : null,
            ),
          ),
          if (features.isOn(feature) && details != null)
            RealmTile(
              title: Text(details),
              trailing: featuresControl(
                '${feature.name}_change_button',
                (key) => RealmButton.quiet(
                  key: key,
                  onPressed: isIdle ? () => unawaited(_ask(context)) : null,
                  child: Text(strings.change),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _switch(BuildContext context, {required bool isOn}) async {
    if (isOn && state.features.needOf(feature) != null) {
      return await _ask(context);
    }
    final strings = FeaturesStrings.of(context);
    final toasts = RealmToasts.of(context);
    final error = await context.read<FeaturesCubit>().change(
      ChangeFeatureRequest(feature: feature, isOn: isOn),
    );
    if (error != null && !isRefusal(error)) {
      toasts.show(strings.explain(error));
    }
  }

  /// Asks for what the feature needs to know.
  Future<void> _ask(BuildContext context) {
    // Before, because the form can outlast this card.
    final send = context.read<FeaturesCubit>().change;
    return showRealmDialog(
      context: context,
      canDismiss: false, // A stray tap would lose what is typed.
      builder: (_) =>
          FeatureDialog(feature: feature, features: state.features, send: send),
    );
  }
}
