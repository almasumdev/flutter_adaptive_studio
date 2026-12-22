/// Finds the config mistakes the loader would otherwise pass over in silence:
/// unknown or misplaced keys, and values it cannot read.
///
/// The schema and the value rules mirror `config_loader.dart`. A value counts as
/// readable only if the loader takes it as written.
library;

/// What a config key holds.
enum ConfigKind { section, text, integer, boolean, choice }

/// One key of the config schema.
class ConfigKey {
  const ConfigKey.section(this.keys)
      : kind = ConfigKind.section,
        choices = const [],
        aliases = const [],
        ignoreUnderscores = false,
        isSafeZone = false;

  const ConfigKey.text() : this._(ConfigKind.text);

  const ConfigKey.integer() : this._(ConfigKind.integer);

  const ConfigKey.boolean() : this._(ConfigKind.boolean);

  const ConfigKey.choice(
    this.choices, {
    this.aliases = const [],
    this.ignoreUnderscores = false,
  })  : kind = ConfigKind.choice,
        keys = const {},
        isSafeZone = false;

  /// `safe_zone` is a choice that also takes numbers and `inset:<number>`.
  const ConfigKey.safeZone()
      : kind = ConfigKind.choice,
        keys = const {},
        choices = const ['fit', 'none', 'as_is', 'inset:<number>'],
        aliases = const [],
        ignoreUnderscores = false,
        isSafeZone = true;

  const ConfigKey._(this.kind)
      : keys = const {},
        choices = const [],
        aliases = const [],
        ignoreUnderscores = false,
        isSafeZone = false;

  final ConfigKind kind;

  /// The keys inside a section.
  final Map<String, ConfigKey> keys;

  /// The documented values of a choice.
  final List<String> choices;

  /// Other spellings of a choice that the loader also takes.
  final List<String> aliases;

  /// Whether `as_is` and `asis` mean the same.
  final bool ignoreUnderscores;

  final bool isSafeZone;
}

const _text = ConfigKey.text();
const _integer = ConfigKey.integer();
const _boolean = ConfigKey.boolean();
const _imageFormat = ConfigKey.choice(['png', 'webp']);
const _artFit = ConfigKey.choice(['auto', 'as_is'], ignoreUnderscores: true);
const _brightness = ConfigKey.choice(['dark', 'light']);

/// Every key the loader reads. `flavors` is handled apart, since each flavor
/// repeats this same tree.
const configSchema = ConfigKey.section({
  'source': _text,
  'android': ConfigKey.section({
    'min_sdk': _integer,
    'icon': ConfigKey.section({
      'icon_name': _text,
      'legacy': _boolean,
      'legacy_padding': _integer,
      'image_format': _imageFormat,
      'round': _boolean,
      'play_store': _boolean,
      'play_store_padding': _integer,
      'image': _text,
      'effect': ConfigKey.choice(
        ['none', 'elevate'],
        aliases: ['shadow', 'elevated'],
      ),
      'raster_view': ConfigKey.choice(
        ['tile', 'launcher'],
        aliases: ['mask', 'visible'],
      ),
      'adaptive': ConfigKey.section({
        'foreground': _text,
        'background': _text,
        'monochrome': _text,
        'padding': _integer,
        'safe_zone': ConfigKey.safeZone(),
        'foreground_format': ConfigKey.choice(['vector', 'raster']),
      }),
      'themed': ConfigKey.section({
        'light': _text,
        'dark': _text,
        'background': _text,
        'background_dark': _text,
      }),
    }),
    'splash': ConfigKey.section({
      'background': _text,
      'background_dark': _text,
      'background_image': _text,
      'background_image_dark': _text,
      'image': _text,
      'image_dark': _text,
      'logo_padding': _integer,
      'animated_icon': _text,
      'animated_icon_dark': _text,
      'duration': _integer,
      'flutter_splash_duration': _integer,
      'icon_background': _text,
      'icon_background_dark': _text,
      'icon_padding': _integer,
      'branding': _text,
      'branding_dark': _text,
      'branding_text': _text,
      'branding_text_color': _text,
      'branding_text_color_dark': _text,
      'branding_mode': ConfigKey.choice(
        ['bottom', 'bottom_left', 'bottom_right'],
        ignoreUnderscores: true,
      ),
      'branding_fit': _artFit,
      'image_fit': _artFit,
      'branding_bottom_padding': _integer,
      'gravity': _text,
      'fullscreen': _boolean,
      'screen_orientation': _text,
      'image_format': _imageFormat,
      'status_bar_color': _text,
      'status_bar_color_dark': _text,
      'status_bar_icon_brightness': _brightness,
      'status_bar_icon_brightness_dark': _brightness,
      'navigation_bar_color': _text,
      'navigation_bar_color_dark': _text,
      'navigation_bar_icon_brightness': _brightness,
      'navigation_bar_icon_brightness_dark': _brightness,
      'flutter_splash_all_versions': _boolean,
    }),
  }),
  'ios': ConfigKey.section({
    'icon': ConfigKey.section({
      'image': _text,
      'background': _text,
      'dark': _text,
      'background_dark': _text,
      'tinted': _text,
      'padding': _integer,
    }),
    'splash': ConfigKey.section({
      'background': _text,
      'background_dark': _text,
      'background_image': _text,
      'background_image_dark': _text,
      'image': _text,
      'image_dark': _text,
      'logo_size': _integer,
    }),
  }),
});

