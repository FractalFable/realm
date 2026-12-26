import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/branding_cubit.dart';
import '../logos/logo_picker.dart';
import 'branding_form.dart';
import 'branding_strings.dart';

/// Where an admin changes what the venue is called and how its apps look.
class BrandingScreen extends StatelessWidget {
  /// Creates the screen. It needs a [BrandingCubit] above it.
  const BrandingScreen({
    required this.picker,
    required this.heading,
    super.key,
  });

  /// Finds a logo on this device.
  final LogoPicker picker;

  /// Draws the name and the logo as the apps do, for the preview.
  final Widget Function(VenueBranding branding) heading;

  @override
  Widget build(BuildContext context) {
    final strings = BrandingStrings.of(context);
    return switch (context.watch<BrandingCubit>().state) {
      BrandingLoading() => Center(
        child: RealmSpinner(semanticsLabel: strings.loading),
      ),
      BrandingFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            brandingControl(
              'retry_button',
              (key) => RealmButton(
                key: key,
                onPressed: context.read<BrandingCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      BrandingReady(:final branding) => BrandingForm(
        branding: branding,
        picker: picker,
        heading: heading,
      ),
    };
  }
}
