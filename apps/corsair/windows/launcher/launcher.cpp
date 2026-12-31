// The one file that people get and start: `Corsair.exe`.
//
// It installs the app for this Windows user, without the rights of an
// administrator, and starts it. Afterwards a copy without the app in it, the
// shortcut, starts the newest version that works. The app gets new versions by
// itself (packages/realm_installed_app), each complete in a folder of its own:
//
//   %LOCALAPPDATA%\Realm\corsair-app: this folder has
//     Corsair.exe                 this file, without the app in it
//     server.txt                  the address of the server
//     versions\<number>-<commit>: a folder with
//       corsair.exe, data\, ...   the app. The highest number is the newest
//       started.txt               it has shown its window at least once
//       tries.txt                 how often it was started before that
//
// So nothing that runs is ever replaced, and a version that does not start gives
// way to the one before. What the player has is elsewhere (%APPDATA%).
//
// The file that people get has two more parts behind the program: the app as a
// zip file, and one line of text that the server can add its address to:
//
//   \nREALM-APP:<size of the zip>:<folder of the version>:\nserver=<address>\n
//
// This file reads nothing from the internet and checks no signature: whoever can
// write to these folders can start programs anyway.

#include <windows.h>

#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>

#include <algorithm>
#include <string>
#include <vector>

