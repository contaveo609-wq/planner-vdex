import 'dart:async';
import "dart:convert";

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'cloud.dart';
import 'domain.dart';
import 'local_store.dart';
import 'planner.dart';
import 'shell.dart';
import 'widgets.dart';

const preview = bool.fromEnvironment('ORBITA_PREVIEW');
const configuredUrl = String.fromEnvironment('SUPABASE_URL');
const configuredKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const vault = FlutterSecureStorage();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (preview) SemanticsBinding.instance.ensureSemantics();
  tz.initializeTimeZones();
  await initializeDateFormatting('pt_BR');
  final preferences = SharedPreferencesAsync();
  final store = await openLocalStore();
  runApp(OrbitaApp(preferences, store));
}

class OrbitaApp extends StatefulWidget {
  const OrbitaApp(this.preferences, this.store, {super.key});
  final SharedPreferencesAsync preferences;
  final LocalStore store;

  @override
  State<OrbitaApp> createState() => _OrbitaAppState();
}

class _OrbitaAppState extends State<OrbitaApp> with WidgetsBindingObserver {
  SupabaseClient? cloud;
  Planner? planner;
  StreamSubscription<List<ConnectivityResult>>? connection;
  StreamSubscription<AuthState>? auth;
  bool ready = false;
  String scope = '';
  String problem = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(boot());
  }

  Future<void> boot() async {
    try {
      if (!preview) {
        final url = configuredUrl.isNotEmpty
            ? configuredUrl
            : await widget.preferences.getString('supabase.url') ?? '';
        final key = configuredKey.isNotEmpty
            ? configuredKey
            : await widget.preferences.getString('supabase.key') ?? '';
        if (url.isNotEmpty && key.isNotEmpty) await connect(url, key);
      }
      final activeAccount = cloud == null
          ? null
          : await vault.read(key: 'active.$scope');
      if (activeAccount != null) {
        await openAccount(
          activeAccount,
          remote: SupabaseRemote(cloud!, activeAccount),
        );
      } else if (preview ||
          await widget.preferences.getBool('localDemo') == true) {
        await openAccount('local-demo', seed: true);
      }
      if (!kIsWeb) {
        connection = Connectivity().onConnectivityChanged.listen((states) {
          if (states.any((state) => state != ConnectivityResult.none)) {
            unawaited(reconnect());
          }
        });
      }
    } catch (_) {
      problem = 'Não foi possível abrir a sessão salva. Entre novamente.';
    } finally {
      if (mounted) setState(() => ready = true);
    }
  }

  Future<void> connect(String url, String key) async {
    final uri = Uri.tryParse(url);
    final localBuild = configuredUrl == url && uri?.host == '127.0.0.1';
    if (uri == null ||
        (uri.scheme != 'https' && !localBuild) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        key.startsWith('sb_secret_') ||
        key.isEmpty) {
      throw const FormatException(
        'Use uma URL HTTPS e uma chave pública do projeto.',
      );
    }
    // Reject legacy JWT service keys as well as current secret keys.
    if (key.contains('.') && !isLegacyAnon(key)) {
      throw const FormatException('Use a chave publicável ou anon do projeto.');
    }
    scope = idFor('cloud/${uri.origin}');
    await Supabase.initialize(
      url: uri.origin,
      publishableKey: key,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSession(vault, 'session.$scope'),
        authFlowType: AuthFlowType.implicit,
      ),
    );
    cloud = Supabase.instance.client;
    auth = cloud!.auth.onAuthStateChange.listen(
      (_) => unawaited(planner?.sync()),
      onError: (Object _) {},
    );
  }

  Future<void> setup(String url, String key) async {
    await connect(url, key);
    await widget.preferences.setString('supabase.url', url);
    await widget.preferences.setString('supabase.key', key);
    if (mounted) setState(() {});
  }

  Future<void> openAccount(
    String id, {
    PlannerRemote? remote,
    bool seed = false,
  }) async {
    final next = await Planner.open(
      account: remote == null ? id : '$scope:$id',
      store: widget.store,
      remote: remote,
      seed: seed,
    );
    if (!mounted) {
      next.dispose();
      return;
    }
    planner?.dispose();
    setState(() => planner = next);
    unawaited(next.sync());
  }

  Future<void> enter() async {
    final active = cloud!.auth.currentSession?.user.id;
    if (active == null) {
      throw const FormatException('Confirme o e-mail para entrar.');
    }
    await vault.write(key: 'active.$scope', value: active);
    await widget.preferences.setBool('localDemo', false);
    await openAccount(active, remote: SupabaseRemote(cloud!, active));
  }

  Future<void> demo() async {
    await widget.preferences.setBool('localDemo', true);
    await openAccount('local-demo', seed: true);
  }

  Future<void> signOut() async {
    final previous = planner;
    if (previous == null) return;
    if (!previous.offlineDemo) {
      await vault.delete(key: 'active.$scope');
      try {
        await cloud!.auth
            .signOut(scope: SignOutScope.local)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        await vault.delete(key: 'session.$scope');
      }
    }
    await widget.preferences.setBool('localDemo', false);
    previous.dispose();
    if (mounted) setState(() => planner = null);
  }

  Future<void> reconnect() async {
    final current = planner;
    if (current == null || current.offlineDemo) return;
    final session = cloud?.auth.currentSession;
    if (session?.isExpired == true) {
      try {
        await cloud!.auth.refreshSession().timeout(const Duration(seconds: 10));
      } catch (_) {
        // GoTrue retries while online. The local queue remains available.
      }
    }
    await current.sync();
  }

  Future<void> reauthorize(String email, String password) async {
    final current = planner;
    final result = await cloud!.auth.signInWithPassword(
      email: email,
      password: password,
    );
    if (current?.account != '$scope:${result.user?.id}') {
      await cloud!.auth.signOut(scope: SignOutScope.local);
      throw const FormatException(
        'Use a mesma conta para enviar as alterações pendentes.',
      );
    }
    await current?.sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(reconnect());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(connection?.cancel());
    unawaited(auth?.cancel());
    planner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = planner;
    return ListenableBuilder(
      listenable: current ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final appearance = string(
          current?.preferences ?? {},
          'appearance',
          'system',
        );
        return MaterialApp(
          title: 'Órbita',
          debugShowCheckedModeBanner: false,
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          theme: orbitaTheme(Brightness.light),
          darkTheme: orbitaTheme(Brightness.dark),
          themeMode: switch (appearance) {
            'dark' => ThemeMode.dark,
            'light' => ThemeMode.light,
            _ => ThemeMode.system,
          },
          home: !ready
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : current != null
              ? PlannerShell(
                  key: ValueKey(current.account),
                  planner: current,
                  signOut: signOut,
                  reconnect: reconnect,
                  reauthorize: reauthorize,
                )
              : AccessPage(
                  cloud: cloud,
                  setup: setup,
                  enter: enter,
                  demo: demo,
                  initialProblem: problem,
                ),
        );
      },
    );
  }
}

