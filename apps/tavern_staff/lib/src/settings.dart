import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_health/tavern_health.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_integrations/tavern_integrations.dart';
import 'package:tavern_notifications/tavern_notifications.dart';
import 'package:tavern_venue/tavern_venue.dart';

import 'feature_switching.dart';
import 'fiscal_receipts.dart';
import 'staff_texts.dart';

/// The settings section: notifications on this device and, for admins, what the
/// venue offers, its branding, its opening hours, its API keys, its till and how
/// the server is doing.
class SettingsSection extends StatefulWidget {
  /// Creates the section. It needs an [IntegrationRepository], a
  /// `FiscalRepository`, a [HealthRepository], a [BrandingRepository], a
  /// [LogoPicker], a [HoursAdminRepository], a `FeatureRepository` and a
  /// [NotificationsCubit] above it.
  const SettingsSection({
    required this.isAdmin,
    required this.onBrandingChanged,
    super.key,
  });

  /// Whether to offer what only admins may change.
  final bool isAdmin;

  /// Called after an admin has changed the branding or the features.
  final VoidCallback onBrandingChanged;

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

/// What only admins can open here.
enum _Page { features, branding, hours, keys, till, health }

class _SettingsSectionState extends State<SettingsSection> {
  _Page? _page;

  @override
  Widget build(BuildContext context) {
    if (_page case final page? when widget.isAdmin) {
      return Column(
        crossAxisAlignment: .start,
        children: [
          Semantics(
            identifier: 'tavern_staff_settings_back',
            child: TextButton.icon(
              key: const ValueKey('tavern_staff_settings_back'),
              icon: const Icon(Icons.arrow_back),
              label: Text(context.staffText('Settings')),
              onPressed: () => setState(() => _page = null),
            ),
          ),
          Expanded(
            child: switch (page) {
              .features => VenueFeatures(onChanged: widget.onBrandingChanged),
              .branding => VenueLook(onChanged: widget.onBrandingChanged),
              .hours => const VenueHours(),
              .keys => const ApiKeys(),
              .till => const TillSetup(),
              .health => const ServerHealth(),
            },
          ),
        ],
      );
    }
    return ListView(
      children: [
        Text(
          context.staffText('Settings'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        const NotificationsCard(),
        if (widget.isAdmin) ...[
          _link(
            .features,
            id: 'tavern_staff_features',
            icon: Icons.toggle_on_outlined,
            title: 'Features',
            subtitle: 'Ordering, takeaway, events, quiz and more',
          ),
          _link(
            .branding,
            id: 'tavern_staff_branding',
            icon: Icons.palette_outlined,
            title: 'Branding',
            subtitle: 'Name, colors and logo of the venue',
          ),
          _link(
            .hours,
            id: 'tavern_staff_hours',
            icon: Icons.schedule,
            title: 'Opening hours',
            subtitle: 'Normal week, holidays and other special days',
          ),
          _link(
            .keys,
            id: 'tavern_staff_api_keys',
            icon: Icons.key_outlined,
            title: 'API keys',
            subtitle: 'For payments, AI and other services',
          ),
          _link(
            .till,
            id: 'tavern_staff_till',
            icon: Icons.receipt_outlined,
            title: 'Till',
            subtitle: 'Fiscal receipts for paid bills',
          ),
          _link(
            .health,
            id: 'tavern_staff_health',
            icon: Icons.monitor_heart_outlined,
            title: 'Server health',
            subtitle: 'Database, backups and outside services',
          ),
        ],
      ],
    );
  }

  Widget _link(
    _Page page, {
    required String id,
    required IconData icon,
    required String title,
    required String subtitle,
  }) => Semantics(
    identifier: id,
    child: ListTile(
      key: ValueKey(id),
      leading: Icon(icon),
      title: Text(context.staffText(title)),
      subtitle: Text(context.staffText(subtitle)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => setState(() => _page = page),
    ),
  );
}

/// What the venue is called and how its apps look, for admins.
class VenueLook extends StatelessWidget {
  /// Creates the page. It needs a [BrandingRepository] and a [LogoPicker] above
  /// it.
  const VenueLook({required this.onChanged, super.key});

  /// Called after each change.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this page.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final branding = BrandingCubit(
          context.read<BrandingRepository>(),
          onChanged: onChanged,
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(branding.load());
        return branding;
      },
      child: BrandingScreen(
        picker: context.read<LogoPicker>(),
        heading: (branding) => VenueTitle(branding: branding),
      ),
    );
  }
}

/// When the venue is open, for admins.
class VenueHours extends StatelessWidget {
  /// Creates the page. It needs a [HoursAdminRepository] above it.
  const VenueHours({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this page.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final hours = HoursAdminCubit(
          context.read<HoursAdminRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(hours.load());
        return hours;
      },
      child: const HoursAdminScreen(),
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

/// Whether the server is working, for admins.
class ServerHealth extends StatelessWidget {
  /// Creates the page. It needs a [HealthRepository] above it.
  const ServerHealth({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this page.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final health = HealthCubit(
          context.read<HealthRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(health.load());
        return health;
      },
      child: const HealthScreen(),
    );
  }
}
