import 'dart:collection';

import 'package:flutter/widgets.dart';

enum NoteBlockType {
  paragraph,
  checklist,
  bullet,
  heading,
}

class NoteBlock {
  final int lineIndex;
  final NoteBlockType type;
  final String text;
  final bool isChecked;
  final int headingLevel;

  const NoteBlock({
    required this.lineIndex,
    required this.type,
    required this.text,
    this.isChecked = false,
    this.headingLevel = 0,
  });
}

enum NoteInlineTokenType {
  plain,
  url,
  email,
  phone,
  hashtag,
}

class NoteInlineToken {
  final NoteInlineTokenType type;
  final String text;
  final String? launchValue;

  const NoteInlineToken({
    required this.type,
    required this.text,
    this.launchValue,
  });
}

class NoteChecklistStats {
  final int total;
  final int completed;

  const NoteChecklistStats({
    required this.total,
    required this.completed,
  });

  bool get hasChecklist => total > 0;
  bool get isAllCompleted => total > 0 && completed == total;
  double get progress => total == 0 ? 0.0 : completed / total;
}

/// Pure-Dart parser & mutator for interactive note content.
///
/// Supports Google Keep imports (`☐` / `☑` / `#tags`), Markdown checklists
/// (`[ ]` / `[x]` / `- [ ]` / `- [x]`), headings (`# `), bullet lists (`• `,
/// `- `, `* `), and inline URLs, phone numbers, emails, and `#hashtags`.
class InteractiveNoteParser {
  static final RegExp _uncheckedBoxRe = RegExp(
    r'^(\s*)(?:(-\s*)\[\s\]\s*|\[\s\]\s*|☐\s*)(.*)$',
  );
  static final RegExp _checkedBoxRe = RegExp(
    r'^(\s*)(?:(-\s*)\[[xX]\]\s*|\[[xX]\]\s*|☑\s*)(.*)$',
  );
  static final RegExp _headingRe = RegExp(r'^(\s*)(#{1,3})\s+(.+)$');
  static final RegExp _bulletRe = RegExp(r'^(\s*)(?:[•●▪]\s+|-\s+|\*\s+)(.+)$');

  // Inline entity patterns combined in priority order:
  // 1) URL, 2) Email, 3) Hashtag, 4) Phone number.
  static final RegExp _inlineEntityRe = RegExp(
    r'(https?:\/\/[^\s<>()]+|www\.[^\s<>()]+)'
    r'|([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'
    r'|((?:(?<=^)|(?<=\s))#[A-Za-z0-9_\u00C0-\u024F\u0600-\u06FF-]+)'
    r'|((?:(?<=^)|(?<=[\s(,;]))(?:\+?\d[\d\s\-().]{6,17}\d)(?=$|[\s),;.!?]))',
    unicode: true,
  );

  static final RegExp _dateLikeRe = RegExp(
    r'^(?:\d{1,2}[./-]\d{1,2}[./-]\d{2,4}|\d{4}[./-]\d{1,2}[./-]\d{1,2})$',
  );

  static final RegExp _trailingUrlPunctRe = RegExp(r'[.,!?;:)\]]+$');

  static const int _maxBlockCacheEntries = 64;
  static const int _maxInlineCacheEntries = 128;
  static final LinkedHashMap<String, List<NoteBlock>> _blockCache =
      LinkedHashMap<String, List<NoteBlock>>();
  static final LinkedHashMap<String, List<NoteInlineToken>> _inlineCache =
      LinkedHashMap<String, List<NoteInlineToken>>();

  /// Parses [content] into structured non-empty visual blocks while retaining
  /// each block's exact original line index for lossless mutation.
  static List<NoteBlock> parseBlocks(String content) {
    if (content.isEmpty) return const <NoteBlock>[];
    final cached = _blockCache.remove(content);
    if (cached != null) {
      _blockCache[content] = cached;
      return cached;
    }

    final rawLines = content.split('\n');
    final blocks = <NoteBlock>[];

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i];
      if (line.trim().isEmpty) continue;

      final unchecked = _uncheckedBoxRe.firstMatch(line);
      if (unchecked != null) {
        blocks.add(NoteBlock(
          lineIndex: i,
          type: NoteBlockType.checklist,
          text: (unchecked.group(3) ?? '').trimRight(),
          isChecked: false,
        ));
        continue;
      }

      final checked = _checkedBoxRe.firstMatch(line);
      if (checked != null) {
        blocks.add(NoteBlock(
          lineIndex: i,
          type: NoteBlockType.checklist,
          text: (checked.group(3) ?? '').trimRight(),
          isChecked: true,
        ));
        continue;
      }

