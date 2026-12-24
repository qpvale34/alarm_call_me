import 'dart:async';

import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'package:clock_analog/view/common_widget/support_dialog.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/settings_view/data_cleanup_page.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:clock_analog/view/settings_view/settings_subpages.dart';
import 'package:clock_analog/view/settings_view/app_update_page.dart';
import 'package:clock_analog/view/settings_view/privacy_settings_page.dart';
import 'package:clock_analog/services/privacy_service.dart';
import 'package:clock_analog/view/settings_view/alarm_health_page.dart';
import 'package:clock_analog/view/settings_view/app_support_page.dart';
import 'package:clock_analog/view/settings_view/trash_page.dart';
import 'package:clock_analog/view/settings_view/sound_settings_page.dart';
import 'package:clock_analog/view/settings_view/notification_settings_page.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Groups related settings and opens each category on its own page.
class SettingsView extends StatefulWidget {
  final VoiceCustomizationService? prefsService;
  final PermissionService? permissionService;
  final AppUpdateService? updateService;
  final PremiumService? premiumService;

  const SettingsView({
    super.key,
    this.prefsService,
    this.permissionService,
    this.updateService,
    this.premiumService,
  });

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final VoiceCustomizationService _prefsService =
      widget.prefsService ?? VoiceCustomizationService();
  late final PermissionService _permissionService =
      widget.permissionService ?? PermissionService();
  late final AppUpdateService _updateService =
      widget.updateService ?? AppUpdateService.shared;
  PremiumService get _premiumService =>
      widget.premiumService ?? PremiumService.instance;

