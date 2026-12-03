// ignore_for_file: avoid_print, curly_braces_in_flow_control_structures
import 'dart:convert';
import 'dart:io';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

class Edit {
  Edit(this.at, this.length, this.text);
  final int at, length;
  final String text;
}

final keys = <String>{};
String quote(String value) => jsonEncode(value).replaceAll(r'$', r'\$');
({String key, List<String> args}) template(StringLiteral node) {
  if (node is SimpleStringLiteral) return (key: node.value, args: []);
  if (node is AdjacentStrings) {
    var text = '';
    final args = <String>[];
    for (final item in node.strings) {
      final part = template(item);
      var k = part.key;
      for (var i = part.args.length - 1; i >= 0; i--) {
        k = k.replaceAll('{$i}', '{${i + args.length}}');
      }
      text += k;
      args.addAll(part.args);
    }
    return (key: text, args: args);
  }
  if (node is StringInterpolation) {
    var text = '';
    final args = <String>[];
    for (final item in node.elements) {
      if (item is InterpolationString) text += item.value;
      if (item is InterpolationExpression) {
        text += '{${args.length}}';
        args.add(expression(item.expression));
      }
    }
    return (key: text, args: args);
  }
  throw StateError('Unknown string literal');
}

String translated(StringLiteral node) {
  final part = template(node);
  keys.add(part.key);
  return 'tr(context, ${quote(part.key)}${part.args.isEmpty ? '' : ', [${part.args.join(', ')}]'})';
}

String expression(Expression node) {
  if (node is StringLiteral) return translated(node);
  if (node is ConditionalExpression) {
    return '${node.condition.toSource()} ? ${expression(node.thenExpression)} : ${expression(node.elseExpression)}';
  }
  if (node is BinaryExpression && node.operator.lexeme == '??') {
    return '${node.leftOperand.toSource()} ?? ${expression(node.rightOperand)}';
  }
  final source = node.toSource();
  if (source.endsWith('.identity.label') ||
      source == 'candidate.identity.label') {
    return 'tr(context, $source)';
  }
  if (source.startsWith('nodeLabel(')) {
    return source.replaceFirst('nodeLabel(', 'localizedNode(context, ');
  }
  return source;
}

bool isUi(Expression node) =>
    node is StringLiteral ||
    node is ConditionalExpression ||
    (node is BinaryExpression && node.operator.lexeme == '??');

class Visitor extends RecursiveAstVisitor<void> {
  Visitor(this.source);
  final String source;
  final edits = <Edit>[];
  final consts = <int>{};
  void unconst(AstNode node) {
    for (AstNode? n = node; n != null; n = n.parent) {
      if (n is InstanceCreationExpression && n.keyword?.lexeme == 'const') {
        consts.add(n.keyword!.offset);
      }
      if (n is ListLiteral && n.constKeyword != null) {
        consts.add(n.constKeyword!.offset);
      }
    }
  }

