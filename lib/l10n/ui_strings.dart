import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../application/store.dart';
import 'fi.dart';

class UiStrings {
  const UiStrings(this.locale);
  final Locale locale;
  static const supported = [Locale('en'), Locale('fi')];
  static const delegate = _StringsDelegate();
  String translate(String key, [List<Object?> args = const []]) {
    var text = locale.languageCode == 'fi' ? finnish[key] ?? key : key;
    text = text.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
      final index = int.parse(match[1]!);
      return index < args.length ? args[index]?.toString() ?? '' : match[0]!;
    });
    return text;
  }
}

class _StringsDelegate extends LocalizationsDelegate<UiStrings> {
  const _StringsDelegate();
  @override
  bool isSupported(Locale locale) => ['en', 'fi'].contains(locale.languageCode);
  @override
  Future<UiStrings> load(Locale locale) => SynchronousFuture(UiStrings(locale));
  @override
  bool shouldReload(_StringsDelegate old) => false;
}

String tr(BuildContext context, String key, [List<Object?> args = const []]) =>
    (Localizations.of<UiStrings>(context, UiStrings) ??
            const UiStrings(Locale('en')))
        .translate(key, args);
String localizedNode(BuildContext context, String id) => id == 'self'
    ? tr(context, 'Local radio')
    : tr(context, 'Node {0}', [
        id.length > 8
            ? '${id.substring(0, 4)}…${id.substring(id.length - 4)}'
                  .toUpperCase()
            : id.toUpperCase(),
      ]);

class LText extends StatelessWidget {
  const LText(
    this.data, {
    super.key,
    this.args = const [],
    this.style,
    this.textAlign,
    this.maxLines,
    this.softWrap,
    this.overflow,
    this.semanticsLabel,
    this.textDirection,
    this.strutStyle,
    this.textScaler,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.locale,
    this.selectionColor,
  });
  final String data;
  final List<Object?> args;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool? softWrap;
  final TextOverflow? overflow;
  final String? semanticsLabel;
  final TextDirection? textDirection;
  final StrutStyle? strutStyle;
  final TextScaler? textScaler;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Locale? locale;
  final Color? selectionColor;
  @override
  Widget build(BuildContext context) => Text(
    tr(context, data, args),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    softWrap: softWrap,
    overflow: overflow,
    semanticsLabel: semanticsLabel,
    textDirection: textDirection,
    strutStyle: strutStyle,
    textScaler: textScaler,
    textWidthBasis: textWidthBasis,
    textHeightBehavior: textHeightBehavior,
    locale: locale,
    selectionColor: selectionColor,
  );
}

class LanguageController extends ValueNotifier<Locale> {
  LanguageController(this.store, {Locale? systemLocale})
    : super(
        (systemLocale ?? WidgetsBinding.instance.platformDispatcher.locale)
                    .languageCode ==
                'fi'
            ? const Locale('fi')
            : const Locale('en'),
      );
  final LocalStore store;
  Future<void> load() async {
    final saved = await store.getString('language');
    if (saved == 'en' || saved == 'fi') value = Locale(saved!);
  }

  Future<void> select(String code) async {
    if (!['en', 'fi'].contains(code)) {
      throw ArgumentError('Unsupported language');
    }
    await store.setString('language', code);
    value = Locale(code);
  }
}

class AppLanguage extends InheritedNotifier<LanguageController> {
  const AppLanguage({
    super.key,
    required LanguageController controller,
    required super.child,
  }) : super(notifier: controller);
  static LanguageController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguage>()?.notifier;
}

String formatPhoneTime(BuildContext context, int milliseconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final date = Localizations.localeOf(context).languageCode == 'fi'
      ? '${d.day}.${d.month}.${d.year}'
      : '${d.year}-${two(d.month)}-${two(d.day)}';
  return '$date ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

String firmwareStatus(BuildContext context, String status, int percent) =>
    status.startsWith('Uploading firmware')
    ? tr(context, 'Uploading firmware · {0}%', [percent])
    : tr(context, status);
String localizeAlert(BuildContext context, String text) {
  final direct = RegExp(
    r'^Private message · Node ([a-f0-9]{16})$',
  ).firstMatch(text);
  if (direct != null) {
    return tr(context, 'Private message · {0}', [
      localizedNode(context, direct[1]!),
    ]);
  }
  final join = RegExp(
    r'^Node ([a-f0-9]{16}) (joined|withdrew from) #([a-z0-9-]+)$',
  ).firstMatch(text);
  if (join != null) {
    return tr(
      context,
      join[2] == 'joined'
          ? 'Heard Node {0} on #{1}'
          : 'Node {0} stopped announcing #{1}',
      [join[1], join[3]],
    );
  }
  final message = RegExp(
    r'^(#[a-z0-9-]+ · )Node ([a-f0-9]{16})(: [\s\S]*)$',
  ).firstMatch(text);
  if (message != null) {
    return '${message[1]}${localizedNode(context, message[2]!)}${message[3]}';
  }
  return text;
}

String formatDecimal(BuildContext context, num value, int digits) {
  final text = value.toStringAsFixed(digits);
  return Localizations.localeOf(context).languageCode == 'fi'
      ? text.replaceAll('.', ',')
      : text;
}

String displayCategory(BuildContext context, String category) =>
    category == 'Uncategorized' ? tr(context, 'Uncategorized') : category;
String formatPhoneDate(BuildContext context, int milliseconds) =>
    formatPhoneTime(context, milliseconds).split(' ').first;
