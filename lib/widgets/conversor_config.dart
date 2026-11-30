import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firmador_geresa/services/conversor_service.dart';

class ConversorConfig extends StatefulWidget {
	const ConversorConfig({super.key});
	@override
	State<ConversorConfig> createState() => _ConversorConfigState();
}

class _ConversorConfigState extends State<ConversorConfig> {
	final servicio = ConversorService.instancia;
	late final TextEditingController controlador;
	@override
	void initState() {
		super.initState();
		controlador = TextEditingController(text: servicio.ruta);
	}
	@override
	void dispose() {
		controlador.dispose();
		super.dispose();
	}
	Future<void> _examinar() async {
		final resultado = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['exe']);
		if (!mounted) return;
		final ruta = resultado?.files.single.path;
		if (ruta != null) controlador.text = ruta;
	}
	@override
	Widget build(BuildContext context) {
		return ListenableBuilder(
			listenable: servicio,
			builder: (context, _) => AlertDialog(
				title: const Text('Configuración de LibreOffice'),
				content: SizedBox(width: 540, child: Column(mainAxisSize: MainAxisSize.min, children: [
					TextField(controller: controlador, enabled: !servicio.ocupado, decoration: const InputDecoration(labelText: 'Ruta de soffice.exe')),
					TextButton(onPressed: servicio.ocupado ? null : _examinar, child: const Text('Examinar')),
					if (servicio.ocupado) const LinearProgressIndicator(),
					Text(servicio.detalle),
				])),
				actions: [
					TextButton(onPressed: servicio.ocupado ? null : () => servicio.guardarRuta(controlador.text), child: const Text('Guardar y comprobar')),
					TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar')),
				],
			),
		);
	}
}
