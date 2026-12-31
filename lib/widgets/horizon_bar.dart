import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format_utils.dart';
import '../core/horizon.dart';
import '../l10n/l10n.dart';
import '../models/day_times.dart';
import '../providers/horizon_provider.dart';
import '../providers/location_provider.dart';
import '../theme.dart';

/// حالة تصحيح الأفق وأثره اليوم، في سطر.
String horizonStatus(
    AppLocalizations l10n, HorizonState state, HorizonProfile? active) {
  if (state.measured == null) return l10n.horizonOff;
  if (active == null) {
    return state.working ? l10n.horizonWorking : l10n.horizonAway;
  }
  final today = DateTime.now();
  final later = _minutes(active.sunsetDelay(today));
  final earlier = _minutes(active.sunriseAdvance(today));
  final parts = [
    if (later != null)
      '${prayerName(PrayerKind.maghrib)} ${l10n.horizonLater(later)}',
    if (earlier != null)
      '${prayerName(PrayerKind.sunrise)} ${l10n.horizonEarlier(earlier)}',
  ];
  return parts.isEmpty ? l10n.horizonNotNeeded : parts.join(' · ');
}

/// دقائق بمنزلة عشرية وأرقام اللغة، أو null إن كانت أقل من أن تُذكر.
String? _minutes(Duration d) {
  final minutes = d.inMilliseconds / Duration.millisecondsPerMinute;
  return minutes < 0.05 ? null : localDigits(minutes.toStringAsFixed(1));
}

