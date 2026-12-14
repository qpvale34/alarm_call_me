import 'package:clock_analog/model/template_contact.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('every legacy bundled portrait resolves to a decodable avatar',
      () async {
    for (final contact in TemplateContacts.all) {
      final legacy = contact.imagePath.replaceFirst('.webp', '.png');
      expect(TemplateContacts.resolveImagePath(legacy), contact.imagePath);
      final bytes = await rootBundle.load(contact.imagePath);
      final image = img.decodeWebP(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      expect(image, isNotNull, reason: contact.id);
    }
    for (final path in [null, '/user/manager.png', 'assets/images/other.png']) {
      expect(TemplateContacts.resolveImagePath(path), path);
    }
  });

  test('new Turkish profession templates use bundled portrait assets', () {
    expect(
      TemplateContacts.getById('imam')?.imagePath,
      'assets/images/imam.webp',
    );
    expect(
      TemplateContacts.getById('priest')?.name,
      'contact.priest',
    );
    expect(
      TemplateContacts.getById('priest')?.imagePath,
      'assets/images/priest.webp',
    );
    expect(
      TemplateContacts.getById('pharmacist')?.imagePath,
      'assets/images/eczaci.webp',
    );
    expect(TemplateContacts.defaultContact.id, 'assistant');
  });
}
