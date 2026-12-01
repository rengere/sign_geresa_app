#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include "flutter_window.h"
#include "utils.h"

namespace {
constexpr wchar_t kMutex[] = L"Local\\GERESA.Cusco.Firmador.SingleInstance.v1";
constexpr wchar_t kWindowProperty[] = L"GERESA.Cusco.Firmador.Window.v1";
BOOL CALLBACK FindExisting(HWND hwnd, LPARAM param) {
	if (GetPropW(hwnd, kWindowProperty)) {
		*reinterpret_cast<HWND*>(param) = hwnd;
		return FALSE;
	}
	return TRUE;
}
void ActivateExisting() {
	for (int i = 0; i < 100; ++i) {
		HWND hwnd = nullptr;
		EnumWindows(FindExisting, reinterpret_cast<LPARAM>(&hwnd));
		if (hwnd && IsWindowVisible(hwnd)) {
			if (IsIconic(hwnd)) ShowWindowAsync(hwnd, SW_RESTORE);
			if (!SetForegroundWindow(hwnd)) {
				FLASHWINFO flash{sizeof(FLASHWINFO), hwnd, FLASHW_TRAY, 3, 0};
				FlashWindowEx(&flash);
			}
			return;
		}
		Sleep(100);
	}
}
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
	_In_ wchar_t* command_line, _In_ int show_command) {
	HANDLE mutex = CreateMutexW(nullptr, FALSE, kMutex);
	DWORD mutex_error = GetLastError();
	if (!mutex) return EXIT_FAILURE;
	if (mutex_error == ERROR_ALREADY_EXISTS) {
		CloseHandle(mutex);
		ActivateExisting();
		return EXIT_SUCCESS;
	}
	if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
		CreateAndAttachConsole();
	}
	HRESULT com = ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
	int result = EXIT_FAILURE;
	{
		flutter::DartProject project(L"data");
		project.set_dart_entrypoint_arguments(GetCommandLineArguments());
		FlutterWindow window(project);
		Win32Window::Point origin(10, 10);
		Win32Window::Size size(1280, 720);
		if (window.Create(L"firmador_geresa", origin, size)) {
			SetPropW(window.GetHandle(), kWindowProperty, reinterpret_cast<HANDLE>(1));
			window.SetQuitOnClose(true);
			MSG msg{};
			BOOL status;
			while ((status = GetMessage(&msg, nullptr, 0, 0)) > 0) {
				TranslateMessage(&msg);
				DispatchMessage(&msg);
			}
			result = status == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
		}
	}
	if (SUCCEEDED(com)) CoUninitialize();
	CloseHandle(mutex);
	return result;
}
