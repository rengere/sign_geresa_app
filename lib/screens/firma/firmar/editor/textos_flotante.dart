import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'formato_texto_panel.dart';
import 'texto_documento_visual.dart';

/// Panel flotante "Añadir texto", con el mismo patrón visual que
/// [NotasFlotante]: un cuadro para componer un texto nuevo (con sus
/// herramientas de formato) y, debajo, la cola de textos que ya se
/// colocaron sobre el documento, cada uno con su botón para eliminarlo.
///
/// A diferencia de las notas, estos textos SÍ se imprimen en el documento
/// al confirmar, por eso el panel lo deja explícito en la descripción.
class TextosFlotante extends StatelessWidget {
	final TextEditingController controller;
	final FormatoTextoDocumento formato;
	final List<TextoColocado> textos;
	final bool habilitado; // Permite escribir/arrastrar un texto nuevo.
	final bool puedeArrastrar;
	final ValueChanged<FormatoTextoDocumento> onFormatoCambiado;
	final ValueChanged<String> onEliminar; // id del texto a eliminar.
	final ValueChanged<TextoColocado> onSeleccionar;
	final VoidCallback onCerrar;
	final Size Function(String texto) medir;

	const TextosFlotante({
		super.key,
		required this.controller,
		required this.formato,
		required this.textos,
		required this.habilitado,
		required this.puedeArrastrar,
		required this.onFormatoCambiado,
		required this.onEliminar,
		required this.onSeleccionar,
		required this.onCerrar,
		required this.medir,
	});

	@override
	Widget build(BuildContext context) {
		return Material(
			color: context.surfaceWhite, elevation: 12, shadowColor: Colors.black45,
			borderRadius: BorderRadius.circular(context.radiusLg), clipBehavior: Clip.antiAlias,
			child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
				Row(children: [
					Icon(Icons.text_fields_rounded, color: context.primaryPurple),
					const SizedBox(width: 8),
					const Expanded(child: Text('Añadir texto', style: TextStyle(fontWeight: FontWeight.bold))),
					IconButton(tooltip: 'Cerrar', onPressed: onCerrar, icon: const Icon(Icons.close)),
				]),
				Padding(
					padding: const EdgeInsets.only(bottom: 8),
					child: Text(
						'Este texto se imprimirá en el documento.',
						style: TextStyle(fontSize: 12, color: context.textGrey),
					),
				),
				const Divider(height: 1),
				Expanded(child: ListView(padding: EdgeInsets.zero, children: [
				Container(
					padding: const EdgeInsets.all(8),
					decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(context.radiusMd)),
					child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
						ValueListenableBuilder<TextEditingValue>(
							valueListenable: controller,
							builder: (context, value, _) {
								final texto = value.text.trim();
								final activo = habilitado && puedeArrastrar && texto.isNotEmpty;
								final medida = medir(value.text);
								return Center(
									child: Draggable<String>(
										data: value.text,
										maxSimultaneousDrags: activo ? 1 : 0,
										dragAnchorStrategy: (draggable, ctx, position) => Offset(medida.width / 2, medida.height / 2),
										feedback: Material(color: Colors.transparent, child: Opacity(opacity: 0.85, child: TextoDocumentoVisual(texto: value.text, formato: formato, ancho: medida.width, alto: medida.height))),
										childWhenDragging: Opacity(opacity: 0.3, child: Icon(Icons.drag_indicator, color: context.textGrey)),
										child: Opacity(
											opacity: activo ? 1 : 0.45,
											child: texto.isEmpty
												? Container(
													width: double.infinity,
													padding: const EdgeInsets.all(12),
													decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd)),
													child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
														Icon(Icons.drag_indicator, size: 18, color: context.textGrey),
														const SizedBox(width: 4),
														Flexible(child: Text('Escribe un texto para arrastrarlo', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: context.textGrey))),
													]),
												)
												: ConstrainedBox(
													constraints: const BoxConstraints(maxWidth: 220, maxHeight: 150),
													child: FittedBox(fit: BoxFit.scaleDown, child: TextoDocumentoVisual(texto: value.text, formato: formato, ancho: medida.width, alto: medida.height)),
												),
										),
									),
								);
							},
						),
						const SizedBox(height: 8),
						TextField(
							controller: controller,
							enabled: habilitado,
							maxLines: 3,
							decoration: const InputDecoration(hintText: 'Escribe un texto...', isDense: true, filled: false, border: OutlineInputBorder()),
							style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
						),
						FormatoTextoPanel(formato: formato, habilitado: habilitado, onChanged: onFormatoCambiado),
					]),
				),
				const SizedBox(height: 12),
				if (textos.isEmpty)
					const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('No hay textos colocados'))),
				for (final t in textos)
					Card(
						elevation: 0, color: context.surfaceGrey,
						child: ListTile(
							onTap: () => onSeleccionar(t),
							title: Text(t.texto, maxLines: 2, overflow: TextOverflow.ellipsis),
							subtitle: Text('Página ${t.pagina}'),
							trailing: IconButton(tooltip: 'Eliminar texto', onPressed: habilitado ? () => onEliminar(t.id) : null, icon: const Icon(Icons.delete_outline)),
						),
					),
				])),
			])),
		);
	}
}