  void replace(Expression e, String next) {
    edits.add(Edit(e.offset, e.length, next));
    unconst(e);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName.toSource();
    final args = node.argumentList.arguments;
    if (name == 'Text' && args.isNotEmpty && args.first is! NamedExpression) {
      final first = args.first;
      if (first is StringLiteral) {
        final part = template(first);
        keys.add(part.key);
        edits.add(Edit(node.constructorName.offset, 4, 'LText'));
        edits.add(
          Edit(
            first.offset,
            first.length,
            '${quote(part.key)}${part.args.isEmpty ? '' : ', args: [${part.args.join(', ')}]'}',
          ),
        );
      } else if (isUi(first)) {
        replace(first, expression(first));
      } else if (RegExp(
        r'(notice!?|sendError|error|update.status|institution.identity.label|candidate.identity.label)$',
      ).hasMatch(first.toSource())) {
        replace(first, 'tr(context, ${first.toSource()})');
      }
    }
    if (name == 'IslandTag' &&
        args.isNotEmpty &&
        args.first is! NamedExpression) {
      final first = args.first;
      if (isUi(first)) {
        replace(first, expression(first));
      } else if (first.toSource().endsWith('.identity.label'))
        replace(first, 'tr(context, ${first.toSource()})');
    }
    for (final arg in args.whereType<NamedExpression>()) {
      final label = arg.name.label.name;
      final ui =
          label == 'tooltip' ||
          (name == 'Tooltip' && label == 'message') ||
          (name == 'InputDecoration' &&
              ['labelText', 'hintText', 'errorText'].contains(label)) ||
          (name == 'Semantics' && ['label', 'value'].contains(label)) ||
          (['IslandNoData', 'IslandCollapse', 'IslandUpload'].contains(name) &&
              ['title', 'description', 'label'].contains(label));
      if (ui) {
        final e = arg.expression;
        if (isUi(e)) {
          replace(e, expression(e));
        } else if (label == 'errorText')
          replace(
            e,
            '${e.toSource()} == null ? null : tr(context, ${e.toSource()}!)',
          );
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final args = node.argumentList.arguments;
    if (name == 'Text' && args.isNotEmpty && args.first is! NamedExpression) {
      final first = args.first;
      if (first is StringLiteral) {
        final part = template(first);
        keys.add(part.key);
        edits.add(Edit(node.methodName.offset, 4, 'LText'));
        edits.add(
          Edit(
            first.offset,
            first.length,
            '${quote(part.key)}${part.args.isEmpty ? '' : ', args: [${part.args.join(', ')}]'}',
          ),
        );
      } else if (isUi(first)) {
        replace(first, expression(first));
      } else if (RegExp(
        r'(notice!?|sendError|error|update.status|institution.identity.label|candidate.identity.label)$',
      ).hasMatch(first.toSource())) {
        replace(first, 'tr(context, ${first.toSource()})');
      }
    }
    if (name == 'IslandTag' &&
        args.isNotEmpty &&
        args.first is! NamedExpression) {
      final first = args.first;
      if (isUi(first)) {
        replace(first, expression(first));
      } else if (first.toSource().endsWith('.identity.label'))
        replace(first, 'tr(context, ${first.toSource()})');
    }
    for (final arg in args.whereType<NamedExpression>()) {
      final label = arg.name.label.name;
      final ui =
          label == 'tooltip' ||
          (name == 'Tooltip' && label == 'message') ||
          (name == 'InputDecoration' &&
              ['labelText', 'hintText', 'errorText'].contains(label)) ||
          (name == 'Semantics' && ['label', 'value'].contains(label)) ||
          (['IslandNoData', 'IslandCollapse', 'IslandUpload'].contains(name) &&
              ['title', 'description', 'label'].contains(label));
      if (ui) {
        final e = arg.expression;
        if (isUi(e)) {
          replace(e, expression(e));
        } else if (label == 'errorText' && e.toSource() == 'error')
          replace(e, 'error == null ? null : tr(context, error!)');
      }
    }

    final positions = switch (name) {
      'enter' => [0, 1, 2],
      'intro' => [0, 1],
      'landscape' => [1, 2],
      'showFeedback' => [0],
      'islandNotify' => [1],
      _ => <int>[],
    };
    for (final i in positions) {
      if (i < args.length && isUi(args[i])) {
        replace(args[i], expression(args[i]));
      }
    }
    super.visitMethodInvocation(node);
  }

  void save(File file) {
    for (final at in consts) {
      edits.add(Edit(at, 5, ''));
    }
    edits.sort((a, b) => b.at.compareTo(a.at));
    var result = source;
    var previous = source.length + 1;
    for (final e in edits) {
      if (e.at + e.length > previous) {
        throw StateError(
          'Overlapping localization edits at ${e.at}: ${file.path}',
        );
      }
      result = result.replaceRange(e.at, e.at + e.length, e.text);
      previous = e.at;
    }
    if (edits.isNotEmpty) {
      file.writeAsStringSync(
        (source.contains("../l10n/ui_strings.dart")
                ? ''
                : "import '../l10n/ui_strings.dart';\n") +
            result,
      );
    }
  }
}

void main() {
  final keyFile = File('lib/l10n/ui_keys.json');
  if (keyFile.existsSync()) {
    keys.addAll(
      (jsonDecode(keyFile.readAsStringSync()) as List).cast<String>(),
    );
  }
  for (final file in Directory(
    'lib/ui',
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    if (file.path.endsWith('animal_shapes.dart') ||
        file.path.endsWith('theme.dart')) {
      continue;
    }
    final content = file.readAsStringSync();
    final unit = parseString(content: content).unit;
    final visitor = Visitor(content);
    unit.accept(visitor);
    visitor.save(file);
  }
  File('lib/l10n/ui_keys.json').writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(keys.toList()..sort()),
  );
  print('Localized ${keys.length} UI templates');
}
