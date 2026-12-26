import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/activity_cubit.dart';
import 'activity_strings.dart';

/// Gives a control the same name for tests and for the browser.
Widget _control(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_activity_$id',
  child: build(ValueKey('tavern_activity_$id')),
);

/// What staff did, the newest first. Needs an [ActivityCubit] above it.
class ActivityScreen extends StatelessWidget {
  /// Creates the screen.
  const ActivityScreen({super.key, this.clock = DateTime.now});

  /// Tells the time at the venue.
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final strings = ActivityStrings.of(context);
    final state = context.watch<ActivityCubit>().state;
    final parts = [
      _header(context, strings),
      const SizedBox(height: 8),
      _Filters(state: state, strings: strings),
      const SizedBox(height: 16),
      ...switch (state) {
        ActivityLoading() => [
          Padding(
            padding: const EdgeInsets.all(48),
            child: Center(child: RealmSpinner(semanticsLabel: strings.loading)),
          ),
        ],
        ActivityFailure(:final error) => [
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(strings.explain(error), textAlign: .center),
          ),
          const SizedBox(height: 16),
          Center(
            child: _control(
              'retry_button',
              (key) => RealmButton(
                key: key,
                onPressed: context.read<ActivityCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ),
        ],
        final ActivityReady ready => _log(context, strings, ready),
      },
    ];
    // The log can get long, so only what is on the screen is built.
    return ListView.builder(
      itemCount: parts.length,
      itemBuilder: (_, index) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SizedBox(width: .infinity, child: parts[index]),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ActivityStrings strings) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(strings.title, style: context.texts.heading),
        ),
      ),
      _control(
        'refresh_button',
        (key) => RealmIconButton(
          key: key,
          tooltip: strings.refresh,
          icon: const Icon(RealmIcons.refresh),
          onPressed: () => unawaited(
            _tell(context, strings, context.read<ActivityCubit>().refresh()),
          ),
        ),
      ),
    ],
  );

  List<Widget> _log(
    BuildContext context,
    ActivityStrings strings,
    ActivityReady ready,
  ) {
    final now = clock();
    String? day;
    return [
      if (ready.entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            ready.filter == (group: null, accountId: null)
                ? strings.nothingYet
                : strings.nothingFound,
            key: const ValueKey('tavern_activity_empty'),
            textAlign: .center,
          ),
        ),
      for (final entry in ready.entries) ...[
        if (strings.day(entry.at.toLocal(), now) case final name
            when name != day)
          Padding(
            padding: EdgeInsets.only(top: day == null ? 0 : 16, bottom: 8),
            child: Semantics(
              header: true,
              child: Text(day = name, style: context.texts.name),
            ),
          ),
        _Entry(key: ValueKey(entry.id), entry: entry, strings: strings),
      ],
      if (ready.next != null)
        Center(
          child: ready.isLoadingMore
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: RealmSpinner(semanticsLabel: strings.loading),
                )
              : _control(
                  'more_button',
                  (key) => RealmButton.quiet(
                    key: key,
                    onPressed: () => unawaited(
                      _tell(
                        context,
                        strings,
                        context.read<ActivityCubit>().loadMore(),
                      ),
                    ),
                    child: Text(strings.older),
                  ),
                ),
        ),
      const SizedBox(height: 16),
      Text(
        strings.explanation,
        key: const ValueKey('tavern_activity_explanation'),
        style: context.texts.small,
      ),
    ];
  }

  static Future<void> _tell(
    BuildContext context,
    ActivityStrings strings,
    Future<ApiError?> fetch,
  ) async {
    final toasts = RealmToasts.of(context);
    if (await fetch case final error?) {
      toasts.show(strings.explain(error));
    }
  }
}

/// Picks whose activity to show, and which.
class _Filters extends StatelessWidget {
  const _Filters({required this.state, required this.strings});

  final ActivityState state;
  final ActivityStrings strings;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ActivityCubit>();
    final filter = state.filter;
    final person = _control(
      'person_field',
      (key) => RealmSelect<String?>(
        key: key,
        label: strings.person,
        value: filter.accountId,
        options: [
          for (final (id, name) in [
            (null, strings.everyone),
            for (final ActivityPersonDto(:accountId, :name) in state.people)
              (accountId, name),
          ])
            RealmOption(
              value: id,
              key: ValueKey('tavern_activity_person_${id ?? 'all'}'),
              identifier: 'tavern_activity_person_${id ?? 'all'}',
              child: Text(name),
            ),
        ],
        onChanged: (id) =>
            unawaited(cubit.show((group: filter.group, accountId: id))),
      ),
    );
    final group = _control(
      'group_field',
      (key) => RealmSelect<ActivityGroup?>(
        key: key,
        label: strings.group,
        value: filter.group,
        options: [
          for (final (group, name) in [
            (null, strings.everything),
            for (final group in ActivityGroup.values)
              (group, strings.groups[group]!),
          ])
            RealmOption(
              value: group,
              key: ValueKey('tavern_activity_group_${group?.name ?? 'all'}'),
              identifier: 'tavern_activity_group_${group?.name ?? 'all'}',
              child: Text(name),
            ),
        ],
        onChanged: (group) =>
            unawaited(cubit.show((group: group, accountId: filter.accountId))),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth < MediaQuery.textScalerOf(context).scale(480)
          ? Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [person, group],
            )
          : Row(
              crossAxisAlignment: .start,
              spacing: 16,
              children: [
                Expanded(child: person),
                Expanded(child: group),
              ],
            ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.strings, super.key});

  final ActivityDto entry;
  final ActivityStrings strings;

  static IconData _icon(ActivityKind kind) => switch (kind.group) {
    .discounts => RealmIcons.coins,
    .removals => RealmIcons.minusCircle,
    .money => RealmIcons.arrowCounterClockwise,
    .stock => RealmIcons.package,
    .keys => RealmIcons.key,
    .menu => RealmIcons.forkKnife,
    .settings => RealmIcons.settings,
    .staff => RealmIcons.user,
  };

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final amount = strings.amount(entry);
    final what = Text(strings.what(entry), style: texts.name);
    final price = amount == null ? null : Text(amount, style: texts.name);
    // Large text leaves no room for both in one line.
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    return MergeSemantics(
      child: RealmCard(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Icon(_icon(entry.kind), color: context.colors.brand),
            Expanded(
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 4,
                children: [
                  if (isLarge) ...[
                    what,
                    ?price,
                  ] else
                    Row(
                      crossAxisAlignment: .start,
                      spacing: 12,
                      children: [
                        Expanded(child: what),
                        ?price,
                      ],
                    ),
                  for (final line in strings.details(entry)) Text(line),
                  Text(
                    '${entry.by ?? strings.unknownPerson}, '
                    '${strings.time(entry.at.toLocal())}',
                    style: texts.small,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
