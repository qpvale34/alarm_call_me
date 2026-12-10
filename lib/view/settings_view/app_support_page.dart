import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'settings_subpages.dart';

enum AppSupportSection {
  help(Icons.help_outline_rounded, ['notes', 'reminders', 'backup']),
  feedback(Icons.mail_outline_rounded),
  terms(Icons.description_outlined, ['use', 'reminders', 'content', 'store']),
  privacy(Icons.policy_outlined, [
    'storage',
    'permissions',
    'display',
    'exports',
    'providers',
    'ads',
    'rights'
  ]),
  share(Icons.share_outlined),
  otherApps(Icons.apps_rounded);

  const AppSupportSection(this.icon, [this.topics = const []]);

  final IconData icon;
  final List<String> topics;

  String get translationKey => 'appSupport.$name';
  String get titleKey => '$translationKey.title';
}

class AppSupportPage extends StatelessWidget {
  const AppSupportPage({super.key, required this.section});

  static const _contactEmail = 'not.asistani@gmail.com';
  static const _appId = 'com.notecaller.app';
  static const _developerId = String.fromEnvironment(
    'NOTECALLER_PLAY_DEVELOPER_ID',
  );

  static final _storeListing = Uri.https(
    'play.google.com',
    '/store/apps/details',
    {'id': _appId},
  );

  final AppSupportSection section;

  String get _copy => section.translationKey;

  Future<void> _openLink(BuildContext context, Uri uri, String errorKey) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the support page usable when a platform handler is unavailable.
    }
    if (context.mounted) _showMessage(context, errorKey);
  }

  Future<void> _email(BuildContext context) => _openLink(
        context,
        Uri(
          scheme: 'mailto',
          path: _contactEmail,
          query:
              'subject=${Uri.encodeComponent('appSupport.feedback.subject'.tr())}',
        ),
        'appSupport.feedback.unavailable',
      );

  Future<void> _copyEmail(BuildContext context) async {
    try {
      await Clipboard.setData(const ClipboardData(text: _contactEmail));
      if (context.mounted) _showMessage(context, 'appSupport.feedback.copied');
    } catch (_) {
      if (context.mounted) {
        _showMessage(context, 'appSupport.feedback.copyFailed');
      }
    }
  }

  Future<void> _share(BuildContext context) async {
    final button = context.findRenderObject() as RenderBox?;
    final origin = button != null && button.hasSize
        ? button.localToGlobal(Offset.zero) & button.size
        : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'appSupport.share.message'.tr(args: [_storeListing.toString()]),
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (context.mounted) {
        _showMessage(context, 'appSupport.share.unavailable');
      }
    }
  }

  void _showMessage(BuildContext context, String key) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(key.tr())));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsSubpageScaffold(
      title: section.titleKey.tr(),
      icon: section.icon,
      accentColor: Colors.teal,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          for (final topic in section.topics)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      '$_copy.$topic.title'.tr(),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('$_copy.$topic.body'.tr(),
                      style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ..._actions(context),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context) => switch (section) {
        AppSupportSection.help => [
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AppSupportPage(
                    section: AppSupportSection.feedback,
                  ),
                ),
              ),
              icon: const Icon(Icons.mail_outline_rounded),
              label: Text('appSupport.feedback.title'.tr()),
            ),
          ],
        AppSupportSection.feedback => [
            Text('$_copy.description'.tr()),
            const SizedBox(height: 12),
            const SelectableText(_contactEmail,
                textDirection: TextDirection.ltr),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _email(context),
              icon: const Icon(Icons.mail_outline_rounded),
              label: Text('$_copy.open'.tr()),
            ),
            OutlinedButton.icon(
              onPressed: () => _copyEmail(context),
              icon: const Icon(Icons.copy_rounded),
              label: Text('$_copy.copy'.tr()),
            ),
          ],
        AppSupportSection.share => [
            Text('$_copy.description'.tr()),
            const SizedBox(height: 12),
            Builder(
              builder: (context) => FilledButton.icon(
                onPressed: () => _share(context),
                icon: const Icon(Icons.share_outlined),
                label: Text('$_copy.title'.tr()),
              ),
            ),
          ],
        AppSupportSection.otherApps => [
            if (_developerId.isEmpty)
              Text('$_copy.empty'.tr())
            else
              FilledButton.icon(
                onPressed: () => _openLink(
                  context,
                  Uri.https('play.google.com', '/store/apps/dev',
                      {'id': _developerId}),
                  '$_copy.unavailable',
                ),
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text('$_copy.open'.tr()),
              ),
          ],
        AppSupportSection.privacy => [
            const SelectableText(_contactEmail,
                textDirection: TextDirection.ltr),
          ],
        AppSupportSection.terms => [],
      };
}
