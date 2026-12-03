import 'package:flutter/material.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import '../../archivos/internal/notas_service.dart';

class NotasFlotante extends StatelessWidget {
	final List<Nota> notas;
	final TextEditingController controller;
	final bool habilitado, puedeArrastrar, cargando;
	final VoidCallback onCerrar;
	final ValueChanged<Nota> onEliminar;
	final ValueChanged<int> onIrPagina;
	const NotasFlotante({super.key, required this.notas, required this.controller, required this.habilitado, required this.puedeArrastrar, required this.cargando, required this.onCerrar, required this.onEliminar, required this.onIrPagina});

	@override
	Widget build(BuildContext context) {
		return Material(
			color: context.surfaceWhite, elevation: 12, shadowColor: Colors.black45,
			borderRadius: BorderRadius.circular(context.radiusLg), clipBehavior: Clip.antiAlias,
			child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
				Row(children: [Icon(Icons.sticky_note_2_outlined, color: context.primaryPurple), const SizedBox(width: 8), const Expanded(child: Text('Notas del documento', style: TextStyle(fontWeight: FontWeight.bold))), IconButton(tooltip: 'Cerrar notas', onPressed: onCerrar, icon: const Icon(Icons.close))]),
				const Divider(),
				Container(decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(context.radiusMd)), child: Column(children: [
				ValueListenableBuilder<TextEditingValue>(valueListenable: controller, builder: (context, value, _) {
					final activo = habilitado && puedeArrastrar && value.text.trim().isNotEmpty;
					return Draggable<Nota>(data: Nota(id: '', texto: value.text.trim(), pagina: 1, x: 0, y: 0), maxSimultaneousDrags: activo ? 1 : 0, dragAnchorStrategy: (_, __, ___) => const Offset(16, 16), feedback: Material(color: Colors.transparent, child: CircleAvatar(radius: 16, backgroundColor: context.primaryPurple, child: const Icon(Icons.question_mark, color: Colors.white))), child: Opacity(opacity: activo ? 1 : 0.45, child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: context.surfaceGrey, borderRadius: BorderRadius.circular(context.radiusMd)), child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.drag_indicator), SizedBox(width: 4), Text('Arrastra la nota al documento')]))));
				}),
				const Divider(height: 1),
				Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: TextField(controller: controller, enabled: habilitado, maxLines: 2, decoration: const InputDecoration(hintText: 'Escribe tu nota aquí...', border: InputBorder.none))),
				])),
				const SizedBox(height: 12),
				Expanded(child: cargando ? const Center(child: CircularProgressIndicator()) : notas.isEmpty ? const Center(child: Text('No hay notas')) : ListView.builder(itemCount: notas.length, itemBuilder: (context, index) {
					final nota = notas[index];
					return Card(elevation: 0, color: context.surfaceGrey, child: ListTile(onTap: () => onIrPagina(nota.pagina), title: Text(nota.texto), subtitle: Text('Página ${nota.pagina}'), trailing: IconButton(tooltip: 'Eliminar nota', onPressed: habilitado ? () => onEliminar(nota) : null, icon: const Icon(Icons.delete_outline))));
				})),
			])),
		);
	}
}
