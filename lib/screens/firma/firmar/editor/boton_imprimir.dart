import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BotonImprimir extends StatelessWidget {
	final Uint8List bytes;
	final bool habilitado;
	const BotonImprimir({super.key, required this.bytes, required this.habilitado});
	@override
	Widget build(BuildContext context) => Material(color: context.surfaceWhite, elevation: 2, borderRadius: BorderRadius.circular(context.radiusMd), child: IconButton(tooltip: 'Imprimir documento', icon: const Icon(Icons.print_outlined, size: 20), color: context.textDark, onPressed: !habilitado || bytes.isEmpty ? null : () async {
		try { await Printing.layoutPdf(onLayout: (_) async => bytes); }
		catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al imprimir: $e'))); }
	}));
}
