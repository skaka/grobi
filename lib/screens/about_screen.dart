import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_language.dart';
import '../core/format_utils.dart';
import '../l10n/l10n.dart';
import '../services/announcements_api.dart' show kAnnouncementsBaseUrl;
import '../theme.dart';

/// بريد التواصل للملاحظات والدعم (يُؤكَّد/يُعدّل حسب الحاجة).
const String _contactEmail = 'info@misoor.com';

/// سياسة الخصوصية (صفحة ثنائية اللغة على موقع التطبيق؛ `#en` للقسم الإنجليزي).
String get _privacyUrl =>
    '$kAnnouncementsBaseUrl/privacy.html${AppLanguage.isArabic ? '' : '#en'}';

/// نصّ النسبة الذي تشترطه بيانات Terrain Tiles، حرفياً:
/// https://github.com/tilezen/joerd/blob/master/docs/attribution.md
const String _terrainAttribution = '''
ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, 1559691, and 1542736;
Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017;
Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich;
Canada terrain data contains information licensed under the Open Government Licence – Canada;
Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers;
Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration;
Mexico terrain data source: INEGI, Continental relief, 2016;
New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved);
Norway terrain data © Kartverket;
United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved;
United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.''';

/// صفحة «عن التطبيق»: الشعار والاسم والوصف والإصدار ورقم البناء وروابط التواصل.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      decoration: BoxDecoration(gradient: backgroundGradient(false)),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: const IconThemeData(color: AppColors.onDark),
          title: Text(l10n.aboutTitle,
              style: const TextStyle(
                  color: AppColors.gold, fontWeight: FontWeight.w700)),
        ),
        body: SafeArea(
          top: false,
          child: FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Image.asset(
                          'assets/icon/icon.png',
                          width: 110,
                          height: 110,
                          errorBuilder: (_, _, _) => const Icon(
                              Icons.wb_twilight,
                              size: 96,
                              color: AppColors.gold),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Text(l10n.appTitle,
                          style: const TextStyle(
                              color: AppColors.onDark,
                              fontSize: 22,
                              fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: Text(
                        info == null
                            ? '…'
                            : l10n.versionBuild(localDigits(info.version),
                                localDigits(info.buildNumber)),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _card(
                      child: Text(
                        l10n.aboutDescription,
                        style: const TextStyle(
                            color: AppColors.onDark, height: 1.7, fontSize: 14),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _sectionTitle(l10n.contactSection),
                    _linkCard(
                      icon: Icons.language,
                      label: l10n.website,
                      value: 'grobi.misoor.com',
                      onTap: () => _launch(Uri.parse(kAnnouncementsBaseUrl)),
                    ),
                    const SizedBox(height: 10),
                    _linkCard(
                      icon: Icons.email_outlined,
                      label: l10n.contactUs,
                      value: _contactEmail,
                      onTap: () =>
                          _launch(Uri(scheme: 'mailto', path: _contactEmail)),
                    ),
                    const SizedBox(height: 10),
                    _linkCard(
                      icon: Icons.privacy_tip_outlined,
                      label: l10n.privacyPolicy,
                      value: 'grobi.misoor.com/privacy.html',
                      onTap: () => _launch(Uri.parse(_privacyUrl)),
                    ),
                    const SizedBox(height: 10),
                    _card(
                      child: ExpansionTile(
                        leading: const Icon(Icons.landscape_outlined,
                            color: AppColors.gold, size: 20),
                        title: Text(l10n.terrainCredits,
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 14)),
                        shape: const Border(),
                        tilePadding: EdgeInsets.zero,
                        children: const [
                          Text(_terrainAttribution,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                  color: AppColors.muted, fontSize: 11)),
                        ],
                      ),
                    ),
                    if (info != null) ...[
                      const SizedBox(height: 16),
                      _sectionTitle(l10n.technicalInfo),
                      _infoCard(l10n.identifier, info.packageName),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  static Future<void> _launch(Uri uri) async {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 4, bottom: 8),
      child: Text(text,
          style: const TextStyle(
              color: AppColors.gold,
              fontSize: 16,
              fontWeight: FontWeight.w700)),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.12)),
      ),
      child: child,
    );
  }

  Widget _linkCard({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return _card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, color: AppColors.gold, size: 20),
              const SizedBox(width: 10),
              Text(label, style: const TextStyle(color: AppColors.muted)),
              const Spacer(),
              Flexible(
                child: Text(value,
                    textDirection: TextDirection.ltr,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.onDark, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.open_in_new, color: AppColors.muted, size: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoCard(String label, String value) {
    return _card(
      child: Row(
        children: [
          Text(label, style: const TextStyle(color: AppColors.muted)),
          const Spacer(),
          Text(value,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  color: AppColors.onDark, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
