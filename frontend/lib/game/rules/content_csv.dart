import 'content.dart';
import 'models.dart';
import 'setup_plan.dart';
import 'themes.dart';

/// Reads the CSV files content editors upload on the Game content screen to
/// add many prompts at once: a header row, then one prompt per row.
///
/// The format is kept as small as possible: UTF-8, commas only, and a field
/// with a comma in it goes in double quotes (`""` for a quote inside). A
/// file with any wrong row is rejected whole, with every problem listed by
/// line.
abstract final class ContentCsv {
  /// The most rows one file holds, the header aside.
  static const maxRows = 1000;

  /// The header of a file of daily prompt hints, themes as their keys
  /// (`forest`, `beach`…).
  static const hintsHeader = ['theme', 'description', 'premade_title'];

  /// The header of a file of starter prompts, setup prompt types as their
  /// keys (`basic`, `alter`…).
  static const setupHeader = ['prompt', 'text'];

  /// The daily prompt hints of [csv], or the problems that reject it.
  static CsvResult<ThemedHintDraft> hints(String csv) {
    final themes = DailyTheme.values.asNameMap();
    return _read(csv, hintsHeader, (fields, problem) {
      final [theme, text, premadeTitle] = fields;
      final daily = themes[theme];
      if (daily == null) problem('unknown theme "$theme", use one of ${themes.keys.join(', ')}');
      if (text.isEmpty) problem('the description is empty');
      if (premadeTitle.isEmpty) problem('the premade title is empty');
      if (premadeTitle.length > CharacterCard.maxTitleLength) {
        problem('the premade title is longer than ${CharacterCard.maxTitleLength} characters');
      }
      if (daily == null || text.isEmpty) return null;
      return (
        ThemedHintDraft(theme: daily, text: text, premadeTitle: premadeTitle),
        '$theme ${text.toLowerCase()}',
      );
    });
  }

  /// The starter prompts of [csv], or the problems that reject it.
  static CsvResult<SetupHintDraft> setupHints(String csv) {
    final prompts = SetupPrompt.values.asNameMap();
    return _read(csv, setupHeader, (fields, problem) {
      final [prompt, text] = fields;
      final type = prompts[prompt];
      if (type == null) {
        problem('unknown prompt type "$prompt", use one of ${prompts.keys.join(', ')}');
      }
      if (text.isEmpty) problem('the text is empty');
      if (type == null || text.isEmpty) return null;
      return (SetupHintDraft(prompt: type, text: text), '$prompt ${text.toLowerCase()}');
    });
  }

  /// Reads the rows of [csv] under [header], each through [row]: it reports
  /// a row's problems and returns its draft and the key that must not come
  /// twice in a file, or null for a row too wrong to have one.
  static CsvResult<T> _read<T>(
    String csv,
    List<String> header,
    (T, String)? Function(List<String> fields, void Function(String) problem) row,
  ) {
    final problems = <String>[];
    final lines = _lines(csv);
    if (lines.isEmpty) return CsvResult.rejected(['The file is empty.']);
    final (headerLine, headerText) = lines.first;
    final found = _fields(headerText);
    if (found == null || found.join(',').toLowerCase() != header.join(',')) {
      return CsvResult.rejected([
        'Line $headerLine: the first line must be the header "${header.join(',')}".',
      ]);
    }
    final rows = lines.skip(1).toList();
    if (rows.isEmpty) return CsvResult.rejected(['The file has no rows under its header.']);
    if (rows.length > maxRows) {
      return CsvResult.rejected(['The file has ${rows.length} rows: at most $maxRows at once.']);
    }
    final drafts = <T>[];
    final firstLine = <String, int>{};
    for (final (line, text) in rows) {
      final fields = _fields(text);
      if (fields == null) {
        problems.add('Line $line: a quote is not closed.');
        continue;
      }
      if (fields.length != header.length) {
        problems.add(
          'Line $line: ${fields.length} fields instead of ${header.length} (${header.join(',')}).',
        );
        continue;
      }
      final rowProblems = <String>[];
      final result = row(fields, rowProblems.add);
      problems.addAll([for (final p in rowProblems) 'Line $line: $p.']);
      if (result == null) continue;
      final (draft, key) = result;
      final first = firstLine[key];
      if (first != null) {
        problems.add('Line $line: the same as line $first.');
        continue;
      }
      firstLine[key] = line;
      if (rowProblems.isEmpty) drafts.add(draft);
    }
    return problems.isEmpty ? CsvResult.read(drafts) : CsvResult.rejected(problems);
  }

  /// The non-blank lines of [csv] with their line numbers from 1, without a
  /// byte order mark.
  static List<(int, String)> _lines(String csv) {
    final text = csv.startsWith('﻿') ? csv.substring(1) : csv;
    return [
      for (final (i, line) in text.split('\n').indexed)
        if (line.trim().isNotEmpty)
          (i + 1, line.endsWith('\r') ? line.substring(0, line.length - 1) : line),
    ];
  }

  /// The trimmed fields of a [line], or null if a quote isn't closed.
  static List<String>? _fields(String line) {
    final fields = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (quoted) {
        if (char != '"') {
          field.write(char);
        } else if (i + 1 < line.length && line[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (char == '"') {
        quoted = true;
      } else if (char == ',') {
        fields.add(field.toString().trim());
        field.clear();
      } else {
        field.write(char);
      }
    }
    if (quoted) return null;
    return fields..add(field.toString().trim());
  }
}

/// A read CSV file: its [drafts], or the [problems] that reject it whole.
class CsvResult<T> {
  const CsvResult.read(this.drafts) : problems = const [];
  CsvResult.rejected(this.problems) : drafts = [];

  final List<T> drafts;
  final List<String> problems;

  bool get isRejected => problems.isNotEmpty;
}
