import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_integrations/tavern_integrations.dart';
import 'package:tavern_notifications/tavern_notifications.dart';

/// The settings section: notifications on this device, what the venue offers
/// and, for admins, its API keys.
class SettingsSection extends StatefulWidget {
  /// Creates the section. It needs an [IntegrationRepository] and a
  /// [NotificationsCubit] above it.
  const SettingsSection({
    required this.capabilities,
    required this.isAdmin,
    super.key,
  });

  /// What the venue offers.
  final VenueCapabilities capabilities;

  /// Whether to offer what only admins may change.
  final bool isAdmin;

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  bool _showsKeys = false;

  @override
  Widget build(BuildContext context) {
    final capabilities = widget.capabilities;
    if (_showsKeys && widget.isAdmin) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          Semantics(
            identifier: 'tavern_staff_settings_back',
            child: TextButton.icon(
              key: const ValueKey('tavern_staff_settings_back'),
              icon: const Icon(Icons.arrow_back),
              label: const Text('Settings'),
              onPressed: () => setState(() => _showsKeys = false),
            ),
          ),
          const Expanded(child: ApiKeys()),
        ],
      );
    }
    return ListView(
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        const NotificationsCard(),
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                Text(
                  'Online Ordering: '
                  '${capabilities.onlineOrderingEnabled ? "Enabled" : "Off"}',
                ),
                Text(
                  'AI assistant: '
                  '${capabilities.aiAssistantEnabled ? "Enabled" : "Off"}',
                ),
              ],
            ),
          ),
        ),
        if (widget.isAdmin)
          Semantics(
            identifier: 'tavern_staff_api_keys',
            child: ListTile(
              key: const ValueKey('tavern_staff_api_keys'),
              leading: const Icon(Icons.key_outlined),
              title: const Text('API keys'),
              subtitle: const Text('For payments, email and other services'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _showsKeys = true),
            ),
          ),
      ],
    );
  }
}

/// The API keys, once the admin has confirmed their password.
class ApiKeys extends StatelessWidget {
  /// Creates the screen. It needs an [IntegrationRepository] above it.
  const ApiKeys({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    return ConfirmedAdminGate(
      child: BlocProvider(
        create: (context) {
          final integrations = IntegrationsCubit(
            context.read<IntegrationRepository>(),
            onRefused: () => unawaited(sessions.refresh()),
          );
          unawaited(integrations.load());
          return integrations;
        },
        child: const IntegrationsScreen(),
      ),
    );
  }
}
