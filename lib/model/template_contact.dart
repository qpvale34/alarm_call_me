/// Template contacts that users can choose for their alarm caller
class TemplateContact {
  final String id;
  final String name;
  final String imagePath;
  final String? englishImagePath;

  const TemplateContact({
    required this.id,
    required this.name,
    required this.imagePath,
    this.englishImagePath,
  });

  /// Returns true if the image is an asset (vs custom file path)
  bool get isAssetImage => imagePath.startsWith('assets/');

  String imagePathForLanguage(String languageCode) =>
      languageCode == 'en' ? englishImagePath ?? imagePath : imagePath;
}

/// Predefined template contacts using existing assets
class TemplateContacts {
  static const List<TemplateContact> all = [
    TemplateContact(
      id: 'assistant',
      name: 'contact.assistant',
      imagePath: 'assets/images/asistant.webp',
    ),
    TemplateContact(
      id: 'banker',
      name: 'contact.banker',
      imagePath: 'assets/images/banker.webp',
    ),
    TemplateContact(
      id: 'barber',
      name: 'contact.barber',
      imagePath: 'assets/images/barber.webp',
    ),
    TemplateContact(
      id: 'doctor',
      name: 'contact.doctor',
      imagePath: 'assets/images/doctor.webp',
    ),
    TemplateContact(
      id: 'grocer',
      name: 'contact.grocer',
      imagePath: 'assets/images/grocer.webp',
    ),
    TemplateContact(
      id: 'manager',
      name: 'contact.manager',
      imagePath: 'assets/images/manager.webp',
    ),
    TemplateContact(
      id: 'officer',
      name: 'contact.officer',
      imagePath: 'assets/images/officer.webp',
    ),
    TemplateContact(
      id: 'police',
      name: 'contact.police',
      imagePath: 'assets/images/police.webp',
      englishImagePath: 'assets/images/police_us.webp',
    ),
    TemplateContact(
      id: 'soldier',
      name: 'contact.soldier',
      imagePath: 'assets/images/soldier.webp',
      englishImagePath: 'assets/images/soldier_us.webp',
    ),
    TemplateContact(
      id: 'teacher',
      name: 'contact.teacher',
      imagePath: 'assets/images/teacher.webp',
    ),
    TemplateContact(
      id: 'imam',
      name: 'contact.imam',
      imagePath: 'assets/images/imam.webp',
    ),
    TemplateContact(
      id: 'priest',
      name: 'contact.priest',
      imagePath: 'assets/images/priest.webp',
    ),
    TemplateContact(
      id: 'pharmacist',
      name: 'contact.pharmacist',
      imagePath: 'assets/images/eczaci.webp',
    ),
  ];

  /// Special ID for custom contact (user-selected image)
  static const String customContactId = 'custom';

  /// Older notes and backups store the original bundled portrait paths.
  static String? resolveImagePath(String? path) {
    if (path == null ||
        !path.startsWith('assets/images/') ||
        !path.endsWith('.png')) {
      return path;
    }
    final candidate = '${path.substring(0, path.length - 4)}.webp';
    return all.any((contact) =>
            contact.imagePath == candidate ||
            contact.englishImagePath == candidate)
        ? candidate
        : path;
  }

  /// Get a template contact by ID
  static TemplateContact? getById(String id) {
    for (final contact in all) {
      if (contact.id == id) {
        return contact;
      }
    }
    return null;
  }

  /// Get default contact (first one)
  static TemplateContact get defaultContact => all.first;
}
