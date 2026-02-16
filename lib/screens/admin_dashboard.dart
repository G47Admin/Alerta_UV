import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    super.key,
    required this.currentUser,
    required this.profile,
  });

  final User currentUser;
  final AppUserProfile profile;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  final AuthService _authService = AuthService.instance;

  Future<void> _handleSignOut() async {
    await _authService.signOut();
  }

  Future<void> _openCreateUserDialog() async {
    final TextEditingController emailController = TextEditingController();
    final TextEditingController nameController = TextEditingController();
    String? errorMessage;
    bool loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Crear usuario simple'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Correo Gmail',
                      hintText: 'usuario@gmail.com',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del usuario',
                    ),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      errorMessage!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: loading
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: loading
                      ? null
                      : () async {
                          setState(() {
                            loading = true;
                            errorMessage = null;
                          });
                          try {
                            final CreatedUserPayload payload =
                                await _authService.createSimpleUser(
                                  email: emailController.text,
                                  displayName: nameController.text,
                                );
                            if (!context.mounted) return;
                            Navigator.of(dialogContext).pop();
                            await _showPasswordDialog(payload);
                          } catch (error) {
                            if (!context.mounted) return;
                            setState(() {
                              errorMessage = error.toString();
                            });
                          } finally {
                            if (!context.mounted) return;
                            setState(() {
                              loading = false;
                            });
                          }
                        },
                  child: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Crear'),
                ),
              ],
            );
          },
        );
      },
    );

    emailController.dispose();
    nameController.dispose();
  }

  Future<void> _showPasswordDialog(CreatedUserPayload payload) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Usuario creado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Correo: ${payload.email}'),
              const SizedBox(height: 12),
              SelectableText(
                'Contraseña temporal: ${payload.temporaryPassword}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Comparte estas credenciales de manera segura. El usuario podrá cambiar su contraseña al ingresar por primera vez.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final String greeting =
        widget.profile.data['displayName'] as String? ??
        widget.currentUser.displayName ??
        widget.currentUser.email ??
        'Administrador';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: const Text('Panel administrador'),
        actions: [
          IconButton(
            onPressed: _handleSignOut,
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateUserDialog,
        icon: const Icon(Icons.person_add),
        label: const Text('Crear usuario'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 120),
        children: [
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hola, $greeting',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Desde aquí puedes crear usuarios simples, monitorear sus accesos y revisar alertas de radiación UV en tiempo real.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          _ManagedUsersSection(adminId: widget.currentUser.uid),
          const SizedBox(height: 24),
          _AlertsFeed(adminId: widget.currentUser.uid),
        ],
      ),
    );
  }
}

class _ManagedUsersSection extends StatelessWidget {
  const _ManagedUsersSection({required this.adminId});

  final String adminId;

  @override
  Widget build(BuildContext context) {
    final Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection('users')
        .where('ownerId', isEqualTo: adminId);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Usuarios creados',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: query.snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Text('Error al cargar: ${snapshot.error}');
                }
                final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
                    snapshot.data?.docs ?? [];
                docs.sort((a, b) {
                  final String aName =
                      (a.data()['displayName'] as String? ?? '').toLowerCase();
                  final String bName =
                      (b.data()['displayName'] as String? ?? '').toLowerCase();
                  return aName.compareTo(bName);
                });

                if (docs.isEmpty) {
                  return const Text('Aún no has creado usuarios.');
                }

                return Column(
                  children: docs.map((doc) {
                    final Map<String, dynamic> data = doc.data();
                    final double? lastUv = (data['ultimoUv'] as num?)
                        ?.toDouble();
                    final Timestamp? lastLogin =
                        data['lastLogin'] as Timestamp?;
                    final Timestamp? lastReading =
                        data['ultimaLectura'] as Timestamp?;
                    final bool alertaActiva =
                        data['alertaActiva'] as bool? ?? false;
                    final String status =
                        (data['status'] as String? ?? 'pending').toLowerCase();
                    final bool isActive = status == 'active';
                    final String displayName =
                        (data['displayName'] as String? ??
                                data['email'] as String? ??
                                'Usuario')
                            .trim();
                    final String avatarLabel = displayName.isEmpty
                        ? '?'
                        : displayName[0].toUpperCase();

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: alertaActiva
                            ? Colors.redAccent
                            : Colors.blueGrey,
                        child: Text(
                          avatarLabel,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              displayName.isEmpty
                                  ? data['email'] as String? ?? 'Usuario'
                                  : displayName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (alertaActiva)
                            const Padding(
                              padding: EdgeInsets.only(left: 8),
                              child: Icon(
                                Icons.warning_rounded,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                            ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Último acceso: ${_formatTimestamp(lastLogin)}'),
                          Text(
                            'Última lectura: ${_formatTimestamp(lastReading)}',
                          ),
                        ],
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            lastUv == null
                                ? '--'
                                : 'UV ${lastUv.toStringAsFixed(1)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: alertaActiva ? Colors.red : Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            alignment: Alignment.centerRight,
                            child: Chip(
                              label: Text(isActive ? 'Activo' : 'Pendiente'),
                              backgroundColor: isActive
                                  ? Colors.green.shade50
                                  : Colors.orange.shade50,
                              labelStyle: TextStyle(
                                color: isActive
                                    ? Colors.green.shade800
                                    : Colors.orange.shade800,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertsFeed extends StatelessWidget {
  const _AlertsFeed({required this.adminId});

  final String adminId;

  @override
  Widget build(BuildContext context) {
    final Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection('eventos')
        .where('ownerId', isEqualTo: adminId)
        .orderBy('timestamp', descending: true)
        .limit(25);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Alertas recientes',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: query.snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Text('Error al cargar alertas: ${snapshot.error}');
                }
                final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs =
                    snapshot.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Text('Sin alertas aún.');
                }

                return Column(
                  children: docs.map((doc) {
                    final Map<String, dynamic> data = doc.data();
                    final Timestamp? timestamp =
                        data['timestamp'] as Timestamp?;
                    final String type = data['type'] as String? ?? 'uv';
                    final bool alerta = data['alerta'] as bool? ?? false;
                    final double? uv = (data['uv'] as num?)?.toDouble();
                    final String userName =
                        data['userName'] as String? ?? 'Usuario';

                    String description;
                    IconData icon;
                    Color iconColor;
                    if (type == 'login') {
                      description = '$userName inició sesión';
                      icon = Icons.login;
                      iconColor = Colors.blueAccent;
                    } else {
                      description = alerta
                          ? 'Alerta UV de $userName'
                          : 'Lectura de $userName';
                      if (uv != null) {
                        description = '$description (${uv.toStringAsFixed(1)})';
                      }
                      icon = alerta ? Icons.warning_rounded : Icons.wb_sunny;
                      iconColor = alerta
                          ? Colors.redAccent
                          : Colors.orangeAccent;
                    }

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: iconColor.withValues(alpha: 0.15),
                        child: Icon(icon, color: iconColor),
                      ),
                      title: Text(description),
                      subtitle: Text(_formatTimestamp(timestamp)),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _formatTimestamp(Timestamp? timestamp) {
  if (timestamp == null) {
    return 'Sin registro';
  }
  final DateTime date = timestamp.toDate().toLocal();
  final String day = date.day.toString().padLeft(2, '0');
  final String month = date.month.toString().padLeft(2, '0');
  final String hour = date.hour.toString().padLeft(2, '0');
  final String minute = date.minute.toString().padLeft(2, '0');
  return '$day/$month $hour:$minute';
}
