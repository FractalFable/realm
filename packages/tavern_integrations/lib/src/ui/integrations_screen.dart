import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/integrations_cubit.dart';
import 'integrations_strings.dart';
import 'key_dialogs.dart';
import 'key_forms.dart';

/// Which outside services have an API key, for admins to change.
///
/// Needs an [IntegrationsCubit] above it.
class IntegrationsScreen extends StatelessWidget {
  /// Creates the screen.
  const IntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = IntegrationsStrings.of(context);
    return switch (context.watch<IntegrationsCubit>().state) {
      IntegrationsLoading() => Center(
        child: RealmSpinner(semanticsLabel: strings.loading),
      ),
      IntegrationsFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            Semantics(
              identifier: 'tavern_integrations_retry_button',
              child: RealmButton(
                key: const ValueKey('tavern_integrations_retry_button'),
                onPressed: context.read<IntegrationsCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      IntegrationsReady(:final list) => ListView(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(strings.title, style: context.texts.heading),
                  ),
                  Text(strings.intro),
                  if (!list.canSave) _Warning(strings.noMasterKey),
                  for (final entry in list.integrations)
                    _IntegrationTile(
                      key: ValueKey(
                        'tavern_integrations_${entry.status.provider.name}',
                      ),
                      entry: entry,
                      canSave: list.canSave,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    };
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RealmCard(
      key: const ValueKey('tavern_integrations_warning'),
      color: colors.dangerSoft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, style: TextStyle(color: colors.onDangerSoft)),
      ),
    );
  }
}

class _IntegrationTile extends StatelessWidget {
  const _IntegrationTile({
    required this.entry,
    required this.canSave,
    super.key,
  });

  final IntegrationDto entry;
  final bool canSave;

  @override
  Widget build(BuildContext context) {
    final strings = IntegrationsStrings.of(context);
    final cubit = context.read<IntegrationsCubit>();
    final IntegrationDto(:status, :isUnreadable) = entry;
    final provider = status.provider;
    final name = strings.provider(provider);
    final canChange = status.source != .environment;
    final edit = status.isConfigured ? strings.replace : strings.add;
    return RealmTile(
      padding: .zero,
      leading: Icon(_icon(provider)),
      title: Text(name),
      subtitle: Text.rich(
        TextSpan(
          text: strings.describe(status),
          children: [
            if (isUnreadable)
              TextSpan(
                text: '\n${strings.unreadable}',
                style: TextStyle(color: context.colors.danger),
              ),
          ],
        ),
      ),
      trailing: canChange
          ? Row(
              mainAxisSize: .min,
              children: [
                if (status.isConfigured)
                  _button(
                    'delete',
                    '${strings.delete}: $name',
                    RealmIcons.delete,
                    () => confirmKeyDeletion(
                      context,
                      title: '${strings.delete}: $name',
                      send: () => cubit.delete(provider),
                    ),
                  ),
                _button(
                  'edit',
                  '$edit: $name',
                  status.isConfigured ? RealmIcons.edit : RealmIcons.add,
                  canSave
                      ? () => askApiKey(
                          context,
                          title: '$edit: $name',
                          forms: KeyForm.of(provider),
                          isReplacing: status.isConfigured && !isUnreadable,
                          send: (key) => cubit.save(provider, key),
                        )
                      : null,
                ),
              ],
            )
          : null,
    );
  }

  Widget _button(
    String action,
    String label,
    IconData icon,
    VoidCallback? onPressed,
  ) {
    final id = 'tavern_integrations_${action}_${entry.status.provider.name}';
    return Semantics(
      identifier: id,
      child: RealmIconButton(
        key: ValueKey(id),
        tooltip: label,
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }

  static IconData _icon(IntegrationProvider provider) => switch (provider) {
    .aiLlm => RealmIcons.magicWand,
    .payments => RealmIcons.creditCard,
    .posFiscal => RealmIcons.receipt,
    .email => RealmIcons.mail,
    .sms => RealmIcons.chatDots,
  };
}