class AccessPage extends StatefulWidget {
  const AccessPage({
    required this.cloud,
    required this.setup,
    required this.enter,
    required this.demo,
    required this.initialProblem,
    super.key,
  });

  final SupabaseClient? cloud;
  final Future<void> Function(String, String) setup;
  final Future<void> Function() enter;
  final Future<void> Function() demo;
  final String initialProblem;

  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  final mail = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  final url = TextEditingController();
  final key = TextEditingController();
  final form = GlobalKey<FormState>();
  String mode = 'login';
  String message = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    message = widget.initialProblem;
  }

  @override
  void dispose() {
    for (final c in [mail, password, code, url, key]) {
      c.dispose();
    }
    super.dispose();
  }

  void changeMode(String value) => setState(() {
    mode = value;
    message = '';
  });

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final auth = widget.cloud?.auth;
      final email = mail.text.trim();
      switch (mode) {
        case 'setup':
          await widget.setup(url.text.trim(), key.text.trim());
          if (mounted) changeMode('login');
        case 'register':
          final result = await auth!.signUp(
            email: email,
            password: password.text,
          );
          if (result.session != null) {
            await widget.enter();
          } else {
            if (!mounted) return;
            changeMode('confirm');
            setState(
              () => message =
                  'Confira o código de confirmação enviado ao seu e-mail.',
            );
          }
        case 'confirm':
          await auth!.verifyOTP(
            email: email,
            token: code.text.trim(),
            type: OtpType.signup,
          );
          await widget.enter();
        case 'recover':
          await auth!.resetPasswordForEmail(email);
          if (!mounted) return;
          changeMode('reset');
          setState(
            () => message =
                'Confira o código de recuperação enviado ao seu e-mail.',
          );
        case 'reset':
          await auth!.verifyOTP(
            email: email,
            token: code.text.trim(),
            type: OtpType.recovery,
          );
          await auth.updateUser(UserAttributes(password: password.text));
          await widget.enter();
        default:
          await auth!.signInWithPassword(email: email, password: password.text);
          await widget.enter();
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => message = error.message);
    } on AuthException catch (error) {
      if (mounted) setState(() => message = authMessage(error.code));
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Falha de conexão. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasCloud = widget.cloud != null;
    final heading = switch (mode) {
      'setup' => 'Conectar projeto',
      'register' => 'Criar conta',
      'confirm' => 'Confirmar e-mail',
      'recover' => 'Recuperar conta',
      'reset' => 'Escolher senha nova',
      _ => hasCloud ? 'Entrar na Órbita' : 'Seu dia em ordem',
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Brand(dark: false),
                  ),
                  const SizedBox(height: 26),
                  Panel(
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            heading,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 16),
                          if (mode == 'setup') ...[
                            textField(
                              url,
                              'URL do Supabase',
                              required: true,
                              type: TextInputType.url,
                            ),
                            textField(key, 'Chave publicável', required: true),
                          ] else if (hasCloud) ...[
                            textField(
                              mail,
                              'E-mail',
                              required: true,
                              type: TextInputType.emailAddress,
                            ),
                            if (mode == 'confirm' || mode == 'reset')
                              textField(
                                code,
                                'Código recebido',
                                required: true,
                                type: TextInputType.number,
                              ),
                            if (['login', 'register', 'reset'].contains(mode))
                              textField(
                                password,
                                'Senha',
                                required: true,
                                secret: true,
                                validate: (text) =>
                                    mode != 'login' && text.length < 8
                                    ? 'Use pelo menos 8 caracteres.'
                                    : null,
                              ),
                          ] else
                            const Text(
                              'Organize tarefas, metas e rotina. Conecte seu projeto para usar a mesma conta no Android e no Windows.',
                            ),
                          if (message.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                bottom: 8,
                              ),
                              child: Text(message),
                            ),
                          const SizedBox(height: 14),
                          if (hasCloud || mode == 'setup')
                            FilledButton(
                              onPressed: busy ? null : submit,
                              child: Text(
                                busy
                                    ? 'Aguarde…'
                                    : switch (mode) {
                                        'setup' => 'Conectar',
                                        'register' => 'Criar conta',
                                        'recover' => 'Enviar código',
                                        'confirm' => 'Confirmar e entrar',
                                        'reset' => 'Salvar senha',
                                        _ => 'Entrar',
                                      },
                              ),
                            )
                          else
                            FilledButton(
                              onPressed: () => changeMode('setup'),
                              child: const Text('Conectar Supabase'),
                            ),
                          if (mode != 'login')
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => changeMode('login'),
                              child: const Text('Voltar'),
                            )
                          else ...[
                            if (hasCloud)
                              Wrap(
                                spacing: 10,
                                children: [
                                  TextButton(
                                    onPressed: () => changeMode('register'),
                                    child: const Text('Criar conta'),
                                  ),
                                  TextButton(
                                    onPressed: () => changeMode('recover'),
                                    child: const Text('Esqueci a senha'),
                                  ),
                                ],
                              ),
                            TextButton(
                              onPressed: busy ? null : widget.demo,
                              child: const Text(
                                'Experimentar com dados de exemplo',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool isLegacyAnon(String key) {
  try {
    final payload = key.split('.')[1];
    return jsonMap(
          jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(payload))),
          ),
        )['role'] ==
        'anon';
  } catch (_) {
    return false;
  }
}

String authMessage(String? code) => switch (code) {
  'invalid_credentials' => 'E-mail ou senha incorretos.',
  'email_not_confirmed' => 'Confirme o e-mail para entrar.',
  'otp_expired' => 'O código expirou. Solicite outro.',
  'over_email_send_rate_limit' =>
    'Aguarde um minuto antes de solicitar outro código.',
  'user_already_exists' => 'Já existe uma conta com esse e-mail.',
  'weak_password' => 'Escolha uma senha mais forte.',
  _ => 'Não foi possível concluir. Confira os dados e a conexão.',
};
