import 'dart:io';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/app_language.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:clock_analog/services/quick_voice_preferences.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/settings_view/integration_settings_panel.dart';
import 'package:clock_analog/view/settings_view/reminder_setup_page.dart';
import 'package:clock_analog/view/settings_view/voice_and_customization_panel.dart';
import 'package:clock_analog/view/settings_view/widgets/permission_status_card.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Shared scaffold wrapper for dedicated settings sub-pages pushed from the
/// main [SettingsView] category hub.
class SettingsSubpageScaffold extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accentColor;
  final Widget child;

  const SettingsSubpageScaffold({
    super.key,
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          key: const Key('settings_subpage_back_btn'),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: Theme.of(context).iconTheme.color ?? Colors.black87,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Neumorphic(
              key: const Key('settings_subpage_header_icon'),
              style: NeumorphicStyle(
                depth: 3,
                intensity: 0.70,
                surfaceIntensity: 0.25,
                shape: NeumorphicShape.convex,
                color: bg,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(11),
                ),
                border: NeumorphicBorder(
                  color: accentColor.withValues(alpha: 0.24),
                  width: 1.0,
                ),
              ),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: Icon(icon, size: 19, color: accentColor),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).textTheme.titleLarge?.color ??
                      Colors.black87,
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(child: child),
    );
  }
}

class VoiceSettingsPage extends StatelessWidget {
  const VoiceSettingsPage({super.key, this.prefsService});

  final VoiceCustomizationService? prefsService;

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'settingsHub.readerVoiceTitle'.tr(),
      icon: Icons.record_voice_over_rounded,
      accentColor: Colors.pinkAccent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          VoiceAndCustomizationPanel(
            section: VoiceCustomizationSection.voiceAndTest,
            prefsService: prefsService,
          ),
        ],
      ),
    );
  }
}

/// 2. Dedicated Call & Editor Personalization page.
class PersonalizationSettingsPage extends StatelessWidget {
  const PersonalizationSettingsPage({super.key, this.prefsService});

  final VoiceCustomizationService? prefsService;

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: trOrFallback(
        'settingsHub.personalizationTitle',
        'Arama & Editör Kişiselleştirme',
      ),
      icon: Icons.tune_rounded,
      accentColor: Colors.teal,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          const _QuickNoteTimeTile(
              kind: 'default',
              icon: Icons.schedule_rounded,
              load: QuickNotePreferences.load,
              save: QuickNotePreferences.save),
          const SizedBox(height: 12),
          const _QuickNoteTimeTile(
              kind: 'morning',
              icon: Icons.wb_sunny_outlined,
              load: QuickNotePreferences.loadMorning,
              save: QuickNotePreferences.saveMorning),
          const SizedBox(height: 12),
          const _QuickNoteTimeTile(
              kind: 'evening',
              icon: Icons.nightlight_outlined,
              load: QuickNotePreferences.loadEvening,
              save: QuickNotePreferences.saveEvening),
          const SizedBox(height: 12),
          const _QuickNoteTimeTile(
              kind: 'voice',
              icon: Icons.mic_none_rounded,
              load: QuickVoicePreferences.load,
              save: QuickVoicePreferences.save),
          const SizedBox(height: 12),
          VoiceAndCustomizationPanel(
            section: VoiceCustomizationSection.callAndEditor,
            prefsService: prefsService,
          ),
        ],
      ),
    );
  }
}

class _QuickNoteTimeTile extends StatefulWidget {
  const _QuickNoteTimeTile(
      {required this.kind,
      required this.icon,
      required this.load,
      required this.save});

  final String kind;
  final IconData icon;
  final Future<TimeOfDay> Function() load;
  final Future<bool> Function(TimeOfDay) save;

  @override
  State<_QuickNoteTimeTile> createState() => _QuickNoteTimeTileState();
}

