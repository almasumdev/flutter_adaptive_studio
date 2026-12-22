import 'dart:io';

import 'package:flutter_adaptive_studio/generator.dart';
import 'package:flutter_adaptive_studio/src/config/config_check.dart';
import 'package:flutter_adaptive_studio/src/config/config_loader.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// A logger that keeps its warnings instead of printing them.
class _RecordingLogger extends Logger {
  _RecordingLogger() : super(level: LogLevel.quiet);

  final warnings = <String>[];

  @override
  void warn(String message) => warnings.add(message);
}

List<String> _check(String yaml) => checkConfig(loadYaml(yaml) as Map);

/// The schema keys directly under the dotted [path].
Set<String> _schemaKeys(String path) {
  var key = configSchema;
  if (path.isNotEmpty) {
    for (final part in path.split('.')) {
      key = key.keys[part]!;
    }
  }
  return key.keys.keys.toSet();
}

/// Every key name anywhere under [key].
Set<String> _allNames(ConfigKey key) => {
      for (final entry in key.keys.entries) ...[
        entry.key,
        ..._allNames(entry.value),
      ],
    };

void main() {
  group('Config Mistakes', () {
    late Directory project;

    void write(String relative, String content) {
      File(p.join(project.path, relative))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    }

    setUp(() => project = Directory.systemTemp.createTempSync('fas_check_'));
    tearDown(() => project.deleteSync(recursive: true));

    test('names an unknown key and suggests the closest option', () {
      expect(
        _check('''
android:
  icon:
    playstore: true
  splash:
    backgroundDark: "#000000"
    zzz: 1
andriod: {}
flavours: {}
'''),
        [
          'android.icon.playstore is not an option, so it is ignored. '
              'Did you mean play_store?',
          'android.splash.backgroundDark is not an option, so it is ignored. '
              'Did you mean background_dark?',
          'android.splash.zzz is not an option, so it is ignored.',
          'andriod is not an option, so it is ignored. Did you mean android?',
          'flavours is not an option, so it is ignored. Did you mean flavors?',
        ],
      );
    });

    test('points a misplaced key to its section', () {
      expect(
        _check('''
min_sdk: 21
android:
  round: true
  icon:
    safe_zone: fit
  background: "#FFFFFF"
'''),
        [
          'min_sdk is not an option, so it is ignored. '
              'Did you mean android.min_sdk?',
          'android.round is not an option, so it is ignored. '
              'Did you mean android.icon.round?',
          'android.icon.safe_zone is not an option, so it is ignored. '
              'Did you mean android.icon.adaptive.safe_zone?',
          // Several sections have a background, so none is picked.
          'android.background is not an option, so it is ignored.',
        ],
      );
    });

    test('reports a value that would fall back to the default', () {
      final problems = _check('''
android:
  min_sdk: 21.5
  icon:
    round: yes
    legacy: 1
    effect: glow
    adaptive:
      safe_zone: inset:20%
      padding: 10%
  splash:
    duration: 1s
    image_fit: contain
    image: [a.png]
ios:
  splash: assets/logo.svg
''');
      expect(problems, [
        'android.min_sdk should be a whole number, not "21.5", so the default '
            'is used.',
        'android.icon.round should be true or false, not "yes", so it is read '
            'as false.',
        'android.icon.legacy should be true or false, not "1", so the default '
            'is used.',
        'android.icon.effect does not take "glow", so the default is used. '
            'Use none or elevate.',
        'android.icon.adaptive.safe_zone does not take "inset:20%", so it is '
            'read as inset:16. Use fit, none, as_is or inset:<number>.',
        'android.icon.adaptive.padding should be a whole number, not "10%", so '
            'the default is used.',
        'android.splash.duration should be a whole number, not "1s", so the '
            'default is used.',
        'android.splash.image_fit does not take "contain", so the default is '
            'used. Use auto or as_is.',
        'android.splash.image should be a single value, not a section or a '
            'list, so it cannot be read.',
        'ios.splash should be a section with options under it, so it is '
            'ignored.',
      ]);

      // Everything the loader does take stays quiet.
      for (final line in [
        'effect: shadow',
        'effect: Elevated',
        'raster_view: mask',
        'raster_view: visible',
        'image_format: WEBP',
        'legacy: "True"',
        'legacy_padding: "20"',
        'round:',
        'adaptive: { safe_zone: 20 }',
        'adaptive: { safe_zone: 12.5 }',
        'adaptive: { safe_zone: inset }',
        'adaptive: { safe_zone: "inset: 20" }',
        'adaptive: { safe_zone: asis }',
        'adaptive: { safe_zone: As_Is }',
      ]) {
        expect(_check('android:\n  icon:\n    $line\n'), isEmpty, reason: line);
      }
      for (final line in [
        'branding_mode: bottomLeft',
        'branding_fit: asis',
        'duration: "900"',
      ]) {
        expect(_check('android:\n  splash:\n    $line\n'), isEmpty,
            reason: line);
      }
    });

    test('checks keys inside every flavor', () {
      expect(
        _check('''
flavors:
  dev:
    android:
      icon:
        playstore: true
  prod:
    round: true
    ios:
      icon:
        padding: big
  empty:
  wrong: true
'''),
        [
          'flavors.dev.android.icon.playstore is not an option, so it is '
              'ignored. Did you mean play_store?',
          'flavors.prod.round is not an option, so it is ignored. '
              'Did you mean flavors.prod.android.icon.round?',
          'flavors.prod.ios.icon.padding should be a whole number, not "big", '
              'so the default is used.',
          'flavors.wrong should be a section with options under it, so it is '
              'ignored.',
        ],
      );

      write('flutter_adaptive_studio.yaml', '''
flutter_adaptive_studio:
  flavors:
    dev:
      sourc: assets/logo.svg
''');
      expect(ConfigLoader(project.path).problems(), [
        'flavors.dev.sourc is not an option, so it is ignored. '
            'Did you mean source?',
      ]);
    });

    test('stays quiet for the starter and example configs', () {
      expect(ConfigLoader('example').problems(), isEmpty);
      expect(File('example/flutter_adaptive_studio.yaml').existsSync(), isTrue);

      final starter = Initializer.starterTemplate;
      expect(_check(starter), isEmpty);

      // The starter again with every commented option switched on.
      final keyLine = RegExp(r'^\s*[A-Za-z_]\w*\s*:');
      final uncommented = [
        for (final line in starter.split('\n'))
          line.replaceFirstMapped(RegExp(r'^(\s*)#\s?'), (m) => m.group(1)!),
      ].where(keyLine.hasMatch).join('\n');
      final doc = loadYaml(uncommented) as Map;
      expect(checkConfig(doc['flutter_adaptive_studio'] as Map), isEmpty);

      final snippets = RegExp(r'```ya?ml\r?\n([\s\S]*?)```')
          .allMatches(File('README.md').readAsStringSync())
          .map((m) => loadYaml(m.group(1)!) as Map)
          .toList();
      expect(snippets, isNotEmpty);
      for (final snippet in snippets) {
        final section = snippet['flutter_adaptive_studio'] ?? snippet;
        expect(checkConfig(section as Map), isEmpty);
      }
    });

    test('covers every key the loader reads', () {
      final source =
          File('lib/src/config/config_loader.dart').readAsStringSync();

      // Which section each variable of each parser method holds.
      const parsers = {
        '_parseRoot(Map': {'raw': ''},
        '_parseIos(Map': {
          'raw': 'ios',
          'icon': 'ios.icon',
          'splash': 'ios.splash',
        },
        '_parseAndroid(Map': {'raw': 'android'},
        '_parseIcon(Map': {'raw': 'android.icon'},
        '_parseAdaptive(Map': {'raw': 'android.icon.adaptive'},
        '_parseSplash(Map': {'raw': 'android.splash'},
      };
      final read = <String, Set<String>>{};
      parsers.forEach((signature, variables) {
        final start = source.indexOf(
            RegExp('^  \\w+ ${RegExp.escape(signature)}', multiLine: true));
        expect(start, isNonNegative, reason: signature);
        final body =
            source.substring(start, source.indexOf(RegExp(r'\n  \}'), start));
        variables.forEach((variable, section) {
          (read[section] ??= {}).addAll(RegExp("\\b$variable\\['(\\w+)'\\]")
              .allMatches(body)
              .map((m) => m.group(1)!));
        });
      });
      read['android.icon.themed'] =
          RegExp(r"raw\['themed'\]\s*as Map\)\s*\['(\w+)'\]")
              .allMatches(source)
              .map((m) => m.group(1)!)
              .toSet();

      read.forEach((section, keys) {
        expect(_schemaKeys(section), keys, reason: 'section "$section"');
      });

      // Backstop for a parser method that is not listed above.
      final anywhere = RegExp(r"\['(\w+)'\]")
          .allMatches(source)
          .map((m) => m.group(1)!)
          .toSet()
        ..removeAll(['flavors', 'flutter_adaptive_studio']);
      expect(_allNames(configSchema), anywhere);
    });

    test('reports invalid YAML as a config error', () {
      write('flutter_adaptive_studio.yaml', 'android:\n  icon: [\n');
      final error = isA<ConfigException>().having(
        (e) => e.message,
        'message',
        allOf(startsWith('Invalid YAML in '),
            contains('flutter_adaptive_studio.yaml at line ')),
      );
      final loader = ConfigLoader(project.path);
      expect(loader.load, throwsA(error));
      expect(loader.problems, throwsA(error));
    });

    test('doctor lists a misspelled key and still succeeds', () {
      write('android/app/src/main/AndroidManifest.xml', '<manifest/>');
      write('flutter_adaptive_studio.yaml', '''
android:
  icon:
    playstore: true
''');
      final logger = _RecordingLogger();
      expect(Doctor(projectRoot: project.path, logger: logger).run(), isTrue);
      expect(logger.warnings, [
        'android.icon.playstore is not an option, so it is ignored. '
            'Did you mean play_store?',
      ]);

      // `generate` hands the same message back in its report.
      final report =
          AdaptiveStudio(projectRoot: project.path, logger: _RecordingLogger())
              .run()!;
      expect(report.warnings, containsOnce(logger.warnings.single));
    });

    test('the version constant matches pubspec.yaml', () {
      final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
      expect(
        File('bin/flutter_adaptive_studio.dart').readAsStringSync(),
        contains("const _version = '${pubspec['version']}';"),
      );
    });
  });
}
