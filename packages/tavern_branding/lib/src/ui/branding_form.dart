import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/branding_cubit.dart';
import '../logos/logo_picker.dart';
import 'branding_preview.dart';
import 'branding_strings.dart';
import 'color_choice.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget brandingControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_branding_$id',
  child: build(ValueKey('tavern_branding_$id')),
);

/// The form with a preview of what it does.
class BrandingForm extends StatefulWidget {
  /// Creates a form. It needs a [BrandingCubit] above it.
  const BrandingForm({
    required this.branding,
    required this.picker,
    required this.heading,
    super.key,
  });

  /// What the server has. What is typed here stays when this changes, but the
  /// logo follows.
  final VenueBranding branding;

  /// Finds a logo on this device.
  final LogoPicker picker;

  /// Draws the name and the logo in the preview.
  final Widget Function(VenueBranding branding) heading;

  @override
  State<BrandingForm> createState() => _BrandingFormState();
}

class _BrandingFormState extends State<BrandingForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.branding.name);
  late final _tagline = TextEditingController(text: widget.branding.tagline);
  late final _color = TextEditingController(
    text: formatVenueColor(widget.branding.primaryColorArgb),
  );
  bool _isBusy = false;

  /// Why the last change did not work, and whether it was one of the logo.
  ({String text, bool isLogo})? _error;

  /// Whether to say at once what is wrong, after a first try to save.
  bool _hasTried = false;

  /// The last color that was one, so that the preview stays while typing.
  late int _lastColor = widget.branding.primaryColorArgb;

  @override
  void dispose() {
    _name.dispose();
    _tagline.dispose();
    _color.dispose();
    super.dispose();
  }

  void _redraw() =>
      setState(() => _lastColor = parseVenueColor(_color.text) ?? _lastColor);

  /// Runs [change], and says next to its button if it did not work. It returns
  /// whether it did.
  Future<bool> _run(
    Future<ApiResult<void>> Function() change, {
    required bool isLogo,
  }) async {
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final error = (await change()).errorOrNull;
    if (mounted) {
      setState(() {
        _isBusy = false;
        // The app takes someone who is no longer an admin elsewhere.
        _error = error == null || isRefusal(error)
            ? null
            : (
                text: BrandingStrings.of(context).explain(error),
                isLogo: isLogo,
              );
      });
    }
    return error == null;
  }

  Future<void> _save() async {
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      setState(() => _hasTried = true);
      // On a phone the button is far below the fields.
      await Scrollable.ensureVisible(
        invalid.first.context,
        alignment: 0.2,
        duration: const Duration(milliseconds: 200),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final strings = BrandingStrings.of(context);
    final request = SaveBrandingRequest(
      name: normalizeVenueName(_name.text)!,
      primaryColorArgb: parseVenueColor(_color.text)!,
      tagline: normalizeTagline(_tagline.text),
    );
    final cubit = context.read<BrandingCubit>();
    if (await _run(() => cubit.save(request), isLogo: false)) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(strings.saved)));
    }
  }

  Future<void> _chooseLogo() async {
    final cubit = context.read<BrandingCubit>();
    final file = await widget.picker.pick();
    if (file == null || !mounted) {
      return;
    }
    await _run(() async {
      final logo = await file.prepare();
      return logo == null
          ? Err(
              ApiError(
                code: .validationFailed,
                message: 'Not a picture.',
                fieldErrors: const {'logo': 'invalid'},
              ),
            )
          : await cubit.setLogo(SetLogoRequest(logo: logo));
    }, isLogo: true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = BrandingStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hasLogo = widget.branding.logoUrl != null;
    return SingleChildScrollView(
      child: Align(
        alignment: .topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _formKey,
            autovalidateMode: _hasTried ? .onUserInteraction : .disabled,
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                Text(strings.title, style: textTheme.headlineSmall),
                Text(strings.intro),
                _field(
                  'name',
                  strings.name,
                  _name,
                  (text) => normalizeVenueName(text) == null
                      ? strings.invalidName
                      : null,
                ),
                _field(
                  'tagline',
                  strings.tagline,
                  _tagline,
                  (text) =>
                      text.trim().isNotEmpty && normalizeTagline(text) == null
                      ? strings.invalidTagline
                      : null,
                ),
                Text(strings.color, style: textTheme.titleMedium),
                ColorChoice(
                  selected: parseVenueColor(_color.text),
                  onSelected: _isBusy
                      ? null
                      : (color) {
                          _color.text = formatVenueColor(color);
                          _redraw();
                        },
                ),
                _field(
                  'color',
                  strings.colorCode,
                  _color,
                  (text) => parseVenueColor(text) == null
                      ? strings.invalidColor
                      : null,
                  helper: strings.colorHint,
                ),
                Text(strings.logo, style: textTheme.titleMedium),
                Text(strings.logoHint),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    brandingControl(
                      'choose_logo_button',
                      (key) => OutlinedButton.icon(
                        key: key,
                        icon: const Icon(Icons.image_outlined),
                        onPressed: _isBusy ? null : _chooseLogo,
                        label: Text(
                          hasLogo ? strings.changeLogo : strings.chooseLogo,
                        ),
                      ),
                    ),
                    if (hasLogo)
                      brandingControl(
                        'remove_logo_button',
                        (key) => TextButton(
                          key: key,
                          onPressed: _isBusy
                              ? null
                              : () => _run(
                                  context.read<BrandingCubit>().deleteLogo,
                                  isLogo: true,
                                ),
                          child: Text(strings.removeLogo),
                        ),
                      ),
                  ],
                ),
                if (_error case (:final text, isLogo: true))
                  _BrandingError(text),
                Text(strings.preview, style: textTheme.titleMedium),
                BrandingPreview(
                  branding: VenueBranding(
                    name:
                        normalizeVenueName(_name.text) ?? widget.branding.name,
                    primaryColorArgb: _lastColor,
                    tagline: normalizeTagline(_tagline.text),
                    logoUrl: widget.branding.logoUrl,
                  ),
                  heading: widget.heading,
                ),
                if (_error case (:final text, isLogo: false))
                  _BrandingError(text),
                Align(
                  alignment: .centerLeft,
                  child: brandingControl(
                    'save_button',
                    (key) => FilledButton(
                      key: key,
                      onPressed: _isBusy ? null : _save,
                      child: Text(_isBusy ? strings.loading : strings.save),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    String id,
    String label,
    TextEditingController controller,
    String? Function(String text) validator, {
    String? helper,
  }) => brandingControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      readOnly: _isBusy,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
      ),
      onChanged: (_) => _redraw(),
      validator: (text) => validator(text ?? ''),
    ),
  );
}

/// Says why a change did not work.
class _BrandingError extends StatelessWidget {
  const _BrandingError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      key: const ValueKey('tavern_branding_error'),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
