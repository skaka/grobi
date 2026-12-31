import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/date_utils.dart';
import '../core/format_utils.dart';
import '../core/next_prayer.dart';
import '../l10n/l10n.dart';
import '../providers/location_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/time_providers.dart';
import '../theme.dart';
import '../widgets/fit_page.dart';
import '../widgets/horizon_bar.dart';
import '../widgets/prayer_tile.dart';

class PrayerScreen extends ConsumerWidget {
  const PrayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // الجسم يتحدّث كل دقيقة فقط؛ العدّاد التنازلي بالثواني في widget مستقل أدناه.
    final now = ref.watch(minuteTickerProvider);
    final today0 = dateOnly(now);
    final today = ref.watch(prayerDayProvider(today0));
    final yesterday = ref.watch(prayerDayProvider(addDays(today0, -1)));
    final loc = ref.watch(locationProvider);
    final showSolar =
        ref.watch(settingsProvider.select((s) => s.showSolarTime));
    final next = ref.watch(nextPrayerProvider);

    return FitPage(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PrayerCountdown(next),
            const SizedBox(height: 2),
            const HorizonBar(),
            const SizedBox(height: 2),
            // الصفوف تتقاسم بقية الشاشة بالتساوي.
            for (final entry in today.ordered)
              Expanded(
                child: PrayerTile(
                  kind: entry.key,
                  time: entry.value,
                  solarLongitude: showSolar ? loc.longitude : null,
                  todayMaghrib: today.maghrib,
                  yesterdayMaghrib: yesterday.maghrib,
                  isNext:
                      entry.key == next.kind && isSameDate(next.time, today0),
                  dense: true,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// عدّاد «الصلاة القادمة» — يراقب نبضة الثانية وحده فلا يُعيد بناء قائمة المواقيت
/// والضوابط كل ثانية. [next] يأتي من جسم الشاشة.
class _PrayerCountdown extends ConsumerWidget {
  final NextPrayer next;
  const _PrayerCountdown(this.next);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(secondTickerProvider);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          AppColors.gold.withValues(alpha: 0.25),
          AppColors.gold.withValues(alpha: 0.08),
        ]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Text(context.l10n.nextPrayer(prayerName(next.kind)),
              style: const TextStyle(fontSize: 16, color: AppColors.onDark)),
          Text(formatDuration(next.remainingAt(now)),
              style: const TextStyle(
                  fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.gold)),
        ],
      ),
    );
  }
}
