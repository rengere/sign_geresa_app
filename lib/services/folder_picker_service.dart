import 'package:file_selector/file_selector.dart';
import 'package:firmador_geresa/services/log_service.dart';

class FolderPickerService {
	FolderPickerService._();
	static bool _abierto = false;

	static Future<String?> seleccionar() async {
		if (_abierto) return null;
		_abierto = true;
		try {
			return await getDirectoryPath();
		} catch (e, stack) {
			LogService.registrar(LogOrigen.selectorCarpetas, e, stack);
			rethrow;
		} finally {
			_abierto = false;
		}
	}
}