class _QuickNoteTimeTileState extends State<_QuickNoteTimeTile> {
  TimeOfDay? _time;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _loadTime();
  }

  Future<void> _loadTime() async {
    final time = await widget.load();
    if (mounted) setState(() => _time = time);
  }

  Future<void> _pickTime() async {
    setState(() => _editing = true);
    final selected =
        await showTimePicker(context: context, initialTime: _time!);
    if (!mounted) return;
    final saved = selected != null && await widget.save(selected);
    if (!mounted) return;
    setState(() {
      if (saved) _time = selected;
      _editing = false;
    });
    if (selected != null && !saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('quickNote.defaultTimeSaveError'.tr())),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Neumorphic(
        style: NeumorphicStyle(
          color: Theme.of(context).scaffoldBackgroundColor,
          depth: 2,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
        ),
        child: ListTile(
          key: Key('settings_quick_note_${widget.kind}_time'),
          leading: Icon(widget.icon),
          title: Text('quickNote.${widget.kind}TimeTitle'.tr()),
          subtitle: Text('quickNote.${widget.kind}TimeSummary'.tr()),
          trailing: _time == null ? null : Text(_time!.format(context)),
          onTap: _time == null || _editing ? null : _pickTime,
        ),
      );
}

/// 3. Dedicated App Language selector page.
class LanguageSettingsPage extends StatelessWidget {
  const LanguageSettingsPage({super.key});

