import 'package:flutter/foundation.dart' show kDebugMode;
// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../providers/app_state_provider.dart';
import '../services/api_service.dart';
import '../widgets/selector_tema.dart';

/// Login del cliente contra `POST /api/v1/auth/token`. El JWT se guarda en
/// shared_preferences y viaja como `Authorization: Bearer` en las rutas protegidas.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _enviando = false;
  bool _ocultar = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _ingresar() async {
    if (_enviando || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await context.read<AppStateProvider>().login(_email.text, _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = ApiService.mensajeDeError(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aviso = context.watch<AppStateProvider>().avisoSesion;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(actions: const [MenuOpciones()]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.directions_car_filled, size: 64, color: tema.colorScheme.primary),
                      const SizedBox(height: 8),
                      Text('RentaFacil EC', textAlign: TextAlign.center, style: tema.textTheme.headlineMedium),
                      Text('Alquiler de autos · App del cliente',
                          textAlign: TextAlign.center, style: tema.textTheme.bodyMedium),
                      const SizedBox(height: 24),
                      if (aviso != null) ...[
                        Text(aviso, textAlign: TextAlign.center, style: TextStyle(color: tema.colorScheme.error)),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Icons.email)),
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        validator: (v) {
                          final s = v?.trim() ?? '';
                          if (s.isEmpty) return 'Ingresa tu correo';
                          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) return 'Correo no válido';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _ocultar,
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(
                            tooltip: _ocultar ? 'Mostrar contraseña' : 'Ocultar contraseña',
                            icon: Icon(_ocultar ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _ocultar = !_ocultar),
                          ),
                        ),
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _ingresar(),
                        validator: (v) => (v ?? '').isEmpty ? 'Ingresa tu contraseña' : null,
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) ...[
                        Text(_error!, style: TextStyle(color: tema.colorScheme.error)),
                        const SizedBox(height: 12),
                      ],
                      FilledButton(
                        onPressed: _enviando ? null : _ingresar,
                        child: _enviando
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Ingresar'),
                      ),
                      // Dato técnico: solo en builds de desarrollo, nunca en release.
                      if (kDebugMode) ...[
                        const SizedBox(height: 24),
                        Text(
                          'API: ${ApiConfig.baseUrl}',
                          textAlign: TextAlign.center,
                          style: tema.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón de la AppBar para cerrar sesión (usado en Catálogo y Mis Reservas).
class BotonCerrarSesion extends StatelessWidget {
  const BotonCerrarSesion({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Cerrar sesión',
        icon: const Icon(Icons.logout),
        onPressed: () async {
          final estado = context.read<AppStateProvider>();
          Navigator.of(context).popUntil((r) => r.isFirst);
          await estado.logout();
        },
      );
}
