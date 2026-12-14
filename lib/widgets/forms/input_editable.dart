import 'dart:async';
import 'package:firmador_geresa/services/folder_picker_service.dart';
import 'package:firmador_geresa/services/log_service.dart';
import 'package:firmador_geresa/assets/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class InputEditable extends StatefulWidget {
	final String? label;
	final String initialValue;
	final String? hintText;
	final FutureOr<void> Function(String) onSave;

	final bool isFolderPath;

	// PARÁMETROS PARA VALIDACIÓN
	final int? maxLength;
	final List<TextInputFormatter>? inputFormatters;

	const InputEditable({
		super.key,
		this.label,
		required this.initialValue,
		required this.onSave,
		this.hintText,
		this.isFolderPath = false,
		this.maxLength,
		this.inputFormatters,
	});

	@override
	State<InputEditable> createState() => _InputEditableState();
}

class _InputEditableState extends State<InputEditable> {
	late TextEditingController _controller;
	bool _isEditing = false;
	bool _ocupado = false;

	@override
	void initState() {
		super.initState();
		_controller = TextEditingController(text: widget.initialValue);
	}

	@override
	void didUpdateWidget(covariant InputEditable oldWidget) {
		super.didUpdateWidget(oldWidget);
		if (oldWidget.initialValue != widget.initialValue && !_isEditing) {
			_controller.text = widget.initialValue;
		}
	}

	@override
	void dispose() {
		_controller.dispose();
		super.dispose();
	}

	void _startEditing() {
		setState(() {
			_isEditing = true;
		});
	}

	void _cancelEditing() {
		setState(() {
			_isEditing = false;
			_controller.text = widget.initialValue;
		});
	}

	Future<void> _saveEditing() async {
		if (_ocupado) return;
		setState(() => _ocupado = true);
		try {
			await widget.onSave(_controller.text);
			if (!mounted) return;
			setState(() => _isEditing = false);
		} catch (e, stack) {
			LogService.registrar(LogOrigen.configuracion, e, stack);
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(
				const SnackBar(content: Text('No se pudo guardar la configuración.')),
			);
		} finally {
			if (mounted) setState(() => _ocupado = false);
		}
	}

	Future<void> _seleccionarCarpeta() async {
		if (_ocupado) return;
		setState(() => _ocupado = true);
		try {
			final ruta = await FolderPickerService.seleccionar();
			if (!mounted || !_isEditing || ruta == null) return;
			setState(() => _controller.text = ruta);
		} catch (_) {
			if (mounted) ScaffoldMessenger.of(context).showSnackBar(
				const SnackBar(content: Text('No se pudo abrir el selector de carpetas.')),
			);
		} finally {
			if (mounted) setState(() => _ocupado = false);
		}
	}

	@override
	Widget build(BuildContext context) {
		return Column(
			crossAxisAlignment: CrossAxisAlignment.start,
			children: [

				// LABEL OPCIONAL
				if (widget.label != null && widget.label!.trim().isNotEmpty) ...[
					Text(
						widget.label!,
						style: TextStyle(
							color: context.textDark,
							fontSize: 14,
							fontWeight: FontWeight.w600,
						),
					),
					const SizedBox(height: 8),
				],

				Row(
					children: [
						Expanded(
							child: MouseRegion(
								cursor: _isEditing ? SystemMouseCursors.text : SystemMouseCursors.basic,
								child: TextField(
									controller: _controller,
									readOnly: !_isEditing || _ocupado,
									canRequestFocus: _isEditing,
									showCursor: _isEditing,
									maxLength: widget.maxLength,
									inputFormatters: widget.inputFormatters,
									decoration: InputDecoration(
										hintText: widget.hintText,
										filled: true,
										fillColor: _isEditing ? context.surfaceWhite : context.surfaceGrey,
										contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
										border: OutlineInputBorder(
											borderRadius: BorderRadius.circular(8),
											borderSide: BorderSide(color: context.borderColor),
										),
										enabledBorder: OutlineInputBorder(
											borderRadius: BorderRadius.circular(8),
											borderSide: BorderSide(color: context.borderColor),
										),
										focusedBorder: OutlineInputBorder(
											borderRadius: BorderRadius.circular(8),
											borderSide: BorderSide(color: context.borderColor),
										),
										counterText: '',
									),
									style: TextStyle(
										color: context.textDark,
										fontSize: 14,
									),
								),
							),
						),
						const SizedBox(width: 12),

						if (!_isEditing)
							IconButton(
								onPressed: _startEditing,
								icon: const Icon(Icons.edit_rounded),
								tooltip: 'Editar',
								color: context.primaryPurple,
								style: IconButton.styleFrom(
									backgroundColor: context.primaryPurple.withOpacity(0.1),
									shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
								),
							),

						if (_isEditing) ...[
							if (widget.isFolderPath) ...[
								IconButton(
									onPressed: _ocupado ? null : _seleccionarCarpeta,
									icon: const Icon(Icons.folder_open_rounded),
									tooltip: 'Seleccionar carpeta',
									color: context.textDark,
									style: IconButton.styleFrom(
										backgroundColor: context.surfaceGrey,
										shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
										side: BorderSide(color: context.borderColor),
									),
								),
								const SizedBox(width: 8),
							],

							IconButton(
								onPressed: _ocupado ? null : _cancelEditing,
								icon: const Icon(Icons.close_rounded),
								tooltip: 'Cancelar',
								color: context.errorRed,
								style: IconButton.styleFrom(
									backgroundColor: context.errorRed.withOpacity(0.1),
									shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
								),
							),
							const SizedBox(width: 8),
							IconButton(
								onPressed: _ocupado ? null : _saveEditing,
								icon: const Icon(Icons.check_rounded),
								tooltip: 'Guardar',
								color: context.primaryPurpleLight,
								style: IconButton.styleFrom(
									backgroundColor: context.primaryPurpleLight.withOpacity(0.1),
									shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
								),
							),
						],
					],
				),
			],
		);
	}
}