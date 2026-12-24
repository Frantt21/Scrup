import 'package:flutter/services.dart' show rootBundle;

class AppConfig {
  /// Deep link al que Supabase redirige tras verificar el correo.
  static const String authRedirectUrl = 'scrup://auth/callback';

  final String? supabaseUrl;
  final String? supabaseKey;
  final String? configError;

  const AppConfig({this.supabaseUrl, this.supabaseKey, this.configError});

  bool get hasSupabase =>
      supabaseUrl != null &&
      supabaseUrl!.isNotEmpty &&
      supabaseKey != null &&
      supabaseKey!.isNotEmpty;

  static Future<AppConfig> load() async {
    try {
      final raw = await rootBundle.loadString('lib/.env');
      final values = <String, String>{};
      for (final line in raw.split(RegExp(r'\r?\n'))) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        final key = trimmed.substring(0, eq).trim();
        var value = trimmed.substring(eq + 1).trim();
        if (value.length >= 2 &&
            ((value.startsWith('"') && value.endsWith('"')) ||
                (value.startsWith("'") && value.endsWith("'")))) {
          value = value.substring(1, value.length - 1);
        }
        values[key] = value;
      }

      final url =
          values['SUPABASE_URL']?.trim() ??
          values['SUPABASE_PROJECT_URL']?.trim();
      final key =
          values['PUBLISHABLE_KEY']?.trim() ??
          values['SUPABASE_PUBLISHABLE_KEY']?.trim() ??
          values['ANON_KEY']?.trim() ??
          values['SUPABASE_ANON_KEY']?.trim();

      if (url == null || url.isEmpty) {
        return const AppConfig(configError: 'missing_url');
      }
      if (key == null || key.isEmpty) {
        return const AppConfig(configError: 'missing_key');
      }
      return AppConfig(supabaseUrl: url, supabaseKey: key);
    } catch (_) {
      return const AppConfig(configError: 'missing_env');
    }
  }
}
