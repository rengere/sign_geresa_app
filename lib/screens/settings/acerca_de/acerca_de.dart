import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:firmador_geresa/services/update_service.dart';

class AcercaDe extends StatefulWidget {
	const AcercaDe({super.key});

	@override
	State<AcercaDe> createState() => _AcercaDeState();
}

class _AcercaDeState extends State<AcercaDe> {
	late final Future<List<String>> _versiones;

	@override
	void initState() {
		super.initState();
		_versiones = Future.wait([
			UpdateService.versionInterfaz().catchError((Object _) => 'No disponible'),
			UpdateService.versionCriptografica().catchError((Object _) => 'No disponible'),
		]);
	}

	@override
	Widget build(BuildContext context) {
		return Scaffold(
			backgroundColor: Colors.transparent,
			body: Padding(
				padding: const EdgeInsets.only(top: 0, right: 0, bottom: 0, left: 0),
				child: Column(
					crossAxisAlignment: CrossAxisAlignment.start,
					children: [
						Text('Acerca de', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: context.textDark)),
						const SizedBox(height: 8),
						Text('Versiones instaladas de Firma GERESA.', style: TextStyle(fontSize: 14, color: context.textGrey)),
						const SizedBox(height: 24),
						FutureBuilder<List<String>>(
							future: _versiones,
							builder: (context, snapshot) {
								final versiones = snapshot.data;
								return Column(
									children: [
										_fila(context, Icons.desktop_windows_rounded, 'Módulo de interfaz', versiones?[0] ?? 'Consultando…'),
										Divider(color: context.borderColor, height: 1),
										_fila(context, Icons.security, 'Módulo criptográfico', versiones?[1] ?? 'Consultando…'),
									],
								);
							},
						),
					],
				),
			),
		);
	}

	Widget _fila(BuildContext context, IconData icono, String nombre, String version) {
		return Padding(
			padding: const EdgeInsets.symmetric(vertical: 12),
			child: Row(
				children: [
					Icon(icono, color: context.primaryPurple),
					const SizedBox(width: 12),
					Expanded(child: Text(nombre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: context.textDark))),
					Text(version, style: TextStyle(fontSize: 16, color: context.textDark)),
				],
			),
		);
	}
}
