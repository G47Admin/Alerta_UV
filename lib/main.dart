import 'dart:async';
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';

import 'firebase_options.dart';
import 'screens/admin_dashboard.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/meteo_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (_supportsBackgroundService()) {
    await _initializeBackgroundService();
  }
  runApp(const MyApp());
}

const Duration _uvPollInterval = Duration(minutes: 15);

bool _supportsBackgroundService() {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

Future<void> reportarNube(double valorUV) async {
  try {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    final User? currentUser = FirebaseAuth.instance.currentUser;
    String? ownerId;
    String? displayName;
    String? email;

    if (currentUser != null) {
      final DocumentReference<Map<String, dynamic>> ref = db
          .collection('users')
          .doc(currentUser.uid);
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await ref.get();
      final Map<String, dynamic>? profile = snapshot.data();
      ownerId = profile?['ownerId'] as String? ?? currentUser.uid;
      displayName =
          profile?['displayName'] as String? ?? currentUser.displayName;
      email = profile?['email'] as String? ?? currentUser.email;

      await ref.set({
        'ultimoUv': valorUV,
        'ultimaLectura': FieldValue.serverTimestamp(),
        'alertaActiva': valorUV > 6,
      }, SetOptions(merge: true));
    }

    final FieldValue timestamp = FieldValue.serverTimestamp();
    final String dispositivo = currentUser?.displayName ?? 'UV Alert App';
    final String ownerReference = ownerId ?? currentUser?.uid ?? 'standalone';

    await db.collection('lecturas').add({
      'uv': valorUV,
      'fecha': timestamp,
      'dispositivo': dispositivo,
      'alerta': valorUV > 6,
      'usuarioId': currentUser?.uid,
      'ownerId': ownerReference,
    });

    if (currentUser != null) {
      await db.collection('eventos').add({
        'type': 'uv',
        'userId': currentUser.uid,
        'ownerId': ownerReference,
        'timestamp': timestamp,
        'uv': valorUV,
        'alerta': valorUV > 6,
        'userEmail': email ?? currentUser.email,
        'userName': displayName ?? currentUser.displayName ?? currentUser.email,
      });
    }

    debugPrint('Dato subido a Firebase: $valorUV');
  } catch (error) {
    debugPrint('Error al subir dato a Firebase: $error');
  }
}

Future<void> _initializeBackgroundService() async {
  final FlutterBackgroundService service = FlutterBackgroundService();

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: _onServiceStart,
      autoStart: true,
      isForegroundMode: true,
      notificationChannelId: 'uv_alert_channel',
      initialNotificationTitle: 'UV Alert activo',
      initialNotificationContent: 'Monitoreando radiación UV en segundo plano',
      foregroundServiceNotificationId: 889,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: true,
      onForeground: _onServiceStart,
      onBackground: _onIosBackground,
    ),
  );

  await service.startService();
}

@pragma('vm:entry-point')
Future<bool> _onIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  return true;
}

@pragma('vm:entry-point')
void _onServiceStart(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final MeteoService meteoService = MeteoService();

  service.on('stopService').listen((event) {
    service.stopSelf();
  });

  Future<void> pushUvUpdate() async {
    double uvValue = 0;
    try {
      uvValue = await meteoService.getUVIndex();
      await reportarNube(uvValue);
    } catch (error, stackTrace) {
      debugPrint('Error al obtener el índice UV: $error');
      debugPrint('$stackTrace');
    }

    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'UV actual: ${uvValue.toStringAsFixed(1)}',
        content: 'Puerto Montt monitoreado en segundo plano',
      );
    }

    service.invoke('uv-update', {'value': uvValue});
  }

  await pushUvUpdate();

  Timer.periodic(_uvPollInterval, (timer) async {
    await pushUvUpdate();
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      routes: {LoginScreen.routeName: (context) => const LoginScreen()},
      home: const RootShell(),
    );
  }
}