  late final AppLifecycleListener _lifecycleListener;
  final _permissionCount = ValueNotifier<int?>(null);

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (ModalRoute.isCurrentOf(context) == true) {
          unawaited(_refreshPermissions());
        }
      },
    );
    Future.sync(_prefsService.load).ignore();
    unawaited(_refreshPermissions());
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _permissionCount.dispose();
    super.dispose();
  }

  Future<void> _refreshPermissions() async {
    try {
      final statuses = await _permissionService.getPermissionStatuses();
      const coreKeys = [
        'notification',
        'exactAlarm',
        'fullScreenIntent',
        'batteryOptimization',
      ];
      final missing = statuses.isEmpty
          ? null
          : coreKeys.where((key) => statuses[key] == false).length;
      if (!mounted || missing == _permissionCount.value) return;
      setState(() => _permissionCount.value = missing);
    } catch (_) {}
  }

  Future<void> _openSubpage(
    Widget page, {
    Future<void> Function()? refresh,
  }) async {
    final route = MaterialPageRoute<void>(builder: (_) => page);
    await Navigator.of(context).push(route);
    if (refresh == null) return;
    await route.completed;
    if (mounted) await refresh();
  }

  String _currentLanguageLabel(BuildContext context) {
    switch (context.locale.languageCode) {
      case 'en':
        return '🇺🇸 English';
      default:
        return '🇹🇷 Türkçe';
    }
  }

  Widget _buildCategoryIcon({
    Key? key,
    required IconData icon,
    required Color accentColor,
    required Color background,
    required bool isDark,
  }) {
    return DecoratedBox(
      key: key,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.24),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.white.withValues(alpha: 0.85),
            offset: const Offset(-2.5, -2.5),
            blurRadius: 5,
          ),
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.45)
                : Colors.black.withValues(alpha: 0.14),
            offset: const Offset(2.5, 2.5),
            blurRadius: 5,
          ),
        ],
      ),
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(child: Icon(icon, color: accentColor, size: 24)),
      ),
    );
  }

  Widget _buildCategoryBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildCategoryTile({
    required Key key,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    String? badgeText,
    Color? badgeColor,
    bool isPremium = false,
    required VoidCallback onTap,
  }) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedBadgeColor = badgeColor ?? accentColor;
    final titleLabel = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GestureDetector(
        key: key,
        onTap: onTap,
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.black.withValues(alpha: 0.05),
              ),
              boxShadow: [
                BoxShadow(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.white.withValues(alpha: 0.85),
                  offset: const Offset(-3, -3),
                  blurRadius: 6,
                ),
                BoxShadow(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.45)
                      : Colors.black.withValues(alpha: 0.14),
                  offset: const Offset(3, 3),
                  blurRadius: 6,
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  _buildCategoryIcon(
                    key: Key('settings_icon_${(key as ValueKey).value}'),
                    icon: icon,
                    accentColor: accentColor,
                    background: bg,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        isPremium
                            ? PremiumLabel(child: titleLabel)
                            : titleLabel,
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(height: 6),
                          _buildCategoryBadge(badgeText, resolvedBadgeColor),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.grey.shade500,
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryGroup({
    required String group,
    required IconData icon,
    required Color accentColor,
    required List<Widget> Function() buildChildren,
    String? badgeText,
    Color? badgeColor,
  }) {
    final titleKey = 'settingsHub.groups.${group}Title';
    return _buildCategoryTile(
      key: Key('settings_group_$group'),
      icon: icon,
      accentColor: accentColor,
      title: titleKey.tr(),
      subtitle: 'settingsHub.groups.${group}Summary'.tr(),
      badgeText: badgeText,
      badgeColor: badgeColor,
      onTap: () => showDialog<void>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) {
          final title = titleKey.tr(context: dialogContext);
          final radius = BorderRadius.circular(26);
          return Dialog(
            key: Key('settings_dialog_$group'),
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(dialogContext).height * .86,
              ),
              child: Neumorphic(
                style: NeumorphicStyle(
                  color: Theme.of(dialogContext).scaffoldBackgroundColor,
                  depth: 8,
                  intensity: .75,
                  boxShape: NeumorphicBoxShape.roundRect(radius),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(icon, color: accentColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Semantics(
                            header: true,
                            namesRoute: true,
                            child: Text(
                              title,
                              style:
                                  Theme.of(dialogContext).textTheme.titleLarge,
                            ),
                          ),
                        ),
                        CloseButton(
                          onPressed: () => Navigator.pop(dialogContext),
                        ),
                      ],
                    ),
                    const Divider(),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                        child: ValueListenableBuilder<int?>(
                          valueListenable: _permissionCount,
                          builder: (_, __, ___) =>
                              Column(children: buildChildren()),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String? get permBadge => _permissionCount.value == null
      ? null
      : _permissionCount.value == 0
          ? trOrFallback('settingsHub.badgePermissionsOk', 'Tamam')
          : trOrFallback(
              'settingsHub.badgePermissionsMissing',
              '{count} eksik',
            ).replaceAll('{count}', '${_permissionCount.value}');
  Color get permBadgeColor =>
      _permissionCount.value == 0 ? Colors.green.shade700 : Colors.deepOrange;

  double _contentInset(double width) => width <= 800
      ? 20
      : ((width - 760) / 2).clamp(20, double.infinity).toDouble();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      // Size the categories from the viewport without reacting to scroll offsets.
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: _contentInset(constraints.maxWidth),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: _buildCategories(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 18),
        child: Row(
          children: [
            Neumorphic(
              key: const Key('settings_header_neumorphic_icon'),
              style: NeumorphicStyle(
                depth: 3.5,
                intensity: 0.72,
                surfaceIntensity: 0.25,
                shape: NeumorphicShape.convex,
                color: Theme.of(context).scaffoldBackgroundColor,
                boxShape:
                    NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
                border: NeumorphicBorder(
                  color: Colors.pinkAccent.withValues(alpha: 0.22),
                  width: 1.0,
                ),
              ),
              child: const SizedBox(
                width: 46,
                height: 46,
                child: Center(
                  child: Icon(
                    Icons.settings_rounded,
                    color: Colors.pinkAccent,
                    size: 24,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trOrFallback('app.settings', 'Ayarlar'),
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    trOrFallback(
                      'settingsHub.subtitle',
                      'İlgili ayar sayfasını açmak için bir kategori seçin',
                    ),
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  List<Widget> _buildCategories(BuildContext context) => [
        Column(
          children: [
            _buildHeader(context),
            ListenableBuilder(
              listenable: _premiumService,
              builder: (context, _) => _buildCategoryTile(
                key: const Key('settings_tab_premium'),
                isPremium: true,
                icon: Icons.workspace_premium_outlined,
                accentColor: Colors.deepOrange,
                title: 'premium.title'.tr(),
                subtitle: 'premium.summary'.tr(),
                badgeText:
                    _premiumService.unlocked ? 'premium.active'.tr() : null,
                onTap: () => PremiumPage.open(
                  Navigator.of(context),
                  service: _premiumService,
                ),
              ),
            ),
            ListenableBuilder(
              listenable: _premiumService,
              builder: (context, _) => _premiumService.unlocked
                  ? const SizedBox.shrink()
                  : _buildCategoryTile(
                      key: const Key('settings_tab_support'),
                      icon: Icons.favorite_rounded,
                      accentColor: Colors.pinkAccent,
                      title: 'support.title'.tr(),
                      subtitle: 'support.summary'.tr(),
                      onTap: () =>
                          openSupportSettings(context, _premiumService),
                    ),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_tutorial'),
              icon: Icons.school_rounded,
              accentColor: Colors.teal,
              title: 'tutorial.settingsTitle'.tr(),
              subtitle: 'tutorial.settingsSubtitle'.tr(),
              onTap: () => _openSubpage(const TutorialView()),
            ),
          ],
        ),
        _buildCategoryGroup(
          group: 'sound',
          icon: Icons.volume_up_rounded,
          accentColor: Colors.deepPurple,
          buildChildren: () => [
            _buildCategoryTile(
              key: const Key('settings_tab_voice'),
              icon: Icons.record_voice_over_rounded,
              accentColor: Colors.indigo,
              title: 'settingsHub.readerVoiceTitle'.tr(),
              subtitle: 'settingsHub.readerVoiceSubtitle'.tr(),
              onTap: () =>
                  _openSubpage(VoiceSettingsPage(prefsService: _prefsService)),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_sound'),
              icon: Icons.volume_up_rounded,
              accentColor: Colors.deepPurple,
              title: trOrFallback('settingsHub.soundTitle', 'Ses ve Arama'),
              subtitle: trOrFallback(
                'settingsHub.soundSubtitle',
                'Ses seviyesi, zil sesi, titreşim ve sessize alma tuşu',
              ),
              onTap: () =>
                  _openSubpage(SoundSettingsPage(prefsService: _prefsService)),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_notifications'),
              icon: Icons.notifications_outlined,
              accentColor: Colors.deepPurple,
              title: 'notificationSettings.title'.tr(),
              subtitle: 'notificationSettings.summary'.tr(),
              onTap: () => _openSubpage(
                const NotificationSettingsPage(),
                refresh: _refreshPermissions,
              ),
            ),
            ValueListenableBuilder<UserCustomizationPreferences>(
              valueListenable: _prefsService.notifier,
              builder: (context, prefs, _) => _buildCategoryTile(
                key: const Key('settings_tab_personalization'),
                icon: Icons.tune_rounded,
                accentColor: Colors.teal,
                title: trOrFallback(
                  'settingsHub.personalizationTitle',
                  'Arama & Editör Kişiselleştirme',
                ),
                subtitle: trOrFallback(
                  'settingsHub.personalizationSubtitle',
                  'Erteleme süreleri, varsayılan kişi, titreşim ve açılış ayarları',
                ),
                badgeText: '${prefs.snoozePresets.length} snooze',
                badgeColor: Colors.teal.shade700,
                onTap: () => _openSubpage(
                  PersonalizationSettingsPage(prefsService: _prefsService),
                ),
              ),
            ),
          ],
        ),
        _buildCategoryGroup(
          group: 'security',
          icon: Icons.security_rounded,
          accentColor: Colors.deepOrange,
          badgeText: (_permissionCount.value ?? 0) > 0 ? permBadge : null,
          badgeColor: permBadgeColor,
          buildChildren: () => [
            _buildCategoryTile(
              key: const Key('settings_tab_alarm_health'),
              icon: Icons.health_and_safety_rounded,
              accentColor: Colors.green,
              title: 'alarm_health_title'.tr(),
              subtitle: 'recovery.healthSubtitle'.tr(),
              onTap: () => _openSubpage(
                AlarmHealthPage(permissionService: _permissionService),
                refresh: _refreshPermissions,
              ),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_permissions'),
              icon: Icons.security_rounded,
              accentColor: Colors.deepOrange,
              title: trOrFallback(
                'settingsHub.permissionsTitle',
                'Uygulama İzinleri & Sistem',
              ),
              subtitle: trOrFallback(
                'settingsHub.permissionsSubtitle',
                'Alarm, bildirim, tam ekran arama, pil ve otomatik başlatma',
              ),
              badgeText: permBadge,
              badgeColor: permBadgeColor,
              onTap: () => _openSubpage(
                PermissionsSettingsPage(permissionService: _permissionService),
                refresh: _refreshPermissions,
              ),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_privacy'),
              icon: Icons.fingerprint_rounded,
              accentColor: Colors.indigo,
              title: 'privacy'.tr(),
              subtitle: 'recovery.privacySubtitle'.tr(),
              onTap: () => _openSubpage(
                PrivacySettingsPage(
                  service: PrivacyService.instance,
                  onWidgetPrivacyChanged: () =>
                      context.read<NoteCubit>().updateHomeWidget(null, true),
                ),
              ),
            ),
          ],
        ),
        _buildCategoryGroup(
          group: 'data',
          icon: Icons.cloud_sync_rounded,
          accentColor: Colors.teal,
          buildChildren: () => [
            _buildCategoryTile(
              key: const Key('settings_tab_backup'),
              isPremium: true,
              icon: Icons.cloud_sync_rounded,
              accentColor: Colors.amber.shade800,
              title: trOrFallback(
                'settingsHub.backupTitle',
                'Yedekleme & Google Keep Aktarımı',
              ),
              subtitle: trOrFallback(
                'settingsHub.backupSubtitle',
                'Şifreli yedek dışa/içe aktarma ve Keep notlarını yükleme',
              ),
              onTap: () => _openSubpage(const BackupAndImportSettingsPage()),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_trash'),
              icon: Icons.restore_from_trash_rounded,
              accentColor: Colors.teal,
              title: 'trash.title'.tr(),
              subtitle: 'recovery.trashSubtitle'.tr(),
              onTap: () => _openSubpage(const TrashPage()),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_data_cleanup'),
              icon: Icons.delete_sweep_rounded,
              accentColor: Colors.deepOrange,
              title: trOrFallback(
                  'settingsHub.dataCleanupTitle', 'Veri Temizleme'),
              subtitle: 'settingsHub.dataCleanupSubtitle'.tr(),
              onTap: () => _openSubpage(const DataCleanupPage()),
            ),
          ],
        ),
        _buildCategoryGroup(
          group: 'app',
          icon: Icons.settings_rounded,
          accentColor: Colors.indigo,
          buildChildren: () => [
            _buildCategoryTile(
              key: const Key('settings_tab_language'),
              icon: Icons.language_rounded,
              accentColor: Colors.indigo,
              title: trOrFallback('settingsHub.languageTitle', 'Uygulama Dili'),
              subtitle: trOrFallback(
                'settingsHub.languageSubtitle',
                'Switch interface language between Türkçe and English',
              ),
              badgeText: _currentLanguageLabel(context),
              badgeColor: Colors.indigo,
              onTap: () => _openSubpage(const LanguageSettingsPage()),
            ),
            _buildCategoryTile(
              key: const Key('settings_tab_app_update'),
              icon: Icons.system_update_rounded,
              accentColor: Colors.blue,
              title: 'appUpdate.pageTitle'.tr(),
              subtitle: 'appUpdate.summary'.tr(),
              onTap: () => _openSubpage(AppUpdatePage(service: _updateService)),
            ),
          ],
        ),
        _buildCategoryGroup(
          group: 'support',
          icon: Icons.help_outline_rounded,
          accentColor: Colors.teal,
          buildChildren: () => [
            for (final section in AppSupportSection.values)
              _buildCategoryTile(
                key: Key('settings_tab_support_${section.name}'),
                icon: section.icon,
                accentColor: Colors.teal,
                title: section.titleKey.tr(),
                subtitle: '${section.translationKey}.summary'.tr(),
                onTap: () => _openSubpage(AppSupportPage(section: section)),
              ),
          ],
        ),
      ];
}
