#include "single_instance.h"

#include <shellapi.h>

#include <iterator>

#include "utils.h"

namespace {

HWND FindPrimaryWindow() {
  HWND found = nullptr;
  ::EnumWindows(
      [](HWND hwnd, LPARAM param) -> BOOL {
        if (::GetPropW(hwnd, kSingleInstanceProp) != nullptr) {
          *reinterpret_cast<HWND*>(param) = hwnd;
          return FALSE;
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&found));
  return found;
}

// Command-line arguments after the program name, as absolute paths in UTF-8
// (the second process may run in another folder than the first).
std::string AbsoluteArguments() {
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) return {};
  std::string joined;
  for (int i = 1; i < argc; i++) {
    if (argv[i][0] == L'-') continue;
    wchar_t full[MAX_PATH * 4];
    DWORD n = ::GetFullPathNameW(argv[i], static_cast<DWORD>(std::size(full)),
                                 full, nullptr);
    std::string path = Utf8FromUtf16(n > 0 && n < std::size(full) ? full : argv[i]);
    if (path.empty()) continue;
    if (!joined.empty()) joined.push_back('\n');
    joined += path;
  }
  ::LocalFree(argv);
  return joined;
}

}  // namespace

SingleInstance::SingleInstance() {
  mutex_ = ::CreateMutexW(nullptr, FALSE, L"Local\\" SINGLE_INSTANCE_NAME);
  primary_ = !(mutex_ != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS);
}

SingleInstance::~SingleInstance() {
  if (mutex_ != nullptr) ::CloseHandle(mutex_);
}

bool SingleInstance::ForwardToPrimary() const {
  // The first process may still be starting: its window appears shortly.
  HWND primary = nullptr;
  for (int i = 0; i < 50 && primary == nullptr; i++) {
    primary = FindPrimaryWindow();
    if (primary == nullptr) ::Sleep(100);
  }
  if (primary == nullptr) return false;

  std::string payload = AbsoluteArguments();
  COPYDATASTRUCT data{};
  data.dwData = kOpenPathsTag;
  data.cbData = static_cast<DWORD>(payload.size());
  data.lpData = payload.empty() ? nullptr : payload.data();
  ::SendMessageTimeoutW(primary, WM_COPYDATA, 0,
                        reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                        5000, nullptr);

  // This process was just started by the user, so it may hand the foreground
  // to the primary window.
  if (::IsIconic(primary)) ::ShowWindow(primary, SW_RESTORE);
  ::SetForegroundWindow(primary);
  return true;
}

std::vector<std::string> ParseOpenPaths(const COPYDATASTRUCT* data) {
  std::vector<std::string> paths;
  if (data == nullptr || data->dwData != kOpenPathsTag || data->cbData == 0 ||
      data->lpData == nullptr) {
    return paths;
  }
  std::string all(static_cast<const char*>(data->lpData), data->cbData);
  size_t start = 0;
  while (start <= all.size()) {
    size_t end = all.find('\n', start);
    if (end == std::string::npos) end = all.size();
    if (end > start) paths.push_back(all.substr(start, end - start));
    start = end + 1;
  }
  return paths;
}
