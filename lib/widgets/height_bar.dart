import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/elevation.dart';
import '../core/format_utils.dart';
import '../l10n/l10n.dart';
import '../models/location_data.dart';
import '../providers/altitude_provider.dart';
import '../providers/location_provider.dart';
import '../providers/settings_provider.dart';
import '../services/phone_altitude.dart';
import '../theme.dart';

/// سطر صغير في صفحة المواقيت: الارتفاع المحتسب وأثره في المغرب (أو سبب غيابه)،
/// وزرّ يلغيه أو يعيده.
class HeightBar extends ConsumerWidget {
  const HeightBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (auto, manual) = ref.watch(
        settingsProvider.select((s) => (s.autoHeight, s.horizonHeight)));
    final height = ref.watch(effectiveHeightProvider);
    final loc = ref.watch(locationProvider);
    final on = auto || manual > 0;

    final String text;
    var canRetry = false;
    if (!on) {
      text = l10n.heightOff;
    } else {
      final altitude = auto ? ref.watch(phoneAltitudeProvider) : null;
      if (height > 0 ||
          altitude == null ||
          (!altitude.measuring && (altitude.reading?.appliesTo(loc) ?? false))) {
        final minutes =
            elevationDeltaMinutes(loc.latitude, DateTime.now(), height);
        text = l10n.heightApplied(localDigits('${height.round()}'),
            localDigits(minutes.toStringAsFixed(1)));
      } else if (altitude.measuring) {
        text = l10n.heightMeasuring;
      } else {
        text = l10n.heightMissing(altitudeProblem(l10n, altitude, loc));
        canRetry = !loc.isManual;
      }
    }

    return Row(
      children: [
        const SizedBox(width: 4),
        const Icon(Icons.height, size: 16, color: AppColors.gold),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        if (canRetry)
          _button(l10n.heightMeasure,
              () => ref.read(phoneAltitudeProvider.notifier).refresh(request: true)),
        on
            ? _button(l10n.heightCancel,
                ref.read(settingsProvider.notifier).cancelHeight)
            : _button(l10n.heightUse,
                () => ref.read(phoneAltitudeProvider.notifier).enable()),
      ],
    );
  }

  Widget _button(String label, VoidCallback onPressed) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: AppColors.gold,
          minimumSize: const Size(44, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );
}

/// لماذا لا يُحتسب ارتفاع الجوال الآن.
String altitudeProblem(
    AppLocalizations l10n, PhoneAltitudeState altitude, LocationData loc) {
  final failure = altitude.failure;
  if (loc.isManual || failure == null) return l10n.autoHeightNeedsGps;
  return switch (failure) {
    AltitudeFailure.needsPrecise => l10n.autoHeightNeedsPrecise,
    AltitudeFailure.gpsOff => l10n.autoHeightGpsOff,
    AltitudeFailure.unsupported => l10n.autoHeightUnsupported,
    AltitudeFailure.noFix => l10n.autoHeightNoFix,
  };
}
