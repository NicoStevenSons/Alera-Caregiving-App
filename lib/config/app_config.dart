class AppConfig {
  const AppConfig._();

  static const String backendBaseUrl = String.fromEnvironment(
    'ALERA_BACKEND_BASE_URL',
    defaultValue: 'https://alera-backend-i1ui.onrender.com',
  );

  static const String supabaseUrl = 'https://hqqvktqfnjjuqxkabctu.supabase.co';

  static const String supabaseAnonKey =
      'sb_publishable_ofwsKuFhvHc3U3Ske_7tqQ_OaC5_jIO';

  static const bool enableBackend = true;
}
