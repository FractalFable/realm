import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/hours_admin_cubit.dart';
import 'hours_admin_strings.dart';
import 'hours_controls.dart';
import 'special_days_section.dart';
import 'week_section.dart';

/// When the venue is open: a normal week, and the days that differ.
class HoursAdminScreen extends StatelessWidget {
  /// Creates the screen. It needs a [HoursAdminCubit] above it.
  const HoursAdminScreen({super.key, this.clock = DateTime.now});

  /// Tells the time.
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final strings = HoursAdminStrings.of(context);
    final cubit = context.watch<HoursAdminCubit>();
    final texts = context.texts;
    final now = clock();
    Widget heading(String text, TextStyle? style) =>
        Semantics(header: true, child: Text(text, style: style));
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
                    Expanded(child: heading(strings.title, texts.heading)),
                    hoursControl(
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
                  HoursAdminLoading() => [
                    Padding(
                      padding: const EdgeInsets.all(48),
                      child: Center(
                        child: RealmSpinner(semanticsLabel: strings.loading),
                      ),
                    ),
                  ],
                  HoursAdminFailure(:final error) => [
                    Text(strings.explain(error)),
                    Align(
                      alignment: .centerStart,
                      child: hoursControl(
                        'retry_button',
                        (key) => RealmButton(
                          key: key,
                          onPressed: cubit.load,
                          child: Text(strings.retry),
                        ),
                      ),
                    ),
                  ],
                  HoursAdminReady(:final hours) => [
                    heading(strings.week, texts.name),
                    WeekSection(hours: hours),
                    const SizedBox(height: 8),
                    heading(strings.specialDays, texts.name),
                    SpecialDaysSection(
                      hours: hours,
                      today: DateTime.utc(now.year, now.month, now.day),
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
