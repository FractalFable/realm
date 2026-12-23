import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/staff_list_cubit.dart';
import 'invite_dialog.dart';
import 'staff_dialogs.dart';
import 'staff_strings.dart';

/// Everyone who works at the venue, for admins to change.
///
/// Needs a [StaffListCubit] above it.
class StaffAdminScreen extends StatelessWidget {
  /// Creates a screen for the admin with the account [ownId].
  const StaffAdminScreen({
    required this.ownId,
    required this.inviteLink,
    required this.onOwnNameChanged,
    required this.onIdleLimitChanged,
    super.key,
  });

  /// The admin's own account. They cannot lock themselves out here.
  final String ownId;

  /// Makes the link that opens the invite screen with a token.
  final Uri Function(String token) inviteLink;

  /// Called after the admin has changed their own name.
  final VoidCallback onOwnNameChanged;

  /// Called after the admin has changed when unused sessions end.
  final VoidCallback onIdleLimitChanged;

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    return switch (context.watch<StaffListCubit>().state) {
      StaffListLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      StaffListFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            Semantics(
              identifier: 'tavern_staff_admin_retry_button',
              child: FilledButton(
                key: const ValueKey('tavern_staff_admin_retry_button'),
                onPressed: context.read<StaffListCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      StaffListReady(:final list) => ListView(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  _header(context, strings),
                  const SizedBox(height: 8),
                  for (final member in list.members)
                    _MemberTile(
                      member: member,
                      isOwn: member.accountId == ownId,
                      onSelected: (action) => _act(context, member, action),
                    ),
                  const Divider(),
                  _idleLimit(context, strings, list.idleMinutes),
                ],
              ),
            ),
          ),
        ],
      ),
    };
  }

  Widget _header(BuildContext context, StaffStrings strings) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(
          strings.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      Semantics(
        identifier: 'tavern_staff_admin_add_button',
        child: FilledButton.icon(
          key: const ValueKey('tavern_staff_admin_add_button'),
          icon: const Icon(Icons.person_add_outlined),
          label: Text(strings.add),
          onPressed: () => _add(context),
        ),
      ),
    ],
  );

  Widget _idleLimit(BuildContext context, StaffStrings strings, int minutes) =>
      ListTile(
        contentPadding: .zero,
        title: Text(strings.idleTitle),
        subtitle: Text(strings.idleText),
        trailing: Semantics(
          identifier: 'tavern_staff_admin_idle_menu',
          label: strings.idleTitle,
          child: DropdownButton<int>(
            key: const ValueKey('tavern_staff_admin_idle_menu'),
            value: minutes,
            items: [
              for (final choice in {
                5,
                10,
                15,
                30,
                60,
                120,
                minutes,
              }.toList()..sort())
                DropdownMenuItem(
                  value: choice,
                  child: Text(strings.minutes(choice)),
                ),
            ],
            onChanged: (choice) async {
              if (choice != null && choice != minutes) {
                final cubit = context.read<StaffListCubit>();
                final result = await _tell(context, cubit.setIdleLimit(choice));
                if (result.isOk) {
                  onIdleLimitChanged();
                }
              }
            },
          ),
        ),
      );

  Future<void> _add(BuildContext context) async {
    final added = await askNewStaff(
      context,
      context.read<StaffListCubit>().add,
    );
    if (added != null && context.mounted) {
      await _showInvite(context, added.name, added.invite);
    }
  }

  Future<void> _showInvite(
    BuildContext context,
    String name,
    StaffInviteDto invite,
  ) => InviteDialog.show(context, name: name, link: inviteLink(invite.token));

  Future<void> _act(
    BuildContext context,
    StaffMemberDto member,
    _Action action,
  ) async {
    final strings = StaffStrings.of(context);
    final cubit = context.read<StaffListCubit>();
    final id = member.accountId;
    if (action == .rename) {
      final name = await askStaffName(context, current: member.displayName);
      if (name != null && context.mounted) {
        final result = await _tell(context, cubit.update(.rename(id, name)));
        if (result.isOk && id == ownId) {
          onOwnNameChanged();
        }
      }
      return;
    }
    final question = switch (action) {
      .makeAdmin => strings.makeAdminQuestion,
      .makeMember => strings.makeMemberQuestion,
      .newLink => strings.newLinkQuestion,
      .disable => strings.disableQuestion,
      .enable || .rename => null,
    };
    if (question == null) {
      await _tell(context, cubit.update(.setDisabled(id, isDisabled: false)));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final title = '${action.label(strings)}: ${member.label}';
    if (action == .newLink) {
      final result = await confirmStaffChange(
        context,
        title: title,
        text: question,
        send: () => cubit.inviteAgain(id),
      );
      _explain(messenger, strings, result);
      if (result case Ok(:final value) when context.mounted) {
        await _showInvite(context, member.label, value);
      }
      return;
    }
    final result = await confirmStaffChange(
      context,
      title: title,
      text: question,
      send: () => cubit.update(switch (action) {
        .makeAdmin => .setRole(id, .admin),
        .makeMember => .setRole(id, .member),
        _ => .setDisabled(id, isDisabled: true),
      }),
    );
    _explain(messenger, strings, result, conflict: strings.lastAdmin);
  }

  /// Waits for [change], and says so if it failed.
  static Future<ApiResult<T>> _tell<T>(
    BuildContext context,
    Future<ApiResult<T>> change,
  ) async {
    final strings = StaffStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final result = await change;
    _explain(messenger, strings, result);
    return result;
  }

  /// Shows why [result] is an error, if it is one. The app itself deals with
  /// errors about the session.
  static void _explain(
    ScaffoldMessengerState messenger,
    StaffStrings strings,
    ApiResult<Object?>? result, {
    String? conflict,
  }) {
    if (result case Err(:final error)
        when error.code != .unauthorized && error.code != .forbidden) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(strings.explain(error, conflict: conflict))),
        );
    }
  }
}

