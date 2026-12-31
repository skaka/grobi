import 'package:flutter/material.dart';

import '../core/format_utils.dart';
import '../core/next_prayer.dart';
import '../core/solar_time.dart';
import '../l10n/l10n.dart';
import '../models/day_times.dart';
import '../theme.dart';

/// صف وقت واحد: الاسم، ثم الغروبي بخط صغير، ثم **الوقت** كبيراً بلا اسم، مع تظليل
/// الوقت الحالي/القادم.
///
/// - **غروبي**: توقيت التطبيق المعتمد على الغروب (المغرب = ١٢:٠٠، يُحسب من
///   الغروب السابق: [yesterdayMaghrib] لأوقات النهار و[todayMaghrib] لِما بعده).
/// - **الوقت**: ساعة الجهاز المعروفة؛ هي المعتاد فلا تحتاج اسماً («مدني» لم تُفهم).
/// - **زوالي** (إن فُعِّل من الإعدادات): التوقيت الشمسي الحقيقي (الزوال = ١٢:٠٠).
class PrayerTile extends StatelessWidget {
  final PrayerKind kind;
  final DateTime time;

  /// خط الطول لعمود التوقيت الزوالي؛ null = العمود مخفي.
  final double? solarLongitude;
  final DateTime todayMaghrib;
  final DateTime yesterdayMaghrib;
  final bool isCurrent;
  final bool isNext;

  /// هوامش أقل حين تتقاسم الصفوف ارتفاع الشاشة (صفحة المواقيت).
  final bool dense;

  const PrayerTile({
    super.key,
    required this.kind,
    required this.time,
    this.solarLongitude,
    required this.todayMaghrib,
    required this.yesterdayMaghrib,
    this.isCurrent = false,
    this.isNext = false,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final longitude = solarLongitude;
    final solar = longitude == null ? null : solarTime(time, longitude);

    final ghuroubi = ghuroubiTimeOf(time,
        yesterdayMaghrib: yesterdayMaghrib, todayMaghrib: todayMaghrib);

    final highlight = isCurrent || isNext;
    return Container(
      margin: EdgeInsets.symmetric(vertical: dense ? 3 : 4),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: dense ? 4 : 12),
      decoration: BoxDecoration(
        color: highlight
            ? AppColors.gold.withValues(alpha: 0.18)
            : AppColors.surface.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isNext
              ? AppColors.gold
              : AppColors.gold.withValues(alpha: 0.12),
          width: isNext ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                // «منتصف الليل» أطول من عموده في الشاشات الضيقة: يصغر ولا يُقصّ.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      prayerName(kind),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight:
                            highlight ? FontWeight.w700 : FontWeight.w500,
                        color: AppColors.onDark,
                      ),
                    ),
                  ),
                ),
                if (isNext) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.notifications_active,
                      size: 14, color: AppColors.gold),
                ],
              ],
            ),
          ),
          Expanded(
              flex: 2,
              child: _col(context.l10n.colGhuroubi, localDigits(ghuroubi))),
          if (solar != null)
            Expanded(
                flex: 2,
                child: _col(context.l10n.colZawali,
                    fmt12FromHm(solar.hour, solar.minute))),
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(fmt12(time),
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onDark)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _col(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min, // يتوسّط الصف مهما ارتفع
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onDark)),
        ),
      ],
    );
  }
}