namespace {

constexpr wchar_t kName[] = L"Corsair";
constexpr wchar_t kProgram[] = L"corsair.exe";
constexpr wchar_t kShortcut[] = L"\\Corsair.lnk";
constexpr wchar_t kUninstallKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\RealmCorsair";
constexpr char kMark[] = "\nREALM-APP:";
constexpr DWORD kFooterSize = 2048;
constexpr int kMostTries = 2;
constexpr DWORD kPatience = 60000;

/// What is behind the program in the file that people get.
struct Package {
  unsigned long long start = 0;
  unsigned long long size = 0;
  std::wstring version;
  std::string server;
};

void Say(const std::wstring& text) {
  ::MessageBoxW(nullptr, text.c_str(), kName, MB_OK | MB_ICONINFORMATION);
}

bool Exists(const std::wstring& path) {
  return ::GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
}

std::wstring OwnPath() {
  std::wstring path(32768, L'\0');
  path.resize(::GetModuleFileNameW(nullptr, path.data(),
                                   static_cast<DWORD>(path.size())));
  return path;
}

std::wstring KnownFolder(REFKNOWNFOLDERID id) {
  PWSTR text = nullptr;
  std::wstring path;
  if (SUCCEEDED(::SHGetKnownFolderPath(id, KF_FLAG_CREATE, nullptr, &text))) {
    path = text;
  }
  ::CoTaskMemFree(text);
  return path;
}

std::wstring Root() {
  const std::wstring local = KnownFolder(FOLDERID_LocalAppData);
  return local.empty() ? local : local + L"\\Realm\\corsair-app";
}

HANDLE OpenToRead(const std::wstring& path) {
  return ::CreateFileW(path.c_str(), GENERIC_READ,
                       FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr,
                       OPEN_EXISTING, 0, nullptr);
}

/// Writes all of `text` at once, or nothing.
bool WriteText(const std::wstring& path, const std::string& text) {
  const std::wstring next = path + L".new";
  const HANDLE file = ::CreateFileW(next.c_str(), GENERIC_WRITE, 0, nullptr,
                                    CREATE_ALWAYS, 0, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const bool done =
      ::WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &written,
                  nullptr) &&
      written == text.size() && ::FlushFileBuffers(file);
  ::CloseHandle(file);
  return done && ::MoveFileExW(next.c_str(), path.c_str(),
                               MOVEFILE_REPLACE_EXISTING |
                                   MOVEFILE_WRITE_THROUGH);
}

/// Copies `size` bytes of `source`, from `start` on, to a new file.
bool CopyPart(const std::wstring& source, unsigned long long start,
              unsigned long long size, const std::wstring& target) {
  const HANDLE from = OpenToRead(source);
  if (from == INVALID_HANDLE_VALUE) return false;
  const HANDLE to = ::CreateFileW(target.c_str(), GENERIC_WRITE, 0, nullptr,
                                  CREATE_ALWAYS, 0, nullptr);
  bool done = to != INVALID_HANDLE_VALUE;
  LARGE_INTEGER place;
  place.QuadPart = static_cast<LONGLONG>(start);
  done = done && ::SetFilePointerEx(from, place, nullptr, FILE_BEGIN);
  std::vector<char> buffer(1 << 20);
  while (done && size > 0) {
    const DWORD wanted = static_cast<DWORD>(
        std::min<unsigned long long>(size, buffer.size()));
    DWORD read = 0;
    DWORD written = 0;
    done = ::ReadFile(from, buffer.data(), wanted, &read, nullptr) &&
           read == wanted &&
           ::WriteFile(to, buffer.data(), read, &written, nullptr) &&
           written == read;
    size -= wanted;
  }
  done = done && ::FlushFileBuffers(to);
  ::CloseHandle(from);
  if (to != INVALID_HANDLE_VALUE) ::CloseHandle(to);
  return done;
}

/// `<number>-<commit>`, with nothing in it that could lead to another folder.
bool IsVersion(const std::wstring& name) {
  const size_t dash = name.find(L'-');
  if (dash == std::wstring::npos || dash == 0 || dash > 18 ||
      dash + 1 == name.size() || name.size() > 80) {
    return false;
  }
  for (size_t i = 0; i < name.size(); i++) {
    const wchar_t sign = name[i];
    const bool is_digit = sign >= L'0' && sign <= L'9';
    if (i != dash && !is_digit &&
        (i < dash || !(sign >= L'a' && sign <= L'z'))) {
      return false;
    }
  }
  return true;
}

unsigned long long NumberOf(const std::wstring& version) {
  return std::wcstoull(version.c_str(), nullptr, 10);
}

/// Reads the end of `path`. Returns whether it has an app in it.
bool ReadPackage(const std::wstring& path, Package* package) {
  const HANDLE file = OpenToRead(path);
  if (file == INVALID_HANDLE_VALUE) return false;
  LARGE_INTEGER size;
  std::string end(kFooterSize, '\0');
  DWORD read = 0;
  LARGE_INTEGER place;
  bool done = ::GetFileSizeEx(file, &size) && size.QuadPart > kFooterSize;
  place.QuadPart = size.QuadPart - kFooterSize;
  done = done && ::SetFilePointerEx(file, place, nullptr, FILE_BEGIN) &&
         ::ReadFile(file, end.data(), kFooterSize, &read, nullptr) &&
         read == kFooterSize;
  ::CloseHandle(file);
  if (!done) return false;

  const size_t mark = end.rfind(kMark);
  if (mark == std::string::npos) return false;
  const size_t length = mark + sizeof(kMark) - 1;
  const size_t colon = end.find(':', length);
  if (colon == std::string::npos) return false;
  const size_t last = end.find(':', colon + 1);
  if (last == std::string::npos) return false;
  package->size = std::strtoull(end.c_str() + length, nullptr, 10);
  const unsigned long long zip_end =
      static_cast<unsigned long long>(place.QuadPart) + mark;
  if (package->size == 0 || package->size > zip_end) return false;
  package->start = zip_end - package->size;
  const std::string version = end.substr(colon + 1, last - colon - 1);
  package->version.assign(version.begin(), version.end());
  if (!IsVersion(package->version)) return false;

  const std::string field = "\nserver=";
  const size_t server = end.find(field, last);
  if (server != std::string::npos) {
    const size_t from = server + field.size();
    const size_t to = end.find_first_of("\r\n", from);
    package->server = end.substr(from, to == std::string::npos ? to : to - from);
  }
  return true;
}

/// Runs a program without a window, and waits for it.
bool Run(std::wstring command, const std::wstring& folder) {
  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process;
  if (!::CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW, nullptr, folder.c_str(), &startup,
                        &process)) {
    return false;
  }
  // So that the window that says what happens is drawn meanwhile.
  while (::MsgWaitForMultipleObjects(1, &process.hProcess, FALSE, INFINITE,
                                     QS_ALLINPUT) == WAIT_OBJECT_0 + 1) {
    MSG message;
    while (::PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
      ::DispatchMessageW(&message);
    }
  }
  DWORD code = 1;
  ::GetExitCodeProcess(process.hProcess, &code);
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return code == 0;
}