class RootShell extends StatelessWidget {
  const RootShell({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _FullScreenLoader(label: 'Preparando sesión...');
        }
        if (snapshot.hasError) {
          return _FullScreenError(
            message: 'Error de autenticación',
            details: '${snapshot.error}',
          );
        }

        final User? user = snapshot.data;
        if (user == null) {
          return UvAlertScreen(
            currentUser: null,
            profile: null,
            onLoginRequested: () {
              Navigator.of(context).pushNamed(LoginScreen.routeName);
            },
          );
        }

        return FutureBuilder<AppUserProfile>(
          key: ValueKey<String>('profile-${user.uid}'),
          future: AuthService.instance.syncAndRecordLogin(user),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState == ConnectionState.waiting) {
              return const _FullScreenLoader(label: 'Sincronizando perfil...');
            }
            if (profileSnapshot.hasError || !profileSnapshot.hasData) {
              return _FullScreenError(
                message: 'No se pudo cargar el perfil',
                details: profileSnapshot.error?.toString(),
              );
            }

            final AppUserProfile profile = profileSnapshot.data!;
            if (profile.role == UserRole.admin) {
              return AdminDashboard(currentUser: user, profile: profile);
            }
            return UvAlertScreen(
              currentUser: user,
              profile: profile,
              onLoginRequested: () {
                Navigator.of(context).pushNamed(LoginScreen.routeName);
              },
            );
          },
        );
      },
    );
  }
}

class _FullScreenLoader extends StatelessWidget {
  const _FullScreenLoader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(label),
          ],
        ),
      ),
    );
  }
}

class _FullScreenError extends StatelessWidget {
  const _FullScreenError({required this.message, this.details});

  final String message;
  final String? details;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 48),
              const SizedBox(height: 16),
              Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              if (details != null) ...[
                const SizedBox(height: 8),
                Text(
                  details!,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.black54),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => AuthService.instance.signOut(),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UvAlertScreen extends StatefulWidget {
  const UvAlertScreen({
    super.key,
    this.currentUser,
    this.profile,
    this.onLoginRequested,
  });

  final User? currentUser;
  final AppUserProfile? profile;
  final VoidCallback? onLoginRequested;

  @override
  State<UvAlertScreen> createState() => _UvAlertScreenState();
}

class _UvAlertScreenState extends State<UvAlertScreen> {
  final MeteoService _service = MeteoService();
  FlutterBackgroundService? _backgroundService;
  StreamSubscription<Map<String, dynamic>?>? _serviceSubscription;
  late Future<double> _uvFuture;
  Timer? _webRefreshTimer;
  double? _lastUvValue;

  Future<void> _signOut() async {
    await AuthService.instance.signOut();
  }

  void _openLogin() {
    if (widget.onLoginRequested != null) {
      widget.onLoginRequested!();
      return;
    }
    Navigator.of(context).pushNamed(LoginScreen.routeName);
  }

  @override
  void initState() {
    super.initState();
    _uvFuture = _fetchAndReportUv();
    _listenToBackgroundUpdates();
    _startWebAutoRefresh();
  }

  @override
  void dispose() {
    _serviceSubscription?.cancel();
    _webRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshUv() async {
    setState(() {
      _uvFuture = _fetchAndReportUv();
    });
    await _uvFuture;
  }

  Future<double> _fetchAndReportUv() async {
    final double uvValue = await _service.getUVIndex();
    await reportarNube(uvValue);
    return uvValue;
  }

  void _listenToBackgroundUpdates() {
    if (!_supportsBackgroundService()) return;
    _backgroundService ??= FlutterBackgroundService();
    _serviceSubscription = _backgroundService!.on('uv-update').listen((event) {
      final double? value = (event?['value'] as num?)?.toDouble();
      if (value == null) return;
      setState(() {
        _uvFuture = Future<double>.value(value);
      });
    });
  }

  void _startWebAutoRefresh() {
    if (!kIsWeb) return;
    _webRefreshTimer = Timer.periodic(_uvPollInterval, (_) {
      if (!mounted) return;
      setState(() {
        _uvFuture = _fetchAndReportUv();
      });
    });
  }

  Future<void> _subirDatoDemo() async {
    final double uvValue = _lastUvValue ?? 0;
    try {
      await reportarNube(uvValue);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('¡Dato subido a la nube!')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error al subir dato: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget scrollableContent = RefreshIndicator(
      onRefresh: _refreshUv,
      color: Colors.black,
      child: FutureBuilder<double>(
        future: _uvFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 120),
                Icon(Icons.cloud_off, color: Colors.grey.shade600, size: 64),
                const SizedBox(height: 24),
                Text(
                  'No pudimos conectar con MeteoChile',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Desliza hacia abajo para reintentar.\n${snapshot.error}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.black54),
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }

          final double uvValue = snapshot.data ?? 0;
          _lastUvValue = uvValue;
          final _UvLevel level = _classifyUv(uvValue);

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              _ConnectionBanner(isConnected: uvValue > 0),
              const SizedBox(height: 24),
              _UvDisplayCard(value: uvValue, level: level),
              const SizedBox(height: 24),
              _UvTrafficLight(activeLevel: level),
              const SizedBox(height: 24),
              const _ProtectionGrid(),
            ],
          );
        },
      ),
    );

    final Map<String, dynamic>? profileData = widget.profile?.data;
    final String title =
        profileData?['displayName'] as String? ??
        widget.currentUser?.displayName ??
        widget.currentUser?.email ??
        'UV Alert';
    final bool isLoggedIn = widget.currentUser != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: Text(title),
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.black87,
        actions: [
          if (!isLoggedIn)
            TextButton.icon(
              onPressed: _openLogin,
              icon: const Icon(Icons.lock_open),
              label: const Text('Admin'),
            )
          else
            IconButton(
              tooltip: 'Cerrar sesión',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool showScrollbar = kIsWeb || constraints.maxWidth >= 900;
            if (showScrollbar) {
              scrollableContent = Scrollbar(
                thumbVisibility: true,
                interactive: true,
                child: scrollableContent,
              );
            }
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: scrollableContent,
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _subirDatoDemo,
        icon: const Icon(Icons.cloud_upload),
        label: const Text('Subir dato'),
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    final Color iconColor = isConnected ? Colors.green : Colors.red;
    final String label = isConnected
        ? 'Conectado a MeteoChile'
        : 'Sin conexión';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            isConnected ? Icons.cloud_done : Icons.cloud_off,
            color: iconColor,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                Text(
                  'Puerto Montt · datos en vivo',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.black54),
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_downward, size: 16, color: Colors.black54),
        ],
      ),
    );
  }
}

