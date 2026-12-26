import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/features_cubit.dart';
import 'features_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget featuresControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_features_admin_$id',
  child: build(ValueKey('tavern_features_admin_$id')),
);

/// Asks for what takeaway, reservations, late checklists or the weather need to
/// know, and turns that on.
///
/// It stays open until the server has saved that, so that a lost connection
/// loses nobody's typing. It closes too when the server no longer accepts the
/// person, because the app then takes them elsewhere.
class FeatureDialog extends StatefulWidget {
  /// Creates a form for [feature], which starts with what [features] know.
  const FeatureDialog({
    required this.feature,
    required this.features,
    required this.send,
    super.key,
  });

  /// [TavernFeature.takeaway], [TavernFeature.reservations],
  /// [TavernFeature.lateChecklists] or [TavernFeature.weather].
  final TavernFeature feature;

  /// How it is so far.
  final FeaturesDto features;

  /// Sends the change. Returns why that failed, or `null`.
  final Future<ApiError?> Function(ChangeFeatureRequest request) send;

  @override
  State<FeatureDialog> createState() => _FeatureDialogState();
}

class _FeatureDialogState extends State<FeatureDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _text = TextEditingController(
    text: _isWeather
        ? widget.features.weatherPlace?.text
        : widget.features.timeZone,
  );
  late WeatherSource _source =
      _sources.contains(widget.features.weatherSource) || _sources.isEmpty
      ? widget.features.weatherSource
      : _sources.first;
  bool _isBusy = false;
  bool _wasInvalid = false;
  String? _problem;

  bool get _isWeather => widget.feature == .weather;

  List<WeatherSource> get _sources => [
    ...WeatherSource.values.where(
      widget.features.usableWeatherSources.contains,
    ),
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isBusy) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      setState(() => _wasInvalid = true);
      return;
    }
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    final strings = FeaturesStrings.of(context);
    final error = await widget.send(
      ChangeFeatureRequest(
        feature: widget.feature,
        isOn: true,
        timeZone: _isWeather ? null : _text.text.trim(),
        weatherPlace: _isWeather ? WeatherPlace.tryParse(_text.text) : null,
        weatherSource: _isWeather ? _source : null,
      ),
    );
    if (!mounted) {
      return;
    }
    if (error == null || isRefusal(error)) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _problem = strings.explain(error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = FeaturesStrings.of(context);
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_features_admin_dialog'),
        scrollable: true,
        title: Text(strings.names[widget.feature]!),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            // From then on, a mark goes as soon as the text is right.
            autovalidateMode: _wasInvalid ? .onUserInteraction : .disabled,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    Text(_isWeather ? strings.placeHelp : strings.timeZoneHelp),
                    featuresControl(
                      _isWeather ? 'place_field' : 'time_zone_field',
                      (key) => TextFormField(
                        key: key,
                        controller: _text,
                        autofocus: true,
                        autocorrect: false,
                        maxLength: 64,
                        decoration: InputDecoration(
                          labelText: _isWeather
                              ? strings.place
                              : strings.timeZone,
                          hintText: _isWeather
                              ? strings.placeHint
                              : strings.timeZoneHint,
                          errorMaxLines: 3,
                          counterText: '',
                        ),
                        validator: _check,
                        onFieldSubmitted: (_) => _save(),
                      ),
                    ),
                    if (_isWeather && _sources.length > 1) ...[
                      Text(strings.source),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final source in _sources)
                            featuresControl(
                              'source_${source.name}',
                              (key) => ChoiceChip(
                                key: key,
                                label: Text(strings.sourceName(source)),
                                selected: _source == source,
                                onSelected: (_) =>
                                    setState(() => _source = source),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (_problem case final problem?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          problem,
                          key: const ValueKey('tavern_features_admin_error'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          featuresControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          featuresControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(
                _isBusy
                    ? strings.loading
                    : widget.features.wanted.contains(widget.feature)
                    ? strings.save
                    : strings.turnOn,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _check(String? text) {
    final strings = FeaturesStrings.of(context);
    if (_isWeather) {
      return WeatherPlace.tryParse(text!) == null ? strings.badPlace : null;
    }
    return text!.trim().isEmpty ? strings.badTimeZone : null;
  }
}
