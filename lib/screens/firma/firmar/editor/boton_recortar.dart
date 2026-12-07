import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';

class BotonRecortar extends StatelessWidget {
	final bool habilitado;
	final bool recortado;
	final VoidCallback onTap;
	const BotonRecortar({super.key, required this.habilitado, required this.recortado, required this.onTap});

	@override
	Widget build(BuildContext context) => Material(
		color: context.surfaceWhite,
		elevation: 2,
		borderRadius: BorderRadius.circular(context.radiusMd),
		child: IconButton(
			tooltip: 'Recortar documento',
			icon: const Icon(Icons.content_cut_rounded, size: 20),
			color: recortado ? context.primaryPurple : context.textDark,
			onPressed: habilitado ? onTap : null,
		),
	);
}
