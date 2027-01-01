import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart' show SharedMatchMode;
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import 'match_sharer.dart';
import 'shared_match_repository.dart';

/// Whether others may watch the matches on this device, which the player chooses.
class MatchSharing extends ChangeNotifier {
  /// Reads from [_storage] what the player chose. Nothing is shared while
  /// [_isSignedIn] says no; [_session] tells when that changes.
  MatchSharing(
    this._storage,
    this.repository, {
    required this._session,
    required this._isSignedIn,
  }) : _isOn = _storage.read(_offName) == null {
    _session.addListener(notifyListeners);
  }

  static const _offName = 'sharing.off';

  final AppStorage _storage;

  /// The server through which others watch.
  final SharedMatchRepository repository;
  final Listenable _session;
  final bool Function() _isSignedIn;
  bool _isOn;

  /// What the player chose.
  bool get isOn => _isOn;
  set isOn(bool value) {
    if (value == _isOn) return;
    _isOn = value;
    if (value) {
      _storage.remove(_offName);
    } else {
      _storage.write(_offName, 'true');
    }
    notifyListeners();
  }

  /// Looks at what the device has, which can have come from the account.
  void refresh() {
    final isOn = _storage.read(_offName) == null;
    if (isOn == _isOn) return;
    _isOn = isOn;
    notifyListeners();
  }

  /// Whether matches are shared at the moment.
  bool get isSharing => _isOn && _isSignedIn();

  @override
  void dispose() {
    _session.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Gives the player's choice to every table and to the settings in its child.
/// Without it, matches stay on this device.
class const MatchSharingScope({
  required MatchSharing sharing,
  required super.child,
  super.key,
}) extends InheritedNotifier<MatchSharing> {
  this : super(notifier: sharing);

  /// `null` without a server. The caller is built again when it changes.
  static MatchSharing? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MatchSharingScope>()?.notifier;
}

/// Shares the match at the [TableCubit] above it for as long as [child], its
/// table, is there. See [MatchSharer] for the rest.
class const SharesMatch({
  required final Widget child,
  final SharedMatchMode? mode,
  final List<CardDefinition> cards = const [],
  final Map<PlayerSeat, List<Treasure>> treasures = const {},
  super.key,
}) extends StatefulWidget {
  @override
  State<SharesMatch> createState() => _SharesMatchState();
}

class _SharesMatchState extends State<SharesMatch> {
  MatchSharer? _sharer;
  late final AppLifecycleListener _lifecycle;
  int _watchers = 0;

  /// Said once for each more, and not again after a lost connection.
  int _most = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _sharer?.isHidden = true,
      onShow: () => _sharer?.isHidden = false,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sharing = MatchSharingScope.maybeOf(context);
    if (sharing == null || !sharing.isSharing) {
      _stop();
    } else {
      _sharer ??=
          MatchSharer(
              context.read<TableCubit>(),
              sharing.repository,
              mode: widget.mode,
              cards: widget.cards,
              treasures: widget.treasures,
            )
            ..addListener(_onWatchers)
            ..isHidden = switch (WidgetsBinding.instance.lifecycleState) {
              .hidden || .paused => true,
              _ => false,
            };
    }
  }

  void _onWatchers() {
    final count = _sharer?.value ?? 0;
    if (count > _most) {
      _most = count;
      RealmToasts.of(context).show(watchersText(count));
    }
    setState(() => _watchers = count);
  }

  void _stop() {
    _sharer
      ?..removeListener(_onWatchers)
      ..dispose();
    _sharer = null;
    _watchers = 0;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      WatchersScope(count: _watchers, child: widget.child);
}

/// How many people watch the match at the table in [child].
class const WatchersScope({
  required final int count,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// 0 without a scope.
  static int of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WatchersScope>()?.count ?? 0;

  @override
  bool updateShouldNotify(WatchersScope oldWidget) => count != oldWidget.count;
}

/// Says that [count] people watch.
String watchersText(int count) => count == 1
    ? '1 person is watching this match'
    : '$count people are watching this match';

/// The icon of the table's menu, with the number of people who watch on it.
class const WatchedMenuIcon({required final int count, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Stack(
      clipBehavior: .none,
      children: [
        const Icon(RealmIcons.moreVertical),
        Positioned(
          right: -8,
          top: -7,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.brand,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              child: Row(
                mainAxisSize: .min,
                spacing: 1,
                children: [
                  Icon(RealmIcons.eye, size: 10, color: colors.onBrand),
                  Text(
                    count > 9 ? '9+' : '$count',
                    textScaler: TextScaler.noScaling,
                    style: texts.tiny.copyWith(
                      color: colors.onBrand,
                      fontSize: 10,
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The switch with which a player decides about [sharing].
class const MatchSharingOption({required final MatchSharing sharing, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_settings_sharing',
    child: RealmSwitchTile(
      key: const ValueKey('corsair_settings_sharing'),
      padding: .zero,
      title: const Text('Let others watch my games'),
      subtitle: const Text(
        'Every game that you play alone is in the lobby of the other players '
        'while you play it: against bots, both sides, and practice. Whoever '
        'watches sees your hand.',
      ),
      value: sharing.isOn,
      onChanged: (value) => sharing.isOn = value,
    ),
  );
}
