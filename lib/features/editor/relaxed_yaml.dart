import 'package:funclash/common/rust_runtime.dart';

import 'clash_schema.dart';

/// Runs [read] on [content] and, when that throws, once more on
/// [relaxYaml]'s rewrite of it; the error of the text as written stands when
/// the rewrite fails too.
T readRelaxed<T>(
  String content,
  EditorSchema schema,
  T Function(String content) read,
) {
  try {
    return read(content);
  } catch (_) {
    final relaxed = relaxYaml(content, schema);
    if (relaxed != null && relaxed != content) {
      try {
        return read(relaxed);
      } catch (_) {
        // The rewrite's own error would point at lines the user never wrote.
      }
    }
    rethrow;
  }
}

/// Nests each key [schema] knows under the map that holds it whatever its
/// indentation, drops a `dns:`-style header around the whole document, and
/// turns a list written on one line, comma separated, into block entries.
/// Null when [schema] is not a map.
String? relaxYaml(String content, EditorSchema schema) =>
    editorRequest('relax', {
      'text': content,
      'section': schema.section,
      'schema': _shape(schema.root),
    }) as String?;

Object _shape(YamlSchema node) => switch (node.kind) {
  YamlKind.map => {
    for (final entry in node.fieldsFor(null).entries)
      entry.key: _shape(entry.value),
    if (node.entry case final member?) '': _shape(member),
  },
  YamlKind.list => node.entry?.kind == YamlKind.scalar,
  YamlKind.scalar => false,
};
