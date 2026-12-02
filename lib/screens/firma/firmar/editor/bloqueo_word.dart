import 'package:flutter/material.dart';
import 'package:firmador_geresa/services/word_edicion_service.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BloqueoWord extends StatelessWidget {
	final bool actualizando, incierto, ocupado;
	final VoidCallback onCerrar;
	const BloqueoWord({super.key, required this.actualizando, required this.incierto, required this.ocupado, required this.onCerrar});

	@override
	Widget build(BuildContext context) {
		final color = context.primaryPurple;
		return Listener(
			behavior: HitTestBehavior.opaque,
			child: ColoredBox(
				color: context.surfaceWhite.withValues(alpha: .95),
				child: CustomPaint(
					painter: _Puntos(color),
					child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
						if (actualizando || ocupado)
							CircularProgressIndicator(color: color)
						else
							Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(color: color.withValues(alpha: .09), shape: BoxShape.circle), child: Icon(Icons.lock_outline_rounded, color: color, size: 38)),
						const SizedBox(height: 20),
						Text(actualizando ? 'Actualizando documento...' : ocupado ? 'Procesando Word...' : incierto ? 'Comprobando estado de Word' : 'Documento en edición', style: TextStyle(color: context.textDark, fontSize: 18, fontWeight: FontWeight.w600)),
						const SizedBox(height: 8),
						Text('Guarda los cambios y cierra el documento en Word para continuar.', textAlign: TextAlign.center, style: TextStyle(color: context.textGrey)),
						const SizedBox(height: 24),
						TextButton.icon(onPressed: actualizando || ocupado ? null : onCerrar, icon: const Icon(Icons.power_settings_new_rounded, size: 16), label: const Text('Forzar cierre'), style: TextButton.styleFrom(foregroundColor: context.textGrey)),
					])),
				),
			),
		);
	}
}

class _Puntos extends CustomPainter {
	final Color color;
	_Puntos(this.color);
	@override
	void paint(Canvas canvas, Size size) {
		final paint = Paint()..color = color.withValues(alpha: .13);
		for (double x = 8; x < size.width; x += 12) {
			for (double y = 8; y < size.height; y += 12) { canvas.drawCircle(Offset(x, y), .8, paint); }
		}
	}
	@override
	bool shouldRepaint(covariant _Puntos oldDelegate) => oldDelegate.color != color;
}

Future<void> mostrarCierreWord(BuildContext context, String ruta) async {
	await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _DialogoCierre(ruta: ruta));
}

class _DialogoCierre extends StatefulWidget {
	final String ruta;
	const _DialogoCierre({required this.ruta});
	@override
	State<_DialogoCierre> createState() => _DialogoCierreState();
}

class _DialogoCierreState extends State<_DialogoCierre> {
	int _fase = 0;
	bool _ocupado = false;
	String _error = '';

	Future<void> _intentar(bool descartar) async {
		setState(() { _ocupado = true; _error = ''; });
		try {
			await WordEdicionService.cerrar(widget.ruta, descartar: descartar);
		} catch (e) { _error = '$e'; }
		final estado = await WordEdicionService.estado(widget.ruta);
		if (!mounted) return;
		if (estado == 'cerrado') { Navigator.of(context).pop(); return; }
		setState(() { _ocupado = false; _fase = descartar ? 2 : 1; });
	}

	@override
	Widget build(BuildContext context) {
		return PopScope(canPop: !_ocupado, child: AlertDialog(
			title: Text(_ocupado ? 'Cerrando documento...' : _fase == 0 ? '¿Forzar cierre de Word?' : _fase == 1 ? 'No se pudo cerrar el documento' : 'No se pudo confirmar el cierre'),
			content: SizedBox(width: 380, child: Column(mainAxisSize: MainAxisSize.min, children: [
				if (_ocupado) const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())
				else Text(_fase == 0 ? 'Se intentará guardar y cerrar únicamente este documento.' : _fase == 1 ? '¿Deseas intentar cerrar el documento sin guardar? Los cambios pendientes podrían perderse.' : 'Word no responde o no se pudo identificar el documento. Cierra Word manualmente desde Windows. El editor seguirá bloqueado hasta verificar el cierre.'),
				if (!_ocupado && _error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
			])),
			actions: _ocupado ? [] : [
				TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(_fase == 2 ? 'Cerrar aviso' : 'Cancelar')),
				if (_fase < 2) FilledButton(onPressed: () => _intentar(_fase == 1), child: Text(_fase == 0 ? 'Confirmar' : 'Cerrar sin guardar')),
			],
		));
	}
}
