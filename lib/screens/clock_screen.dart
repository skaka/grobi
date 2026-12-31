import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format_utils.dart';
import '../core/ghuroubi_date.dart';
import '../l10n/l10n.dart';
import '../models/day_times.dart';
import '../models/ghuroubi_now.dart';
import '../models/location_data.dart';
import '../providers/location_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/time_providers.dart';
import '../theme.dart';
import '../widgets/fit_page.dart';
import '../widgets/ghuroubi_face.dart';
import '../widgets/location_picker.dart';
import '../widgets/next_prayer_card.dart';

class ClockScreen extends ConsumerWidget {
  const ClockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = ref.watch(ghuroubiNowProvider);
    final loc = ref.watch(locationProvider);
    // قبل المغرب عدّاد البطاقة هو نفسه عدّاد الغروب، فلا نكرّر الرقم.
    final maghribNext = ref.watch(
        nextPrayerProvider.select((n) => n.kind == PrayerKind.maghrib));
    final showSolar =
        ref.watch(settingsProvider.select((s) => s.showSolarTime));
    final l10n = context.l10n;

    return FitPage(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            if (loc.isFallback)
              DefaultLocationBanner(onPick: () => showLocationPicker(context)),
            Flexible(
              child: FlexibleSquare(
                  min: 180, max: 300, child: GhuroubiFace(clock: g.clock)),
            ),
            if (!maghribNext) _SunsetCountdown(g.nextSunset),
            const NextPrayerCard(),
            _timeNow(l10n, g, showSolar),
            _dates(g),
            _locationCard(context, loc),
          ],
        ),
      ),
    );
  }

  Widget _timeNow(AppLocalizations l10n, GhuroubiNow g, bool showSolar) {
    return _card(
      child: Row(
        children: [
          Expanded(child: _stat(l10n.timeNow, fmt12(g.now), big: true)),
          if (showSolar) ...[
            Container(
                width: 1,
                height: 36,
                color: AppColors.muted.withValues(alpha: 0.3)),
            Expanded(
              child: _stat(
                  l10n.solarTime, fmt12FromHm(g.solar.hour, g.solar.minute)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dates(GhuroubiNow g) {
    final h = g.hijri;
    final hijriText = formatHijriDate(h.hDay, h.hMonth, h.hYear);
    final gregText = formatGregorianDate(g.ghuroubiCivilDate);
    return _card(
      child: Column(
        children: [
          // سطر واحد دائماً (الأسماء الإنجليزية أطول) — يصغر بدل أن يلتفّ.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${ghuroubiDayName(g.now, g.today)} • $hijriText',
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onDark)),
          ),
          Text(gregText, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
        ],
      ),
    );
  }

  Widget _locationCard(BuildContext context, LocationData loc) {
    final IconData icon;
    switch (loc.source) {
      case LocationSource.fallback:
        icon = Icons.location_off;
      case LocationSource.gps:
        icon = Icons.my_location;
      case LocationSource.manual:
        icon = Icons.edit_location_alt;
    }
    return GestureDetector(
      onTap: () => showLocationPicker(context),
      child: _card(
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.gold),
            const SizedBox(width: 8),
            Expanded(
              child: Text(locationSourceLabel(loc),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted)),
            ),
            const SizedBox(width: 8),
            Text(
              localDigits('${loc.latitude.toStringAsFixed(2)}°، '
                  '${loc.longitude.toStringAsFixed(2)}°'),
              style: const TextStyle(color: AppColors.onDark, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, {bool big = false}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        Text(value,
            style: TextStyle(
                fontSize: big ? 22 : 18,
                fontWeight: FontWeight.w700,
                color: AppColors.onDark)),
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.18)),
      ),
      child: child,
    );
  }
}

/// عدّاد «بقي للغروب» — يراقب نبضة الثانية وحده (widget صغير) فلا يُعيد بناء بقية
/// شاشة الساعة كل ثانية. [nextSunset] يأتي من اللقطة الدقيقية ويتبدّل عند الغروب.
class _SunsetCountdown extends ConsumerWidget {
  final DateTime nextSunset;
  const _SunsetCountdown(this.nextSunset);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(secondTickerProvider);
    final remaining = nextSunset.difference(now);
    return Center(
      child: Text(
        context.l10n.untilNextSunset(
            formatDuration(remaining.isNegative ? Duration.zero : remaining)),
        style: const TextStyle(fontSize: 15, color: AppColors.muted),
      ),
    );
  }
}

/// شريط ظاهر حين تُحسب المواقيت لموقع افتراضي (مكة المكرمة) لأن الموقع لم يُحدَّد:
/// مستخدم في جاكرتا مثلاً كان يرى مواقيت مكة دون أي إشارة.
class DefaultLocationBanner extends StatelessWidget {
  final VoidCallback onPick;
  const DefaultLocationBanner({super.key, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        children: [
          const Icon(Icons.location_off, color: AppColors.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.defaultLocationBanner,
              style: const TextStyle(color: AppColors.onDark, fontSize: 13),
            ),
          ),
          TextButton(
              onPressed: onPick, child: Text(context.l10n.setLocationShort)),
        ],
      ),
    );
  }
}
