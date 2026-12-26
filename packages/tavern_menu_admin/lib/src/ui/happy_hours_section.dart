import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/happy_hours_cubit.dart';
import '../cubit/menu_admin_cubit.dart';
import 'happy_hour_dialog.dart';
import 'happy_hour_strings.dart';
import 'menu_admin_controls.dart';
import 'menu_admin_strings.dart';
import 'menu_dialogs.dart';

/// Where admins say when things on the menu cost less.
///
/// Needs a [MenuAdminCubit] above it.
class HappyHoursSection extends StatelessWidget {
  /// Creates the section for the categories of [menu].
  const HappyHoursSection({required this.menu, super.key});

  /// Has the categories.
  final MenuDto menu;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) {
      final menu = context.read<MenuAdminCubit>();
      final happyHours = HappyHoursCubit(
        menu.repository,
        onRefused: menu.onRefused,
        // Things can cost less from this moment.
        onChanged: () => unawaited(menu.refresh()),
      );
      unawaited(happyHours.load());
      return happyHours;
    },
    child: BlocBuilder<HappyHoursCubit, HappyHoursState>(builder: _build),
  );

  Widget _build(BuildContext context, HappyHoursState state) {
    final strings = HappyHourStrings.of(context);
    final common = MenuAdminStrings.of(context);
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 32),
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text(strings.title, style: texts.heading),
            ),
            if (state?.isOk ?? false)
              Semantics(
                identifier: 'tavern_menu_admin_add_happy_hour_button',
                child: RealmButton.soft(
                  key: const ValueKey(
                    'tavern_menu_admin_add_happy_hour_button',
                  ),
                  icon: const Icon(RealmIcons.add),
                  child: Text(strings.add),
                  onPressed: () =>
                      unawaited(editHappyHour(context, menu: menu)),
                ),
              ),
          ],
        ),
        Text(strings.hint),
        const SizedBox(height: 8),
        ...switch (state) {
          null => [Center(child: RealmSpinner(semanticsLabel: common.loading))],
          Err(:final error) => [
            Text(common.explain(error)),
            Align(
              alignment: .centerLeft,
              child: Semantics(
                identifier: 'tavern_menu_admin_happy_hours_retry_button',
                child: RealmButton.quiet(
                  key: const ValueKey(
                    'tavern_menu_admin_happy_hours_retry_button',
                  ),
                  onPressed: () =>
                      unawaited(context.read<HappyHoursCubit>().load()),
                  child: Text(common.retry),
                ),
              ),
            ),
          ],
          Ok(value: HappyHoursDto(:final isOn, :final happyHours)) => [
            if (!isOn && happyHours.isNotEmpty)
              Text(
                strings.isOff,
                key: const ValueKey('tavern_menu_admin_happy_hours_off'),
                style: TextStyle(color: colors.danger),
              ),
            for (final happyHour in happyHours)
              RealmTile(
                key: ValueKey('happy hour ${happyHour.id}'),
                title: Text(strings.when(happyHour)),
                subtitle: Text(strings.whatOff(happyHour, menu)),
                trailing: ActionMenu(
                  id: 'happy_hour_menu_${happyHour.id}',
                  name: strings.when(happyHour),
                  actions: {.edit: strings.edit, .delete: common.delete},
                  onSelected: (action) =>
                      unawaited(_act(context, happyHour, action)),
                ),
              ),
          ],
        },
      ],
    );
  }

  Future<void> _act(
    BuildContext context,
    HappyHourDto happyHour,
    MenuAction action,
  ) async {
    if (action != .delete) {
      await editHappyHour(context, menu: menu, happyHour: happyHour);
      return;
    }
    final strings = HappyHourStrings.of(context);
    final cubit = context.read<HappyHoursCubit>();
    if (await confirmDelete(
          context,
          name: strings.when(happyHour),
          text: strings.deleteQuestion,
        ) &&
        context.mounted) {
      await tell(context, cubit.delete(happyHour.id!));
    }
  }
}
