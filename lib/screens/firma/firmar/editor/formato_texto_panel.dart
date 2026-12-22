import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'texto_documento_visual.dart';

class FormatoTextoPanel extends StatelessWidget {
	final FormatoTextoDocumento formato;
	final bool habilitado;
	final ValueChanged<FormatoTextoDocumento> onChanged;
	const FormatoTextoPanel({super.key, required this.formato, required this.habilitado, required this.onChanged});

	@override
	Widget build(BuildContext context) {
		return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
			const SizedBox(height: 8),
			Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
				Expanded(child: DropdownButtonFormField<String>(
					value: formato.familia,
					isExpanded: true,
					decoration: const InputDecoration(labelText: 'Fuente', isDense: true),
					items: const ['Arial Narrow', 'Arial', 'Calibri', 'Times New Roman', 'Verdana', 'Tahoma', 'Courier New', 'Segoe UI'].map((f) => DropdownMenuItem(value: f, child: Text(f, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)))).toList(),
					onChanged: habilitado ? (v) { if (v != null) onChanged(formato.cambiar(familia: v)); } : null,
				)),
				const SizedBox(width: 8),
				SizedBox(width: 60, child: TextFormField(
					initialValue: formato.fuente.toStringAsFixed(0),
					enabled: habilitado,
					keyboardType: TextInputType.number,
					inputFormatters: [FilteringTextInputFormatter.digitsOnly],
					textAlign: TextAlign.center,
					style: const TextStyle(fontSize: 12),
					decoration: const InputDecoration(
						labelText: 'pt',
						floatingLabelAlignment: FloatingLabelAlignment.center,
						isDense: true,
						contentPadding: EdgeInsets.symmetric(horizontal: 2, vertical: 8),
						border: InputBorder.none,
						enabledBorder: InputBorder.none,
						focusedBorder: InputBorder.none,
						disabledBorder: InputBorder.none,
					),
					onChanged: (v) { final n = double.tryParse(v); if (n != null && n >= 1 && n <= 300) onChanged(formato.cambiar(fuente: n)); },
				)),
			]),
			Row(children: [
				for (final a in [TextAlign.left, TextAlign.center, TextAlign.right])
					Expanded(child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minHeight: 36), visualDensity: VisualDensity.compact, iconSize: 20, tooltip: a == TextAlign.left ? 'Izquierda' : a == TextAlign.center ? 'Centro' : 'Derecha', icon: Icon(a == TextAlign.left ? Icons.format_align_left : a == TextAlign.center ? Icons.format_align_center : Icons.format_align_right, color: formato.alineacion == a ? Theme.of(context).colorScheme.primary : null), onPressed: habilitado ? () => onChanged(formato.cambiar(alineacion: a)) : null)),
				Expanded(child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minHeight: 36), visualDensity: VisualDensity.compact, iconSize: 20, tooltip: 'Negrita', isSelected: formato.negrita, icon: const Icon(Icons.format_bold), selectedIcon: Icon(Icons.format_bold, color: Theme.of(context).colorScheme.primary), onPressed: habilitado ? () => onChanged(formato.cambiar(negrita: !formato.negrita)) : null)),
				Expanded(child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minHeight: 36), visualDensity: VisualDensity.compact, iconSize: 20, tooltip: 'Cursiva', isSelected: formato.cursiva, icon: const Icon(Icons.format_italic), selectedIcon: Icon(Icons.format_italic, color: Theme.of(context).colorScheme.primary), onPressed: habilitado ? () => onChanged(formato.cambiar(cursiva: !formato.cursiva)) : null)),
			]),
			Text('Opacidad: ${(formato.opacidad * 100).round()}%'),
			Slider(value: formato.opacidad, divisions: 100, onChanged: habilitado ? (v) => onChanged(formato.cambiar(opacidad: v)) : null),
		]);
	}
}