/// سطر صغير في صفحة المواقيت: حالة تصحيح الأفق وزرّه.
class HorizonBar extends ConsumerWidget {
  const HorizonBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(horizonProvider);
    final active = ref.watch(activeHorizonProvider);
    return Row(
      children: [
        const SizedBox(width: 4),
        const Icon(Icons.landscape_outlined, size: 16, color: AppColors.gold),
        const SizedBox(width: 6),
        Expanded(
          child: Text(horizonStatus(l10n, state, active),
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        TextButton(
          onPressed: () => showHorizonSheet(context),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.gold,
            minimumSize: const Size(44, 32),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(active == null ? l10n.horizonTitle : l10n.horizonDetails,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// ورقة تصحيح الأفق: شرح، ثم قياس، ثم عرض الأثر قبل تطبيقه.
Future<void> showHorizonSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const _HorizonSheet(),
  );
}

class _HorizonSheet extends ConsumerStatefulWidget {
  const _HorizonSheet();

  @override
  ConsumerState<_HorizonSheet> createState() => _HorizonSheetState();
}

class _HorizonSheetState extends ConsumerState<_HorizonSheet> {
  static const _maxFloors = 200, _maxMeters = 1000;

  late final TextEditingController _height;
  late bool _inFloors;
  HorizonMeasurement? _result; // قيس ولم يُطبَّق بعد
  bool _measuring = false;
  double? _progress; // null = يُحدَّد المكان
  String? _error;

  @override
  void initState() {
    super.initState();
    final height =
        ref.read(horizonProvider).measured?.height ?? ObserverHeight.ground;
    _height = TextEditingController(text: localDigits('${height.value}'));
    _inFloors = height.inFloors;
  }

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  /// المُدخل في الحقل، محصوراً في مدى معقول.
  ObserverHeight _entered() {
    final value = (parseLocalizedDouble(_height.text) ?? 0).round();
    return _inFloors
        ? ObserverHeight.floors(value.clamp(0, _maxFloors))
        : ObserverHeight.meters(value.clamp(0, _maxMeters));
  }

  void _measure() {
    FocusScope.of(context).unfocus();
    final height = _entered();
    _height.text = localDigits('${height.value}');
    _run(() => ref.read(horizonProvider.notifier).measure(
        height: height,
        onProgress: (fraction) {
          if (mounted) setState(() => _progress = fraction);
        }));
  }

  /// أكّد المستخدم ارتفاعاً قدّره GPS.
  void _accept(HorizonMeasurement measurement, int meters) {
    _inFloors = false;
    _height.text = localDigits('$meters');
    _run(
        () => ref
            .read(horizonProvider.notifier)
            .withHeight(measurement, ObserverHeight.meters(meters)),
        progress: 1);
  }

  Future<void> _run(Future<HorizonMeasurement> Function() measure,
      {double? progress}) async {
    setState(() {
      _measuring = true;
      _progress = progress;
      _error = null;
      _result = null;
    });
    HorizonMeasurement? result;
    String? error;
    try {
      result = await measure();
    } on HorizonException catch (e) {
      final gps = e.gps;
      error = gps != null
          ? gpsResultMessage(gps)
          : e.unsupported
              ? tr.horizonUnsupported
              : tr.horizonDownloadFailed;
    }
    if (!mounted) return;
    setState(() {
      _measuring = false;
      _result = result;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(horizonProvider);
    final active = ref.watch(activeHorizonProvider);
    final notifier = ref.read(horizonProvider.notifier);
    final result = _result;
    // يُسأل عن الارتفاع أولاً، ثم تُعرض النتيجة.
    final suggested = result?.suggestedMeters;
    final shown = result?.profile ?? active;
    const body = TextStyle(color: AppColors.onDark, fontSize: 14, height: 1.6);
    const small = TextStyle(color: AppColors.muted, fontSize: 12);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.horizonTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.gold)),
            const SizedBox(height: 10),
            Text(l10n.horizonExplanation, style: body),
            const SizedBox(height: 10),
            TextField(
              controller: _height,
              enabled: !_measuring,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: AppColors.onDark),
              decoration: InputDecoration(labelText: l10n.horizonHeight),
              // النتيجة المعروضة تخصّ الارتفاع الذي قيست له.
              onChanged: (_) => setState(() => _result = null),
            ),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(l10n.horizonFloors)),
                ButtonSegment(value: false, label: Text(l10n.horizonMeters)),
              ],
              selected: {_inFloors},
              onSelectionChanged: _measuring
                  ? null
                  : (choice) => setState(() {
                        _inFloors = choice.first;
                        _result = null;
                      }),
            ),
            const SizedBox(height: 14),
            if (_measuring) ...[
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                  switch (_progress) {
                    null => l10n.horizonLocating,
                    final p when p < 1 =>
                      l10n.horizonDownloading(localDigits('${(p * 100).round()}')),
                    _ => l10n.horizonWorking,
                  },
                  textAlign: TextAlign.center,
                  style: small),
            ] else if (result != null && suggested != null) ...[
              Text(l10n.horizonSuggestion(localDigits('$suggested')),
                  style: const TextStyle(
                      color: AppColors.gold, fontSize: 15, height: 1.6)),
            ] else if (shown != null) ...[
              Text(l10n.horizonToday, style: small),
              const SizedBox(height: 4),
              _effect(l10n, PrayerKind.maghrib,
                  shown.sunsetDelay(DateTime.now()), l10n.horizonLater),
              _effect(l10n, PrayerKind.sunrise,
                  shown.sunriseAdvance(DateTime.now()), l10n.horizonEarlier),
              if (!shown.steady) ...[
                const SizedBox(height: 6),
                Text(l10n.horizonUnsteady,
                    style:
                        const TextStyle(color: AppColors.gold, fontSize: 13)),
              ],
            ],
            if (_error != null)
              Text(_error!,
                  style: const TextStyle(color: AppColors.gold, fontSize: 13)),
            const SizedBox(height: 14),
            if (result != null && suggested != null) ...[
              FilledButton(
                onPressed: () => _accept(result, suggested),
                child: Text(l10n.horizonSuggestionYes),
              ),
              TextButton(
                onPressed: () => setState(() => _result =
                    HorizonMeasurement(result.profile, result.uncertainty)),
                child: Text(l10n.horizonSuggestionNo),
              ),
            ] else if (result != null)
              FilledButton(
                onPressed: () {
                  notifier.apply(result.profile);
                  Navigator.pop(context);
                },
                child: Text(l10n.horizonApply),
              )
            else ...[
              FilledButton(
                onPressed: _measuring ? null : _measure,
                child: Text(active == null
                    ? l10n.horizonMeasure
                    : l10n.horizonMeasureAgain),
              ),
              const SizedBox(height: 6),
              Text(l10n.horizonDownloadNote,
                  textAlign: TextAlign.center, style: small),
            ],
            if (result != null && suggested == null)
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.cancel),
              )
            else if (result == null && state.measured != null && !_measuring)
              TextButton(
                onPressed: () {
                  notifier.turnOff();
                  Navigator.pop(context);
                },
                child: Text(l10n.horizonTurnOff),
              ),
          ],
        ),
      ),
    );
  }

  Widget _effect(AppLocalizations l10n, PrayerKind kind, Duration shift,
      String Function(String) describe) {
    final minutes = _minutes(shift);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(prayerName(kind),
              style: const TextStyle(color: AppColors.onDark, fontSize: 15)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
                minutes == null ? l10n.horizonNoChange : describe(minutes),
                textAlign: TextAlign.end,
                style: TextStyle(
                    color: minutes == null ? AppColors.muted : AppColors.gold,
                    fontSize: 15,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
