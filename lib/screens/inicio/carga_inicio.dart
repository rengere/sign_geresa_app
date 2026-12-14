import 'package:flutter/material.dart';

class CargaInicio extends StatelessWidget {
	const CargaInicio({super.key});

	@override
	Widget build(BuildContext context) {
		return const Scaffold(
			body: Center(
				child: Column(
					mainAxisSize: MainAxisSize.min,
					children: [
						CircularProgressIndicator(),
						SizedBox(height: 24),
						Text('Iniciando Firma GERESA...'),
						SizedBox(height: 8),
						Text('Preparando el módulo criptográfico.'),
					],
				),
			),
		);
	}
}
