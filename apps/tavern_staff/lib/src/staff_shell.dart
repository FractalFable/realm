import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'menu_editing.dart';
import 'order_board.dart';
import 'shift_schedule.dart';
import 'staff_accounts.dart';
import 'table_editing.dart';

/// The frame around every section of the staff app.
class StaffShell extends StatefulWidget {
  /// Creates a shell for the venue in [bootstrap].
  const StaffShell({required this.bootstrap, super.key});

  /// Branding and what the venue offers.
  final VenueBootstrap bootstrap;

  @override
  State<StaffShell> createState() => _StaffShellState();
}

class _StaffShellState extends State<StaffShell> {
  int _selected = 0;

  static const _forEveryone = <({String key, String label, IconData icon})>[
    (key: 'orders', label: 'Orders', icon: Icons.receipt_long_outlined),
    (key: 'bills', label: 'Bills', icon: Icons.point_of_sale_outlined),
    (key: 'menu', label: 'Menu', icon: Icons.restaurant_menu_outlined),
    (key: 'shifts', label: 'Shifts', icon: Icons.calendar_month_outlined),
    (key: 'settings', label: 'Settings', icon: Icons.tune_outlined),
  ];

  static const _forAdmins = <({String key, String label, IconData icon})>[
    (key: 'tables', label: 'Tables', icon: Icons.table_bar_outlined),
    (key: 'staff', label: 'Staff', icon: Icons.groups_outlined),
  ];

  void _select(int index) => setState(() => _selected = index);

  static Widget _icon(({String key, String label, IconData icon}) section) =>
      section.key == 'orders'
      ? OrdersIcon(icon: section.icon)
      : Icon(section.icon);

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionCubit>().state;
    final isAdmin = session is SignedIn && session.session.role == .admin;
    final sections = [..._forEveryone, if (isAdmin) ..._forAdmins];
    // Someone who is no longer an admin has fewer sections.
    final selected = min(_selected, sections.length - 1);
    final active = sections[selected];
    return OrderListener(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isExpanded = constraints.maxWidth >= 1024;
          return Scaffold(
            key: const ValueKey('tavern_staff_scaffold'),
            appBar: AppBar(
              title: Text(
                '${widget.bootstrap.branding.name} — Staff',
                key: const ValueKey('tavern_staff_title'),
              ),
              bottom: const SignedInBar(),
            ),
            body: Row(
              children: [
                if (isExpanded)
                  NavigationRail(
                    key: const ValueKey('tavern_staff_rail'),
                    selectedIndex: selected,
                    onDestinationSelected: _select,
                    labelType: .all,
                    destinations: [
                      for (final section in sections)
                        NavigationRailDestination(
                          icon: Semantics(
                            identifier: 'tavern_staff_nav_${section.key}',
                            child: _icon(section),
                          ),
                          label: Text(section.label),
                        ),
                    ],
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: switch (active.key) {
                      'orders' => const OrderBoardSection(),
                      'menu' => const MenuEditing(),
                      'shifts' => const ShiftSchedule(),
                      'tables' => TableEditing(
                        venueName: widget.bootstrap.branding.name,
                      ),
                      'staff' => const StaffAccounts(),
                      _ => Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            active.label,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 12),
                          Card.outlined(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Text(
                                    'Online Ordering: '
                                    '${widget.bootstrap.capabilities.onlineOrderingEnabled ? "Enabled" : "Off"}',
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'A2UI Copilot: '
                                    '${widget.bootstrap.capabilities.aiAssistantEnabled ? "Ready" : "Configure BYOK key"}',
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    },
                  ),
                ),
              ],
            ),
            bottomNavigationBar: isExpanded
                ? null
                : NavigationBar(
                    key: const ValueKey('tavern_staff_nav_bar'),
                    selectedIndex: selected,
                    onDestinationSelected: _select,
                    destinations: [
                      for (final section in sections)
                        NavigationDestination(
                          icon: Semantics(
                            identifier: 'tavern_staff_nav_${section.key}',
                            child: _icon(section),
                          ),
                          label: section.label,
                        ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}