class _UvDisplayCard extends StatelessWidget {
  const _UvDisplayCard({required this.value, required this.level});

  final double value;
  final _UvLevel level;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [level.color, level.color.withValues(alpha: 0.85)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        boxShadow: [
          BoxShadow(
            color: level.color.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'UV Índice',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value.toStringAsFixed(1),
            style: Theme.of(context).textTheme.displayLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            level.risk,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _UvTrafficLight extends StatelessWidget {
  const _UvTrafficLight({required this.activeLevel});

  final _UvLevel activeLevel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Semáforo UVI',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Row(
          children: _uvLevels.map((level) {
            final bool isActive = level == activeLevel;
            return Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 54,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: level.color.withValues(alpha: isActive ? 1 : 0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isActive
                        ? Colors.black.withValues(alpha: 0.2)
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Center(
                  child: Text(
                    level.shortLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isActive ? Colors.white : Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ProtectionGrid extends StatelessWidget {
  const _ProtectionGrid();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Protección recomendada',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          GridView.count(
            shrinkWrap: true,
            crossAxisCount: 2,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.5,
            children: _protectionTips.map((tip) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(tip.icon, size: 36, color: _tipIconColor),
                  const SizedBox(height: 8),
                  Text(
                    tip.label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _ProtectionTip {
  const _ProtectionTip({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class _UvLevel {
  const _UvLevel({
    required this.min,
    required this.max,
    required this.risk,
    required this.color,
    required this.shortLabel,
  });

  final double min;
  final double max;
  final String risk;
  final Color color;
  final String shortLabel;
}

const List<_UvLevel> _uvLevels = [
  _UvLevel(
    min: 0,
    max: 2.9,
    risk: 'Riesgo Bajo',
    color: Color(0xFF4CAF50),
    shortLabel: 'Bajo',
  ),
  _UvLevel(
    min: 3,
    max: 5.9,
    risk: 'Riesgo Moderado',
    color: Color(0xFFFFEB3B),
    shortLabel: 'Moderado',
  ),
  _UvLevel(
    min: 6,
    max: 7.9,
    risk: 'Riesgo Alto',
    color: Color(0xFFFF9800),
    shortLabel: 'Alto',
  ),
  _UvLevel(
    min: 8,
    max: 10.9,
    risk: 'Riesgo Muy Alto',
    color: Color(0xFFF44336),
    shortLabel: 'Muy alto',
  ),
  _UvLevel(
    min: 11,
    max: double.infinity,
    risk: 'Riesgo Extremo',
    color: Color(0xFF6A1B9A),
    shortLabel: 'Extremo',
  ),
];

_UvLevel _classifyUv(double value) {
  for (final level in _uvLevels) {
    if (value <= level.max) {
      return level;
    }
  }
  return _uvLevels.last;
}

const Color _tipIconColor = Colors.black87;

const List<_ProtectionTip> _protectionTips = [
  _ProtectionTip(icon: Icons.hiking, label: 'Gorro'),
  _ProtectionTip(icon: Icons.remove_red_eye, label: 'Lentes'),
  _ProtectionTip(icon: Icons.opacity, label: 'Bloqueador'),
  _ProtectionTip(icon: Icons.umbrella, label: 'Sombra'),
];