/// Deletes a folder in `root` with everything in it. Links are only unlinked.
void DeleteFolder(const std::wstring& path) {
  WIN32_FIND_DATAW found;
  const HANDLE search = ::FindFirstFileW((path + L"\\*").c_str(), &found);
  if (search != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring name = found.cFileName;
      if (name == L"." || name == L"..") continue;
      const std::wstring child = path + L"\\" + name;
      if (!(found.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
        ::DeleteFileW(child.c_str());
      } else if (found.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
        ::RemoveDirectoryW(child.c_str());
      } else {
        DeleteFolder(child);
      }
    } while (::FindNextFileW(search, &found));
    ::FindClose(search);
  }
  ::RemoveDirectoryW(path.c_str());
}

/// Gives a folder that is complete its place. Scanners for viruses open new
/// files, and then Windows refuses for a moment.
bool MoveFolder(const std::wstring& from, const std::wstring& to) {
  for (int tries = 0; tries < 10; tries++) {
    if (::MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_WRITE_THROUGH)) {
      return true;
    }
    if (Exists(to)) return false;
    ::Sleep(500);
  }
  return false;
}

HWND ShowProgress() {
  const int width = 360;
  const int height = 110;
  const HWND window = ::CreateWindowExW(
      WS_EX_TOPMOST, L"STATIC", L"\n\nCorsair is being installed.",
      WS_POPUP | WS_BORDER | SS_CENTER,
      (::GetSystemMetrics(SM_CXSCREEN) - width) / 2,
      (::GetSystemMetrics(SM_CYSCREEN) - height) / 2, width, height, nullptr,
      nullptr, nullptr, nullptr);
  if (window) {
    ::SendMessageW(window, WM_SETFONT,
                   reinterpret_cast<WPARAM>(::GetStockObject(DEFAULT_GUI_FONT)),
                   TRUE);
    ::ShowWindow(window, SW_SHOW);
    ::UpdateWindow(window);
  }
  return window;
}

void MakeShortcut(const std::wstring& target, const std::wstring& path) {
  IShellLinkW* link = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IShellLinkW,
                                reinterpret_cast<void**>(&link)))) {
    return;
  }
  link->SetPath(target.c_str());
  link->SetDescription(kName);
  IPersistFile* file = nullptr;
  if (SUCCEEDED(link->QueryInterface(IID_IPersistFile,
                                     reinterpret_cast<void**>(&file)))) {
    file->Save(path.c_str(), TRUE);
    file->Release();
  }
  link->Release();
}

void SetUninstallText(HKEY key, const wchar_t* name, const std::wstring& text) {
  ::RegSetValueExW(key, name, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(text.c_str()),
                   static_cast<DWORD>((text.size() + 1) * sizeof(wchar_t)));
}

/// Lists the app among those that Windows can remove.
void Register(const std::wstring& launcher) {
  HKEY key;
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, kUninstallKey, 0, nullptr, 0,
                        KEY_WRITE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return;
  }
  SetUninstallText(key, L"DisplayName", kName);
  SetUninstallText(key, L"DisplayIcon", launcher);
  SetUninstallText(key, L"UninstallString",
                   L"\"" + launcher + L"\" --uninstall");
  const DWORD yes = 1;
  for (const wchar_t* name : {L"NoModify", L"NoRepair"}) {
    ::RegSetValueExW(key, name, 0, REG_DWORD,
                     reinterpret_cast<const BYTE*>(&yes), sizeof(yes));
  }
  ::RegCloseKey(key);
}