/// One message per mistake in [raw], the config map as the loader reads it,
/// with `flavors:` still in it. Empty when there is nothing to report.
List<String> checkConfig(Map<dynamic, dynamic> raw) {
  final problems = <String>[];
  final base = {...raw}
    ..remove('flavors')
    ..remove('flutter_adaptive_studio');
  _checkSection(base, configSchema, '', '', problems);

  final flavors = raw['flavors'];
  if (flavors is Map) {
    flavors.forEach((name, value) {
      if (value is Map) {
        _checkSection(value, configSchema, 'flavors.$name.', '', problems);
      } else if (value != null) {
        problems.add(_notASection('flavors.$name'));
      }
    });
  } else if (flavors != null) {
    problems.add(_notASection('flavors'));
  }
  return problems;
}

/// Checks [values] against [section], found at [path]. [flavor] is the
/// `flavors.<name>.` prefix, or empty for the base config.
void _checkSection(Map<dynamic, dynamic> values, ConfigKey section,
    String flavor, String path, List<String> problems) {
  values.forEach((k, value) {
    if (value == null) return;
    final name = '$k';
    final keyPath = path.isEmpty ? name : '$path.$name';
    final full = '$flavor$keyPath';
    final key = section.keys[name];
    if (key == null) {
      problems.add('$full is not an option, so it is ignored.'
          '${_suggestion(name, section, flavor, path)}');
    } else if (key.kind == ConfigKind.section) {
      if (value is Map) {
        _checkSection(value, key, flavor, keyPath, problems);
      } else {
        problems.add(_notASection(full));
      }
    } else if (!_reads(key, value as Object)) {
      problems.add(_unreadable(full, key, value));
    }
  });
}

String _notASection(String path) =>
    '$path should be a section with options under it, so it is ignored.';

bool _reads(ConfigKey key, Object value) => switch (key.kind) {
      ConfigKind.section => value is Map,
      ConfigKind.text => value is! Map && value is! List,
      ConfigKind.integer =>
        value is int || (value is String && int.tryParse(value) != null),
      ConfigKind.boolean => value is bool ||
          (value is String &&
              const ['true', 'false'].contains(value.toLowerCase())),
      ConfigKind.choice =>
        key.isSafeZone ? _readsSafeZone(value) : _readsChoice(key, value),
    };

bool _readsChoice(ConfigKey key, Object value) {
  String plain(String s) => key.ignoreUnderscores ? s.replaceAll('_', '') : s;
  final text = plain(value.toString().trim().toLowerCase());
  return [...key.choices, ...key.aliases].any((c) => plain(c) == text);
}

bool _readsSafeZone(Object value) {
  if (value is num) return true;
  final text = value.toString().trim().toLowerCase();
  if (text == 'fit' || text == 'none') return true;
  if (text.replaceAll('_', '') == 'asis') return true;
  final parts = text.split(':');
  if (parts.first.trim() != 'inset') return false;
  return parts.length == 1 || double.tryParse(parts[1].trim()) != null;
}

String _unreadable(String path, ConfigKey key, Object value) {
  switch (key.kind) {
    case ConfigKind.section:
      return _notASection(path);
    case ConfigKind.text:
      return '$path should be a single value, not a section or a list, so it '
          'cannot be read.';
    case ConfigKind.integer:
      return '$path should be a whole number, not "$value", so the default is '
          'used.';
    case ConfigKind.boolean:
      // The loader reads any other string as false, not as the default.
      final result = value is String ? 'it is read as false' : _usesDefault;
      return '$path should be true or false, not "$value", so $result.';
    case ConfigKind.choice:
      // Anything else starting with `inset` is read as a 16% inset.
      final inset = key.isSafeZone &&
          value.toString().trim().toLowerCase().startsWith('inset');
      final result = inset ? 'it is read as inset:16' : _usesDefault;
      final choices = key.choices;
      return '$path does not take "$value", so $result. Use '
          '${choices.sublist(0, choices.length - 1).join(', ')} or '
          '${choices.last}.';
  }
}

const _usesDefault = 'the default is used';

/// A "Did you mean" for the unknown key [name] in the section at [path]: a
/// close sibling first, else the one other place that has a key of this name.
String _suggestion(String name, ConfigKey section, String flavor, String path) {
  final typed = name.toLowerCase();
  final siblings = [
    ...section.keys.keys,
    if (flavor.isEmpty && path.isEmpty) 'flavors',
  ];
  String? closest;
  var best = (name.length < 4 ? 1 : 2) + 1;
  for (final sibling in siblings) {
    final distance = _editDistance(typed, sibling);
    if (distance < best) {
      best = distance;
      closest = sibling;
    }
  }
  if (closest != null) return ' Did you mean $closest?';

  if (typed == 'flavors' && path.isNotEmpty) return ' Did you mean flavors?';
  final elsewhere = _pathsOf(typed, configSchema, '');
  return elsewhere.length == 1
      ? ' Did you mean $flavor${elsewhere.single}?'
      : '';
}

/// The full path of every key called [name] under [section].
List<String> _pathsOf(String name, ConfigKey section, String prefix) => [
      for (final entry in section.keys.entries) ...[
        if (entry.key == name) '$prefix${entry.key}',
        ..._pathsOf(name, entry.value, '$prefix${entry.key}.'),
      ],
    ];

/// Levenshtein distance between [a] and [b].
int _editDistance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final substitute = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final insert = current[j - 1] + 1;
      final delete = previous[j] + 1;
      var cost = substitute < insert ? substitute : insert;
      if (delete < cost) cost = delete;
      current[j] = cost;
    }
    previous = current;
  }
  return previous[b.length];
}