enum _Action {
  rename(Icons.edit_outlined),
  makeAdmin(Icons.admin_panel_settings_outlined),
  makeMember(Icons.remove_moderator_outlined),
  newLink(Icons.qr_code_2_outlined),
  disable(Icons.block_outlined),
  enable(Icons.check_circle_outlined);

  const _Action(this.icon);

  final IconData icon;

  String label(StaffStrings strings) => switch (this) {
    .rename => strings.rename,
    .makeAdmin => strings.makeAdmin,
    .makeMember => strings.makeMember,
    .newLink => strings.newLink,
    .disable => strings.disable,
    .enable => strings.enable,
  };
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.isOwn,
    required this.onSelected,
  });

  final StaffMemberDto member;
  final bool isOwn;
  final ValueChanged<_Action> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = StaffStrings.of(context);
    final id = member.accountId;
    final isDisabled = member.status == .disabled;
    final lines = [
      if (member.displayName != null) member.email,
      ?strings.status(member.status),
    ];
    final tags = [
      if (isOwn) strings.you,
      if (member.role == .admin) strings.admin,
    ];
    return ListTile(
      key: ValueKey('tavern_staff_admin_member_$id'),
      contentPadding: .zero,
      leading: Icon(isDisabled ? Icons.person_off_outlined : Icons.person),
      title: Text([member.label, ...tags].join(' · ')),
      subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
      trailing: Semantics(
        identifier: 'tavern_staff_admin_menu_${member.email}',
        child: PopupMenuButton<_Action>(
          key: ValueKey('tavern_staff_admin_menu_$id'),
          tooltip: '${strings.actions}: ${member.label}',
          onSelected: onSelected,
          itemBuilder: (_) => [
            for (final action in _actions(isDisabled: isDisabled))
              PopupMenuItem(
                key: ValueKey('tavern_staff_admin_${action.name}'),
                value: action,
                child: Semantics(
                  identifier: 'tavern_staff_admin_${action.name}',
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(action.icon),
                      Flexible(child: Text(action.label(strings))),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<_Action> _actions({required bool isDisabled}) => [
    .rename,
    if (!isOwn) ...[
      if (member.role == .admin) .makeMember else .makeAdmin,
      if (isDisabled) .enable else ...[.newLink, .disable],
    ],
  ];
}