/// All versions in `root`, the newest first.
std::vector<std::wstring> Versions(const std::wstring& root) {
  std::vector<std::wstring> versions;
  WIN32_FIND_DATAW found;
  const HANDLE search =
      ::FindFirstFileW((root + L"\\versions\\*").c_str(), &found);
  if (search == INVALID_HANDLE_VALUE) return versions;
  do {
    const std::wstring name = found.cFileName;
    if (IsVersion(name) &&
        Exists(root + L"\\versions\\" + name + L"\\" + kProgram)) {
      versions.push_back(name);
    }
  } while (::FindNextFileW(search, &found));
  ::FindClose(search);
  std::sort(versions.begin(), versions.end(),
            [](const std::wstring& a, const std::wstring& b) {
              return NumberOf(a) > NumberOf(b);
            });
  return versions;
}
/// Puts the app in `package`, which is a part of `source`, into `root`.
bool Install(const std::wstring& source, const Package& package,
             const std::wstring& root) {
  ::SHCreateDirectoryExW(nullptr, (root + L"\\versions").c_str(), nullptr);
  const std::wstring version = root + L"\\versions\\" + package.version;
  // Some people always start the file that they once got.
  bool has_newer = false;
  for (const std::wstring& name : Versions(root)) {
    has_newer = has_newer ||
                (NumberOf(name) > NumberOf(package.version) &&
                 Exists(root + L"\\versions\\" + name + L"\\started.txt"));
  }
  // The same version again, too: something can have damaged it.
  if (!has_newer) {
    const HWND window = ShowProgress();
    const std::wstring work =
        root + L"\\installing-" + std::to_wstring(::GetCurrentProcessId());
    DeleteFolder(work);
    wchar_t system[MAX_PATH];
    ::GetSystemDirectoryW(system, MAX_PATH);
    // Windows has had it since 2018. It reads zip files, too.
    bool done =
        ::SHCreateDirectoryExW(nullptr, (work + L"\\app").c_str(), nullptr) ==
            ERROR_SUCCESS &&
        CopyPart(source, package.start, package.size, work + L"\\app.zip") &&
        Run(L"\"" + std::wstring(system) + L"\\tar.exe\" -xf app.zip -C app",
            work) &&
        Exists(work + L"\\app\\" + kProgram);
    if (done) {
      // Windows refuses to move the one that is there while it runs. Then it
      // stays, as it does if another copy of this file was faster.
      const std::wstring old = work + L"\\old";
      ::MoveFileExW(version.c_str(), old.c_str(), 0);
      if (!MoveFolder(work + L"\\app", version) && !Exists(version)) {
        ::MoveFileExW(old.c_str(), version.c_str(), 0);
      }
      done = Exists(version + L"\\" + kProgram);
    }
    DeleteFolder(work);
    if (window) ::DestroyWindow(window);
    if (!done) return false;
  }
  // Somebody who starts the file again wants to have it work again.
  ::DeleteFileW((version + L"\\tries.txt").c_str());

  const std::wstring launcher = root + L"\\Corsair.exe";
  const std::wstring next = launcher + L".new";
  if (!CopyPart(source, 0, package.start, next)) return false;
  if (!::MoveFileExW(next.c_str(), launcher.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    // The old one runs. It does the same.
    ::DeleteFileW(next.c_str());
    if (!Exists(launcher)) return false;
  }
  if (!package.server.empty() &&
      !WriteText(root + L"\\server.txt", package.server)) {
    return false;
  }
  MakeShortcut(launcher, KnownFolder(FOLDERID_Desktop) + kShortcut);
  MakeShortcut(launcher, KnownFolder(FOLDERID_Programs) + kShortcut);
  Register(launcher);
  return true;
}

int TriesOf(const std::wstring& folder) {
  const HANDLE file = OpenToRead(folder + L"\\tries.txt");
  if (file == INVALID_HANDLE_VALUE) return 0;
  char text[16] = {};
  DWORD read = 0;
  ::ReadFile(file, text, sizeof(text) - 1, &read, nullptr);
  ::CloseHandle(file);
  return std::atoi(text);
}

/// Starts the version in `folder`. Returns `false` if it ended before it showed
/// anything for the first time.
bool StartVersion(const std::wstring& folder) {
  const std::wstring started = folder + L"\\started.txt";
  const bool is_known = Exists(started);
  if (!is_known) {
    WriteText(folder + L"\\tries.txt", std::to_string(TriesOf(folder) + 1));
  }
  std::wstring command = L"\"" + folder + L"\\" + kProgram + L"\"";
  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process;
  if (!::CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE, 0,
                        nullptr, folder.c_str(), &startup, &process)) {
    return false;
  }
  ::CloseHandle(process.hThread);
  ::AllowSetForegroundWindow(process.dwProcessId);
  bool runs = true;
  for (DWORD waited = 0; !is_known && waited < kPatience; waited += 100) {
    const bool has_ended =
        ::WaitForSingleObject(process.hProcess, 100) == WAIT_OBJECT_0;
    if (Exists(started)) break;
    if (has_ended) {
      runs = false;
      break;
    }
  }
  ::CloseHandle(process.hProcess);
  return runs;
}