      final heading = _headingRe.firstMatch(line);
      if (heading != null) {
        blocks.add(NoteBlock(
          lineIndex: i,
          type: NoteBlockType.heading,
          text: (heading.group(3) ?? '').trim(),
          headingLevel: (heading.group(2) ?? '#').length,
        ));
        continue;
      }

      final bullet = _bulletRe.firstMatch(line);
      if (bullet != null) {
        blocks.add(NoteBlock(
          lineIndex: i,
          type: NoteBlockType.bullet,
          text: (bullet.group(2) ?? '').trim(),
        ));
        continue;
      }

      blocks.add(NoteBlock(
        lineIndex: i,
        type: NoteBlockType.paragraph,
        text: line.trimRight(),
      ));
    }

    final result = List<NoteBlock>.unmodifiable(blocks);
    if (_blockCache.length >= _maxBlockCacheEntries) {
      _blockCache.remove(_blockCache.keys.first);
    }
    _blockCache[content] = result;
    return result;
  }

  /// Counts total and completed checklist items in [content].
  static NoteChecklistStats checklistStats(String content) =>
      checklistStatsForBlocks(parseBlocks(content));

  static NoteChecklistStats checklistStatsForBlocks(
      Iterable<NoteBlock> blocks) {
    var total = 0;
    var completed = 0;
    for (final block in blocks) {
      if (block.type == NoteBlockType.checklist) {
        total++;
        if (block.isChecked) completed++;
      }
    }
    return NoteChecklistStats(total: total, completed: completed);
  }

  /// Toggles the checklist item at [lineIndex], preserving the user's original
  /// marker style (`☐`/`☑`, `[ ]`/`[x]`, or `- [ ]`/`- [x]`).
  static String toggleChecklistLine(String content, int lineIndex) {
    final lines = content.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return content;

    final line = lines[lineIndex];
    final leading = RegExp(r'^(\s*)').firstMatch(line)?.group(1) ?? '';
    final rest = line.substring(leading.length);

    if (rest.startsWith('☐')) {
      lines[lineIndex] = '$leading☑${rest.substring(1)}';
    } else if (rest.startsWith('☑')) {
      lines[lineIndex] = '$leading☐${rest.substring(1)}';
    } else if (RegExp(r'^-\s*\[\s\]').hasMatch(rest)) {
      lines[lineIndex] =
          '$leading${rest.replaceFirst(RegExp(r'^-\s*\[\s\]'), '- [x]')}';
    } else if (RegExp(r'^-\s*\[[xX]\]').hasMatch(rest)) {
      lines[lineIndex] =
          '$leading${rest.replaceFirst(RegExp(r'^-\s*\[[xX]\]'), '- [ ]')}';
    } else if (RegExp(r'^\[\s\]').hasMatch(rest)) {
      lines[lineIndex] =
          '$leading${rest.replaceFirst(RegExp(r'^\[\s\]'), '[x]')}';
    } else if (RegExp(r'^\[[xX]\]').hasMatch(rest)) {
      lines[lineIndex] =
          '$leading${rest.replaceFirst(RegExp(r'^\[[xX]\]'), '[ ]')}';
    }

    return lines.join('\n');
  }

  /// Appends a new unchecked checklist item to [content] using the same marker
  /// convention already present in [content] (defaulting to `☐ `).
  static String appendChecklistItem(String content, String itemText) {
    final trimmedItem = itemText.trim();
    if (trimmedItem.isEmpty) return content;

    final usesDashMarkdownBox =
        RegExp(r'^\s*-\s*\[[\sxX]\]', multiLine: true).hasMatch(content);
    final usesPlainMarkdownBox =
        RegExp(r'^\s*\[[\sxX]\]', multiLine: true).hasMatch(content);
    final prefix =
        usesDashMarkdownBox ? '- [ ] ' : (usesPlainMarkdownBox ? '[ ] ' : '☐ ');
    final cleanedContent = content.trimRight();
    if (cleanedContent.isEmpty) {
      return '$prefix$trimmedItem';
    }
    return '$cleanedContent\n$prefix$trimmedItem';
  }

  /// Splits a single block's [text] into plain and interactive inline tokens
  /// (URLs, emails, phone numbers, and `#hashtags`).
  static List<NoteInlineToken> parseInlineTokens(String text) {
    if (text.isEmpty) return const <NoteInlineToken>[];
    final cached = _inlineCache.remove(text);
    if (cached != null) {
      _inlineCache[text] = cached;
      return cached;
    }

    final tokens = <NoteInlineToken>[];
    var cursor = 0;

    for (final match in _inlineEntityRe.allMatches(text)) {
      final rawMatch = match.group(0)!;
      var matchStart = match.start;
      var matchEnd = match.end;
      String tokenText = rawMatch;
      NoteInlineTokenType? tokenType;
      String? launchValue;

      if (match.group(1) != null) {
        // URL — strip trailing sentence punctuation so it stays plain text.
        tokenText = rawMatch.replaceFirst(_trailingUrlPunctRe, '');
        if (tokenText.isEmpty) continue;
        matchEnd = matchStart + tokenText.length;
        tokenType = NoteInlineTokenType.url;
        launchValue = tokenText.toLowerCase().startsWith('http')
            ? tokenText
            : 'https://$tokenText';
      } else if (match.group(2) != null) {
        tokenType = NoteInlineTokenType.email;
        launchValue = 'mailto:$tokenText';
      } else if (match.group(3) != null) {
        tokenType = NoteInlineTokenType.hashtag;
        launchValue = tokenText;
      } else if (match.group(4) != null) {
        final candidate = rawMatch.trim();
        if (_isValidPhoneNumber(candidate)) {
          tokenType = NoteInlineTokenType.phone;
          final leadingSpaces = rawMatch.indexOf(candidate);
          matchStart = match.start + leadingSpaces;
          matchEnd = matchStart + candidate.length;
          tokenText = candidate;
          final cleanedDigits = candidate.replaceAll(RegExp(r'[^\d+]'), '');
          launchValue = 'tel:$cleanedDigits';
        }
      }

      if (tokenType == null) continue;

      if (matchStart > cursor) {
        tokens.add(NoteInlineToken(
          type: NoteInlineTokenType.plain,
          text: text.substring(cursor, matchStart),
        ));
      }
      tokens.add(NoteInlineToken(
        type: tokenType,
        text: tokenText,
        launchValue: launchValue,
      ));
      cursor = matchEnd;
    }

    if (cursor < text.length) {
      tokens.add(NoteInlineToken(
        type: NoteInlineTokenType.plain,
        text: text.substring(cursor),
      ));
    }

    final result = List<NoteInlineToken>.unmodifiable(tokens);
    if (_inlineCache.length >= _maxInlineCacheEntries) {
      _inlineCache.remove(_inlineCache.keys.first);
    }
    _inlineCache[text] = result;
    return result;
  }

  static bool _isValidPhoneNumber(String candidate) {
    if (_dateLikeRe.hasMatch(candidate)) return false;
    final digits = candidate.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) return false;
    // Avoid treating version numbers or pure decimal numbers like 1.2.3.4 as phones.
    if (candidate.contains('.') && !candidate.startsWith('+')) {
      final dotCount = '.'.allMatches(candidate).length;
      if (dotCount >= 2) return false;
    }
    return true;
  }

  /// Inserts or toggles a line prefix (`☐ `, `• `, `# `) at the current cursor
  /// line inside a [TextEditingValue], mimicking Apple Notes / Keep toolbars.
  static TextEditingValue applyLinePrefix(
    TextEditingValue value,
    String prefix,
  ) {
    final text = value.text;
    final selStart =
        value.selection.isValid ? value.selection.start : text.length;
    final clampedStart = selStart.clamp(0, text.length);

    final lineStart =
        clampedStart == 0 ? 0 : text.lastIndexOf('\n', clampedStart - 1) + 1;
    final lineEndIndex = text.indexOf('\n', clampedStart);
    final lineEnd = lineEndIndex == -1 ? text.length : lineEndIndex;
    final currentLine = text.substring(lineStart, lineEnd);

    String replacementLine;
    int delta;
    if (currentLine.startsWith(prefix)) {
      replacementLine = currentLine.substring(prefix.length);
      delta = -prefix.length;
    } else {
      replacementLine = '$prefix$currentLine';
      delta = prefix.length;
    }

    final newText = text.substring(0, lineStart) +
        replacementLine +
        text.substring(lineEnd);
    final newOffset = (clampedStart + delta)
        .clamp(lineStart, lineStart + replacementLine.length);

    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }

  /// Inserts an inline snippet (such as a timestamp) at the current cursor.
  static TextEditingValue insertSnippet(
    TextEditingValue value,
    String snippet,
  ) {
    final text = value.text;
    final start = value.selection.isValid
        ? value.selection.start.clamp(0, text.length)
        : text.length;
    final end = value.selection.isValid
        ? value.selection.end.clamp(start, text.length)
        : start;

    final newText = text.substring(0, start) + snippet + text.substring(end);
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
  }

  /// Cleans visual checkbox / markdown markers so offline TTS reads interactive
  /// notes cleanly and naturally without pronouncing brackets or glyphs.
  static String toSpokenText(String content) {
    final blocks = parseBlocks(content);
    if (blocks.isEmpty) return content;
    return blocks
        .map((block) => block.text.trim())
        .where((line) => line.isNotEmpty)
        .join('. ');
  }
}
