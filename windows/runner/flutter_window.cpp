#include <winsock2.h>
#include <flutter/flutter_engine.h>
#include <iphlpapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <vector>
#include <string>
#pragma comment(lib, "iphlpapi.lib")

namespace {
HANDLE api_job = nullptr;
void StopApi() {
	if (api_job) {
		CloseHandle(api_job);
		api_job = nullptr;
	}
}
std::wstring Wide(const std::string& s) {
	int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), nullptr, 0);
	if (n <= 0) return {};
	std::wstring out(n, L'\0');
	MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), out.data(), n);
	return out;
}
// 0: libre, 1: nuestro Job, 2: ajeno, -1: error de consulta.
int PortState() {
	DWORD size = 0;
	DWORD rc = GetExtendedTcpTable(nullptr, &size, FALSE, AF_INET, TCP_TABLE_OWNER_PID_LISTENER, 0);
	if (rc != ERROR_INSUFFICIENT_BUFFER) return -1;
	std::vector<unsigned char> buffer(size);
	rc = GetExtendedTcpTable(buffer.data(), &size, FALSE, AF_INET, TCP_TABLE_OWNER_PID_LISTENER, 0);
	if (rc != NO_ERROR) return -1;
	auto table = reinterpret_cast<PMIB_TCPTABLE_OWNER_PID>(buffer.data());
	int state = 0;
	for (DWORD i = 0; i < table->dwNumEntries; ++i) {
		const auto& row = table->table[i];
		if ((row.dwLocalPort & 0xffff) != ((8426 >> 8) | ((8426 & 255) << 8))) continue;
		HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, row.dwOwningPid);
		BOOL member = FALSE;
		if (process && api_job) IsProcessInJob(process, api_job, &member);
		if (process) CloseHandle(process);
		if (!member) return 2;
		state = 1;
	}
	return state;
}
std::string StartApi(const std::wstring& path) {
	if (api_job) return "La API ya fue iniciada por esta instancia.";
	if (PortState() != 0) return "Puerto 8426 ocupado o no verificable. Cierre la API anterior antes de continuar.";
	if (path.empty() || GetFileAttributesW(path.c_str()) == INVALID_FILE_ATTRIBUTES) return "No se encontro FirmadorAPI.exe.";
	HANDLE job = CreateJobObjectW(nullptr, nullptr);
	if (!job) return "CreateJobObject: " + std::to_string(GetLastError());
	JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
	limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
	if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) {
		DWORD error = GetLastError(); CloseHandle(job);
		return "SetInformationJobObject: " + std::to_string(error);
	}
	// Asignacion atomica al Job durante CreateProcess: no hay ventana de fuga.
	SIZE_T bytes = 0;
	InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
	std::vector<unsigned char> storage(bytes);
	auto attrs = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
	if (!bytes || !InitializeProcThreadAttributeList(attrs, 1, 0, &bytes)) {
		DWORD error = GetLastError(); CloseHandle(job);
		return "InitializeProcThreadAttributeList: " + std::to_string(error);
	}
	if (!UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &job, sizeof(job), nullptr, nullptr)) {
		DWORD error = GetLastError(); DeleteProcThreadAttributeList(attrs); CloseHandle(job);
		return "UpdateProcThreadAttribute: " + std::to_string(error);
	}
	STARTUPINFOEXW si{};
	si.StartupInfo.cb = sizeof(si);
	si.lpAttributeList = attrs;
	PROCESS_INFORMATION pi{};
	std::wstring command = L"\"" + path + L"\"";
	std::wstring directory = path.substr(0, path.find_last_of(L"\\/"));
	BOOL created = CreateProcessW(path.c_str(), command.data(), nullptr, nullptr, FALSE,
		EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW, nullptr, directory.c_str(), &si.StartupInfo, &pi);
	DWORD error = GetLastError();
	DeleteProcThreadAttributeList(attrs);
	if (!created) { CloseHandle(job); return "CreateProcess: " + std::to_string(error); }
	CloseHandle(pi.hThread);
	CloseHandle(pi.hProcess);
	api_job = job;
	return {};
}
void RegisterApiChannel(flutter::FlutterEngine* engine) {
	flutter::MethodChannel<flutter::EncodableValue> channel(engine->messenger(), "geresa/signer_lifecycle", &flutter::StandardMethodCodec::GetInstance());
	channel.SetMethodCallHandler([](const auto& call, auto result) {
		if (call.method_name() == "start") {
			const auto* path = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
			if (!path) { result->Error("ARGUMENT", "Ruta requerida"); return; }
			auto error = StartApi(Wide(*path));
			if (!error.empty()) result->Error("START", error); else result->Success();
		} else if (call.method_name() == "state") {
			result->Success(flutter::EncodableValue(PortState()));
		} else if (call.method_name() == "stop") {
			StopApi(); result->Success();
		} else result->NotImplemented();
	});
}
}

#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
		: project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
	if (!Win32Window::OnCreate()) {
		return false;
	}

	RECT frame = GetClientArea();

	// The size here must match the window dimensions to avoid unnecessary surface
	// creation / destruction in the startup path.
	flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
			frame.right - frame.left, frame.bottom - frame.top, project_);
	// Ensure that basic setup of the controller was successful.
	if (!flutter_controller_->engine() || !flutter_controller_->view()) {
		return false;
	}
	RegisterPlugins(flutter_controller_->engine());
	RegisterApiChannel(flutter_controller_->engine());
	SetChildContent(flutter_controller_->view()->GetNativeWindow());

	flutter_controller_->engine()->SetNextFrameCallback([&]() {
		this->Show();
	});

	// Flutter can complete the first frame before the "show window" callback is
	// registered. The following call ensures a frame is pending to ensure the
	// window is shown. It is a no-op if the first frame hasn't completed yet.
	flutter_controller_->ForceRedraw();

	return true;
}

void FlutterWindow::OnDestroy() {
	StopApi();
	if (flutter_controller_) {
		flutter_controller_ = nullptr;
	}

	Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
															WPARAM const wparam,
															LPARAM const lparam) noexcept {
	// Give Flutter, including plugins, an opportunity to handle window messages.
	if (flutter_controller_) {
		std::optional<LRESULT> result =
				flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
																											lparam);
		if (result) {
			return *result;
		}
	}

	switch (message) {
		case WM_FONTCHANGE:
			flutter_controller_->engine()->ReloadSystemFonts();
			break;
	}

	return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