  static const _languages =
      <({Locale locale, String flag, String name, String nativeDesc})>[
    (
      locale: Locale('tr'),
      flag: '🇹🇷',
      name: 'Türkçe',
      nativeDesc: 'Varsayılan Türkçe arayüz',
    ),
    (
      locale: Locale('en'),
      flag: '🇺🇸',
      name: 'English',
      nativeDesc: 'English user interface',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final currentLocale = context.locale;
    return SettingsSubpageScaffold(
      title: trOrFallback('settingsHub.languageTitle', 'Uygulama Dili'),
      icon: Icons.language_rounded,
      accentColor: Colors.indigo,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            trOrFallback(
              'settingsHub.languageSubtitle',
              'Switch interface language between Türkçe and English',
            ),
            style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 16),
          for (final item in _languages)
            _buildLanguageCard(
              context,
              flag: item.flag,
              name: item.name,
              description: item.nativeDesc,
              locale: item.locale,
              isSelected:
                  currentLocale.languageCode == item.locale.languageCode,
            ),
        ],
      ),
    );
  }

  Widget _buildLanguageCard(
    BuildContext context, {
    required String flag,
    required String name,
    required String description,
    required Locale locale,
    required bool isSelected,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GestureDetector(
        key: Key('lang_option_${locale.languageCode}'),
        onTap: () async {
          await context.setLocale(locale);
          await AppLanguage.syncAndroid(locale);
          try {
            if (context.mounted) {
              await context.read<NoteCubit>().updateHomeWidget(
                    context,
                    true,
                  );
            }
          } catch (e) {
            AppLogger.log('Error updating home widget locale: $e');
          }
        },
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: isSelected ? -3 : 4,
            intensity: 0.65,
            color: Theme.of(context).scaffoldBackgroundColor,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
            border: isSelected
                ? NeumorphicBorder(
                    color: colorScheme.primary.withValues(alpha: 0.55),
                    width: 2,
                  )
                : const NeumorphicBorder.none(),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Text(flag, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: isSelected ? colorScheme.primary : Colors.grey.shade400,
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 4. Dedicated Permissions & System Health page.
class PermissionsSettingsPage extends StatefulWidget {
  final PermissionService? permissionService;

  const PermissionsSettingsPage({super.key, this.permissionService});

  @override
  State<PermissionsSettingsPage> createState() =>
      _PermissionsSettingsPageState();
}

class _PermissionsSettingsPageState extends State<PermissionsSettingsPage>
    with WidgetsBindingObserver {
  late final PermissionService _permissionService =
      widget.permissionService ?? PermissionService();
  Map<String, bool> _permissionStatuses = <String, bool>{};
  bool _isLoading = true;
  bool _permissionActionBusy = false;
  int _permissionStatusRead = 0;
  int? _androidSdk;
  bool _isXiaomi = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDeviceInfo();
    _loadPermissionStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadPermissionStatuses();
  }

  Future<void> _loadDeviceInfo() async {
    if (!Platform.isAndroid) return;
    try {
      final deviceInfo = DeviceInfoPlugin();
      final androidInfo = await deviceInfo.androidInfo;
      final manufacturer = androidInfo.manufacturer.toLowerCase();
      if (!mounted) return;
      setState(() {
        _androidSdk = androidInfo.version.sdkInt;
        _isXiaomi = manufacturer.contains('xiaomi') ||
            manufacturer.contains('redmi') ||
            manufacturer.contains('poco');
      });
    } catch (_) {}
  }

  Future<void> _loadPermissionStatuses() async {
    final read = ++_permissionStatusRead;
    Map<String, bool> statuses;
    try {
      statuses = await _permissionService.getPermissionStatuses();
    } catch (_) {
      statuses = const {};
    }
    if (!mounted || read != _permissionStatusRead) return;
    setState(() {
      _permissionStatuses = statuses;
      _isLoading = false;
    });
  }

  Future<void> _managePermission(String permissionKey) async {
    if (_permissionActionBusy) return;
    _permissionActionBusy = true;
    var opened = false;
    try {
      opened = await _permissionService.openPermissionSettings(permissionKey);
    } catch (error) {
      AppLogger.log('Could not open permission settings: $error');
    } finally {
      _permissionActionBusy = false;
    }
    if (!mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('alarm_health_permission_failed'.tr())),
        );
    }
    await _loadPermissionStatuses();
  }

  Widget _buildPermissionItem({
    required String title,
    required String description,
    required String permissionKey,
    required IconData icon,
  }) {
    final sdk = _androidSdk;
    final automatic = sdk != null &&
        switch (permissionKey) {
          'exactAlarm' => sdk < 31,
          'fullScreenIntent' => sdk < 34,
          _ => false,
        };
    return PermissionStatusCard(
      key: ValueKey('permission-$permissionKey'),
      title: title,
      description: automatic
          ? '$description\n${'permissions.automatic'.tr()}'
          : description,
      icon: icon,
      isGranted: _permissionStatuses[permissionKey],
      onManage: automatic ? null : () => _managePermission(permissionKey),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: trOrFallback(
        'settingsHub.permissionsTitle',
        'Uygulama İzinleri & Sistem',
      ),
      icon: Icons.security_rounded,
      accentColor: Colors.deepOrange,
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
              children: [
                // Permissions Header Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Colors.pinkAccent, Colors.deepOrange],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.security,
                        color: Colors.white,
                        size: 40,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              trOrFallback(
                                'app.permissions',
                                'Uygulama İzinleri',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              trOrFallback(
                                'app.permissionsDesc',
                                'Alarmların düzgün çalışması için gerekli izinler',
                              ),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                if (Platform.isAndroid)
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => ReminderSetupPage(
                          permissionService: _permissionService,
                          firstRun: false,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.tune),
                    label: Text('reminderSetup.title'.tr()),
                  ),
                TextButton.icon(
                  onPressed: _loadPermissionStatuses,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(
                    trOrFallback(
                      'permissions.checkAll',
                      'Tüm İzinleri Kontrol Et',
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                _buildPermissionItem(
                  title: trOrFallback('permissions.microphone', 'Mikrofon'),
                  description: trOrFallback(
                    'permissions.microphoneDesc',
                    'Sesli not kaydetmek için gerekli',
                  ),
                  permissionKey: 'microphone',
                  icon: Icons.mic,
                ),
                _buildPermissionItem(
                  title:
                      trOrFallback('permissions.notification', 'Bildirimler'),
                  description: trOrFallback(
                    'permissions.notificationDesc',
                    'Alarm bildirimleri için gerekli',
                  ),
                  permissionKey: 'notification',
                  icon: Icons.notifications_active,
                ),
                _buildPermissionItem(
                  title: trOrFallback('permissions.exactAlarm', 'Kesin Alarm'),
                  description: trOrFallback(
                    'permissions.exactAlarmDesc',
                    'Alarmların tam zamanında çalması için gerekli',
                  ),
                  permissionKey: 'exactAlarm',
                  icon: Icons.alarm,
                ),
                _buildPermissionItem(
                  title:
                      trOrFallback('permissions.battery', 'Pil Optimizasyonu'),
                  description: trOrFallback(
                    'permissions.batteryDesc',
                    'Pil optimizasyonunu değiştirmek isteğe bağlıdır.',
                  ),
                  permissionKey: 'batteryOptimization',
                  icon: Icons.battery_alert,
                ),
                _buildPermissionItem(
                  title: trOrFallback('permissions.camera', 'Kamera'),
                  description: trOrFallback(
                    'permissions.cameraDesc',
                    'Fotoğraf çekmek için isteğe bağlı',
                  ),
                  permissionKey: 'camera',
                  icon: Icons.camera_alt,
                ),
                if (Platform.isAndroid)
                  _buildPermissionItem(
                    title: trOrFallback(
                      'permissions.fullScreenIntent',
                      'Tam Ekran Arama',
                    ),
                    description: trOrFallback(
                      'permissions.fullScreenIntentDesc',
                      'Kilit ekranında aramanın görünmesi için gerekli (Android 14+)',
                    ),
                    permissionKey: 'fullScreenIntent',
                    icon: Icons.fullscreen,
                  ),

                if (_isXiaomi)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.orange),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.orange,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              trOrFallback(
                                'permissions.xiaomiWarning',
                                'Xiaomi/Redmi cihazlarda "Diğer izinler" menüsünden "Kilit Ekranında Göster" iznini manuel olarak vermelisiniz.',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.orange,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          NeumorphicButton(
                            onPressed: () =>
                                _managePermission('miuiOtherPermissions'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            style: NeumorphicStyle(
                              depth: 4,
                              intensity: 0.6,
                              boxShape: NeumorphicBoxShape.roundRect(
                                BorderRadius.circular(8),
                              ),
                              color: Color.alphaBlend(
                                Colors.purple.withValues(alpha: 0.1),
                                Theme.of(context).scaffoldBackgroundColor,
                              ),
                            ),
                            child: Text(
                              trOrFallback('permissions.open', 'Aç'),
                              style: const TextStyle(
                                color: Colors.purple,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Auto-Start Card
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Neumorphic(
                    style: NeumorphicStyle(
                      depth: 4,
                      intensity: 0.65,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                        BorderRadius.circular(16),
                      ),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Neumorphic(
                          style: NeumorphicStyle(
                            depth: 3,
                            intensity: 0.70,
                            surfaceIntensity: 0.25,
                            shape: NeumorphicShape.convex,
                            color: Theme.of(context).scaffoldBackgroundColor,
                            boxShape: NeumorphicBoxShape.roundRect(
                              BorderRadius.circular(13),
                            ),
                            border: NeumorphicBorder(
                              color: Colors.purple.withValues(alpha: 0.24),
                              width: 1.0,
                            ),
                          ),
                          child: const SizedBox(
                            width: 50,
                            height: 50,
                            child: Center(
                              child: Icon(
                                Icons.rocket_launch,
                                color: Colors.purple,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      trOrFallback(
                                        'permissions.autoStart',
                                        'Otomatik Başlatma',
                                      ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.warning,
                                    color: Colors.purple,
                                    size: 18,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                trOrFallback(
                                  'permissions.autoStartDesc',
                                  'Xiaomi, Samsung, Huawei için tam ekran alarm ve ana ekran widget yenilenmesi',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        NeumorphicButton(
                          onPressed: () async {
                            await _permissionService.openAutoStartSettings();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  trOrFallback(
                                    'info.enableFromList',
                                    'Lütfen uygulamayı listeden etkinleştirin',
                                  ),
                                ),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          },
                          style: NeumorphicStyle(
                            depth: 4,
                            intensity: 0.6,
                            color: Color.alphaBlend(
                              Colors.purple.withValues(alpha: 0.1),
                              Theme.of(context).scaffoldBackgroundColor,
                            ),
                            boxShape: NeumorphicBoxShape.roundRect(
                              BorderRadius.circular(8),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(
                            trOrFallback('permissions.open', 'Aç'),
                            style: const TextStyle(
                              color: Colors.purple,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.shade100),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.blue.shade700),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          trOrFallback(
                            'info.manualPermission',
                            'Bazı izinler sistem ayarlarından manuel olarak verilmesi gerekebilir.',
                          ),
                          style: TextStyle(
                            color: Colors.blue.shade700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// 5. Dedicated Backup & Google Keep Import page.
class BackupAndImportSettingsPage extends StatelessWidget {
  const BackupAndImportSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: trOrFallback(
        'settingsHub.backupTitle',
        'Yedekleme & Google Keep Aktarımı',
      ),
      icon: Icons.cloud_sync_rounded,
      accentColor: Colors.amber.shade800,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: const [IntegrationSettingsPanel()],
      ),
    );
  }
}
