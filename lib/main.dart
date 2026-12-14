import 'dart:async';
import 'dart:io';
import 'package:firmador_geresa/services/conversor_service.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/assets/theme/window_config.dart';
import 'package:firmador_geresa/assets/tools/files_manag/json_storage.dart';
import 'package:firmador_geresa/screens/nav/navi_bar.dart';
import 'package:firmador_geresa/services/signer_service.dart';
import 'package:firmador_geresa/services/log_service.dart';
import 'package:firmador_geresa/screens/inicio/carga_inicio.dart';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:window_manager/window_manager.dart';

void main() async {
	LogService.inicializar();
	try {
		WidgetsFlutterBinding.ensureInitialized();

		// Necesario para que onWindowClose (abajo) funcione: es lo que
		await windowManager.ensureInitialized();
		await WindowConfig.inicializar();
		await windowManager.setPreventClose(true);

		// Inicializar JSON Storage
		await JsonStorage.init();
		await ConversorService.instancia.inicializar();

		// Mostrar la interfaz antes de iniciar el módulo criptográfico.
		runApp(const ProviderScope(child: FirmadorApp()));
	} catch (e, stack) {
		LogService.registrar(LogOrigen.inicio, e, stack, nivel: LogNivel.fatal);
		rethrow;
	}
}

class FirmadorApp extends StatefulWidget {
	const FirmadorApp({super.key});

	@override
	State<FirmadorApp> createState() => _FirmadorAppState();
}

class _FirmadorAppState extends State<FirmadorApp> with WidgetsBindingObserver, WindowListener {
	bool _cerrando = false;
	bool _cargando = true;
	String? _errorInicio;
	Future<void>? _inicioApi;
	@override
	void initState() {
		super.initState();
		WidgetsBinding.instance.addObserver(this);
		windowManager.addListener(this);
		WidgetsBinding.instance.addPostFrameCallback((_) {
			if (!mounted || _cerrando) return;
			_inicioApi = _iniciarApi();
		});
	}

	Future<void> _iniciarApi() async {
		String? errorInicio;
		try {
			await SignerService.start();
		} catch (e, stack) {
			LogService.registrar(LogOrigen.inicioApi, e, stack, nivel: LogNivel.fatal);
			errorInicio = e.toString();
			debugPrint('[Inicio] $e');
		}
		if (!mounted || _cerrando) return;
		setState(() {
			_errorInicio = errorInicio;
			_cargando = false;
		});
	}

	@override
	void dispose() {
		WidgetsBinding.instance.removeObserver(this);
		windowManager.removeListener(this);
		super.dispose();
	}

	@override
	void didChangeAppLifecycleState(AppLifecycleState state) {
		if (state == AppLifecycleState.detached) {
			unawaited(SignerService.stop().catchError((Object e, StackTrace stack) {
				LogService.registrar(LogOrigen.cierreApi, e, stack);
				debugPrint('[Cierre] $e');
			}));
		}
	}

	// Cierre idempotente con respaldo si el runner no termina.
	@override
	void onWindowClose() async {
		if (_cerrando) return;
		_cerrando = true;
		try {
			// Evitar que el inicio de Java se cruce con su cierre.
			await _inicioApi;
			await SignerService.stop();
		} catch (e, stack) {
			LogService.registrar(LogOrigen.cierreApi, e, stack);
			debugPrint('[Cierre] $e');
		} finally {
			Timer(const Duration(seconds: 5), () => exit(0));
			try {
				await windowManager.destroy().timeout(const Duration(seconds: 3));
			} catch (e, stack) {
				LogService.registrar(LogOrigen.cierreVentana, e, stack, nivel: LogNivel.fatal);
				debugPrint('[Cierre] $e');
				exit(0);
			}
		}
	}

	@override
	Widget build(BuildContext context) {
		return MaterialApp(
			debugShowCheckedModeBanner: false,
			theme: AppTheme.lightTheme,
			title: 'Firmador GERESA Cusco',
			localizationsDelegates: const [
				...GlobalMaterialLocalizations.delegates,
				...mui.GlobalMaterialLocalizations.delegates,
			],
			supportedLocales: const [Locale('es')],
			locale: const Locale('es'),
			home: _cargando
				? const CargaInicio()
				: _errorInicio == null
				? const NaviBar()
				: Scaffold(
					appBar: AppBar(title: const Text('Firmador GERESA Cusco')),
					body: Center(child: Padding(
						padding: const EdgeInsets.all(24),
						child: Column(mainAxisSize: MainAxisSize.min, children: [
							const Text('No se pudo iniciar la API de firma.'),
							const SizedBox(height: 12),
							SelectableText(_errorInicio!),
							const SizedBox(height: 16),
							ElevatedButton(onPressed: onWindowClose, child: const Text('Cerrar')),
						]),
					)),
				),
		);
	}
}


