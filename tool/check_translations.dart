import 'dart:convert';
import 'dart:io';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

class Keys extends RecursiveAstVisitor<void> {
  final keys = <String>{};
  void add(Expression node) {
    if (node is StringLiteral && node.stringValue != null) {
      keys.add(node.stringValue!);
    } else if (node is ConditionalExpression) {
      add(node.thenExpression);
      add(node.elseExpression);
    } else if (node is SwitchExpression) {
      for (final item in node.cases) {
        add(item.expression);
      }
    } else if (node is StringInterpolation) {
      var key = '';
      var count = 0;
      for (final item in node.elements) {
        if (item is InterpolationString) {
          key += item.value;
        } else if (item is InterpolationExpression) {
          key += '{${count++}}';
        }
      }
      keys.add(key);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name, args = node.argumentList.arguments;
    if (name == 'LText' && args.isNotEmpty) {
      add(args.first);
    }
    if (name == 'tr' && args.length >= 2) {
      add(args[1]);
    }
    if (name == 'showFeedback' && args.isNotEmpty) {
      add(args.first);
    }
    if (name == 'islandNotify' && args.length >= 2) {
      add(args[1]);
    }
    if (['_set', 'report', 'progress'].contains(name) && args.length >= 2) {
      add(args[1]);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.toSource() == 'LText' &&
        node.argumentList.arguments.isNotEmpty) {
      add(node.argumentList.arguments.first);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    final source = node
        .thisOrAncestorOfType<FunctionDeclaration>()
        ?.name
        .lexeme;
    final getter = node.thisOrAncestorOfType<MethodDeclaration>()?.name.lexeme;
    if ((source == 'userError' || getter == 'label') &&
        node.expression != null) {
      add(node.expression!);
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.name.lexeme == 'validationMessages' &&
        node.initializer is SetOrMapLiteral) {
      for (final element in (node.initializer as SetOrMapLiteral).elements) {
        if (element is StringLiteral) {
          add(element);
        }
      }
    }
    super.visitVariableDeclaration(node);
  }
}

void main(List<String> args) {
  final dictionary =
      jsonDecode(File('lib/l10n/fi.json').readAsStringSync()) as Map;
  final visitor = Keys();
  final files = [
    ...Directory(
      'lib/ui',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart')),
    File('lib/l10n/ui_strings.dart'),
    File('lib/application/user_error.dart'),
    File('lib/application/firmware_update.dart'),
    File('lib/platform/firmware_transfer.dart'),
    File('lib/protocol/institutions.dart'),
  ];
  for (final file in files) {
    parseString(content: file.readAsStringSync()).unit.accept(visitor);
  }
  if (args.contains('--write-keys')) {
    final keys = visitor.keys.toList()..sort();
    File('lib/l10n/ui_keys.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(keys)}\n',
    );
  }
  final missing =
      visitor.keys.where((key) => !dictionary.containsKey(key)).toList()
        ..sort();
  if (missing.isNotEmpty) {
    stderr.writeln('Missing Finnish UI strings: ${jsonEncode(missing)}');
    exitCode = 1;
  } else {
    stdout.writeln(
      'All ${visitor.keys.length} UI and status templates have Finnish translations.',
    );
  }
}
