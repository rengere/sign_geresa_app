import 'package:flutter/material.dart';
import 'package:firmador_geresa/screens/settings/documentos/documentos.dart';

class ConversorConfig extends StatelessWidget {
	const ConversorConfig({super.key});

	@override
	Widget build(BuildContext context) {
		return AlertDialog(
			title: const Text('Conversores'),
			content: const SizedBox(width: 600, height: 560, child: Documentos()),
			actions: [
				TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar')),
			],
		);
	}
}