bool StartNewest(const std::wstring& root) {
  const std::vector<std::wstring> versions = Versions(root);
  for (const std::wstring& version : versions) {
    const std::wstring folder = root + L"\\versions\\" + version;
    if ((Exists(folder + L"\\started.txt") || TriesOf(folder) < kMostTries) &&
        StartVersion(folder)) {
      return true;
    }
  }
  return false;
}

int Uninstall(const std::wstring& root) {
  if (::MessageBoxW(nullptr,
                    L"Remove Corsair from this computer?\n\nYour decks and "
                    L"progress on it stay.",
                    kName, MB_YESNO | MB_ICONQUESTION) != IDYES) {
    return EXIT_SUCCESS;
  }
  // All or nothing: Windows refuses while a version runs.
  const std::wstring versions = root + L"\\versions";
  const std::wstring removed =
      root + L"\\removing-" + std::to_wstring(::GetCurrentProcessId());
  if (Exists(versions) && !MoveFolder(versions, removed)) {
    Say(L"Corsair is still open. Close it and try again.");
    return EXIT_FAILURE;
  }
  DeleteFolder(removed);
  ::DeleteFileW((KnownFolder(FOLDERID_Desktop) + kShortcut).c_str());
  ::DeleteFileW((KnownFolder(FOLDERID_Programs) + kShortcut).c_str());
  ::RegDeleteTreeW(HKEY_CURRENT_USER, kUninstallKey);
  // The rest once this program, which is one of the files, has ended.
  wchar_t system[MAX_PATH];
  ::GetSystemDirectoryW(system, MAX_PATH);
  std::wstring command = L"\"" + std::wstring(system) +
                         L"\\cmd.exe\" /d /c ping -n 3 127.0.0.1 >nul & rd /s "
                         L"/q \"" +
                         root + L"\"";
  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process;
  if (::CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE,
                       CREATE_NO_WINDOW, nullptr, system, &startup, &process)) {
    ::CloseHandle(process.hThread);
    ::CloseHandle(process.hProcess);
  }
  return EXIT_SUCCESS;
}

/// Waits until the app that asked for a new start has ended.
void WaitFor(const wchar_t* process_id) {
  const HANDLE process = ::OpenProcess(
      SYNCHRONIZE, FALSE, static_cast<DWORD>(std::wcstoul(process_id, nullptr, 10)));
  if (!process) return;
  ::WaitForSingleObject(process, 30000);
  ::CloseHandle(process);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ wchar_t*,
                      _In_ int) {
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const std::wstring root = Root();
  if (root.empty()) {
    Say(L"Windows does not say where programs of this user belong.");
    return EXIT_FAILURE;
  }
  int count = 0;
  wchar_t** arguments = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  if (count == 2 && std::wstring(arguments[1]) == L"--uninstall") {
    return Uninstall(root);
  }
  if (count == 3 && std::wstring(arguments[1]) == L"--wait") {
    WaitFor(arguments[2]);
  }
  const std::wstring own = OwnPath();
  Package package;
  if (ReadPackage(own, &package) && !Install(own, package, root)) {
    Say(L"Corsair could not be installed. Is there enough room on the disk? "
        L"Otherwise, download the file again.");
    return EXIT_FAILURE;
  }
  if (!StartNewest(root)) {
    Say(L"Corsair does not start. Download it again from the server, and open "
        L"that file.");
    return EXIT_FAILURE;
  }
  return EXIT_SUCCESS;
}
