import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format_utils.dart';
import '../l10n/l10n.dart';
import '../providers/time_providers.dart';
import '../theme.dart';

/// بطاقة الصلاة القادمة في صفحة الساعة: الاسم والوقت (مدني، وتحته غروبي) والمتبقي
/// بالثواني. حين يبقى أقل من ربع ساعة تُحاط بإطار مميّز مع «اقتربت الصلاة».
class NextPrayerCard extends ConsumerWidget {
  const NextPrayerCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(nextPrayerProvider);
    final now = ref.watch(secondTickerProvider);
    final soon = next.isSoonAt(now);
    final l10n = context.l10n;
    final accent = soon ? AppColors.alert : AppColors.gold;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: soon ? 0.92 : 0.72),
        borderRadius: BorderRadius.circular(18),
        // السماكة ثابتة في الحالتين كي لا يقفز المحتوى عند ظهور الإطار.
        border: Border.all(
            color: soon ? accent : accent.withValues(alpha: 0.45), width: 3),
        boxShadow: soon
            ? [
                BoxShadow(
                    color: accent.withValues(alpha: 0.55),
                    blurRadius: 14,
                    spreadRadius: 1),
              ]
            : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(soon ? l10n.prayerSoon : l10n.nextPrayerLabel, soon),
                    _fitted(prayerName(next.kind),
                        size: 28,
                        color: accent,
                        align: AlignmentDirectional.centerStart),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _fitted(fmt12(next.time),
                        size: 26,
                        color: AppColors.onDark,
                        align: AlignmentDirectional.centerEnd),
                    Text('${l10n.colGhuroubi} ${localDigits(next.ghuroubi)}',
                        style: const TextStyle(
                            fontSize: 13, height: 1.3, color: AppColors.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          _fitted(l10n.prayerRemaining(formatDuration(next.remainingAt(now))),
              size: 19, color: accent),
        ],
      ),
    );
  }

  Widget _label(String text, bool soon) {
    final label = Text(text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 13,
            height: 1.3,
            fontWeight: soon ? FontWeight.w700 : FontWeight.w500,
            color: soon ? AppColors.nightTop : AppColors.muted));
    if (!soon) return label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
          color: AppColors.alert, borderRadius: BorderRadius.circular(9)),
      child: label,
    );
  }

  /// سطر واحد لا يلتفّ: يصغر إن ضاق عرضه بدل أن يزيد ارتفاع البطاقة.
  Widget _fitted(String text,
      {required double size,
      required Color color,
      AlignmentGeometry align = Alignment.center}) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: align,
      child: Text(text,
          maxLines: 1,
          style: TextStyle(
              fontSize: size,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: color)),
    );
  }
}
