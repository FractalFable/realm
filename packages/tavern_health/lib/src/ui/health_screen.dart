import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/health_cubit.dart';
import 'health_strings.dart';

/// Whether the server and what it depends on are working. Needs a [HealthCubit]
/// above it.
class HealthScreen extends StatelessWidget {
  /// Creates the screen.
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = HealthStrings.of(context);
    final cubit = context.watch<HealthCubit>();
    final RealmStyle(:texts) = RealmStyle.of(context);
    return ListView(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(strings.title, style: texts.heading),
                      ),
                    ),
                    Semantics(
                      identifier: 'tavern_health_refresh_button',
                      child: RealmIconButton(
                        key: const ValueKey('tavern_health_refresh_button'),
                        tooltip: strings.refresh,
                        icon: const Icon(RealmIcons.refresh),
                        onPressed: cubit.load,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...switch (cubit.state) {
                  HealthLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: RealmSpinner(semanticsLabel: strings.loading),
                      ),
                    ),
                  ],
                  HealthFailure(:final error) => [
                    RealmCard(
                      child: _Row(
                        id: 'failure',
                        look: .bad,
                        title: strings.server,
                        lines: [strings.explain(error)],
                      ),
                    ),
                  ],
                  HealthReady(:final health) => _report(
                    context,
                    strings,
                    health,
                  ),
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  static List<Widget> _report(
    BuildContext context,
    HealthStrings strings,
    ServerHealthDto health,
  ) {
    final RealmStyle(:texts) = RealmStyle.of(context);
    // The device's clock may be wrong.
    Duration since(DateTime time) => health.checkedAt.difference(time);
    final isSlow = health.databaseDelay >= const Duration(seconds: 1);
    final isOverdue = isBackupOverdue(
      health.lastBackupAt,
      now: health.checkedAt,
    );
    final own = [
      _Row(
        id: 'server',
        look: .good,
        title: strings.server,
        lines: [strings.runningFor(since(health.startedAt))],
      ),
      _Row(
        id: 'database',
        look: isSlow ? .bad : .good,
        title: strings.database,
        lines: [
          if (isSlow) strings.slow,
          strings.databaseFacts(health.databaseDelay, health.databaseBytes),
        ],
      ),
      _Row(
        id: 'backup',
        look: isOverdue ? .bad : .good,
        title: strings.backup,
        lines: switch (health.lastBackupAt) {
          null => [strings.noBackup],
          final time => [
            strings.lastBackup(since(time)),
            if (isOverdue) strings.oldBackup,
          ],
        },
      ),
    ];
    final outside = [
      for (final service in health.services) _service(strings, service, since),
    ];
    final problems = [
      ...own,
      ...outside,
    ].where((row) => row.look == .bad).length;
    final checkedAt = health.checkedAt.toLocal();
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          problems == 0 ? strings.noProblems : strings.attention(problems),
          key: const ValueKey('tavern_health_summary'),
          style: texts.name,
        ),
      ),
      Text(strings.checkedAt(_clock(checkedAt)), style: texts.small),
      const SizedBox(height: 8),
      RealmCard(child: Column(children: own)),
      const SizedBox(height: 16),
      Semantics(header: true, child: Text(strings.outside, style: texts.name)),
      Text(strings.outsideHint, style: texts.small),
      const SizedBox(height: 8),
      RealmCard(child: Column(children: outside)),
    ];
  }

  static _Row _service(
    HealthStrings strings,
    ServiceHealthDto service,
    Duration Function(DateTime time) since,
  ) => _Row(
    id: service.service.name,
    look: switch (service) {
      ServiceHealthDto(problem: _?) => .bad,
      ServiceHealthDto(workedAt: _?) => .good,
      _ => .unknown,
    },
    title: strings.services[service.service]!,
    lines: [
      if (!service.isOn)
        strings.off
      else if (service.problem case final problem?) ...[
        strings.problems[problem]!,
        ?service.detail,
        if (service.failedAt case final time?) strings.failed(since(time)),
      ],
      if (service.workedAt case final time?)
        strings.worked(since(time))
      else if (service.isOn && service.problem == null)
        strings.unused,
    ],
  );
}

enum _Look { good, bad, unknown }

/// One thing, and how it is doing.
class _Row extends StatelessWidget {
  const _Row({
    required this.id,
    required this.look,
    required this.title,
    required this.lines,
  });

  final String id;
  final _Look look;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors) = RealmStyle.of(context);
    final (icon, color) = switch (look) {
      .good => (RealmIcons.checkCircle, colors.brand),
      .bad => (RealmIcons.warningCircle, colors.danger),
      .unknown => (RealmIcons.minusCircle, colors.inkSoft),
    };
    return Semantics(
      identifier: 'tavern_health_$id',
      child: MergeSemantics(
        child: RealmTile(
          key: ValueKey('tavern_health_$id'),
          leading: Icon(icon, color: color),
          title: Text(title),
          subtitle: Text(lines.join('\n')),
        ),
      ),
    );
  }
}

String _clock(DateTime time) => [
  time.hour,
  time.minute,
].map((number) => '$number'.padLeft(2, '0')).join(':');
