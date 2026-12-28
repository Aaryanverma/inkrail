// The preview owns a single STA window. WebView2 and Rust use the same
// authenticated editor protocol as the existing Windows and Linux hosts.
#define NOMINMAX
#include <windows.h>
#include <shobjidl.h>
#include <shellapi.h>
#include <wrl.h>
#include <WebView2.h>

#include <algorithm>
#include <deque>
#include <filesystem>
#include <iterator>
#include <memory>
#include <string>
#include <string_view>

#include "../../native/inkrail_core.h"

#ifdef __MINGW32__
#include "mingw-callback.h"
#else
using Microsoft::WRL::Callback;
#endif
using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;
using CoreString = std::unique_ptr<char, decltype(&inkrail_string_free)>;

namespace {
constexpr wchar_t title[] = L"Inkrail";
constexpr wchar_t desk[] = L"https://inkrail.invalid/index.html";
constexpr UINT processRequests = WM_APP + 1, fatalError = WM_APP + 2;
constexpr UINT_PTR saveTimeout = 1;

std::string utf8(const wchar_t* text) {
    if (!text) return {};
    int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text, -1, nullptr, 0, nullptr, nullptr);
    if (!size) return {};
    std::string result(size, '\0');
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text, -1, result.data(), size, nullptr, nullptr);
    result.pop_back();
    return result;
}

std::wstring wide(const char* text) {
    if (!text) return {};
    int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, nullptr, 0);
    if (!size) return {};
    std::wstring result(size, L'\0');
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, result.data(), size);
    result.pop_back();
    return result;
}

// The only paths accepted for import/export come from the OS picker.
std::string choose(HWND owner, int kind, const char* suggestion) {
    COMDLG_FILTERSPEC filters[] = {
        {L"Text and Markdown files", L"*.txt;*.md;*.markdown;*.mdown;*.mkd"},
        {L"All files", L"*.*"}
    };
    const wchar_t* extension = nullptr;
    switch (kind) {
    case 0: break;
    case 1: filters[0] = {L"Text file", L"*.txt"}; extension = L"txt"; break;
    case 2: filters[0] = {L"Markdown file", L"*.md"}; extension = L"md"; break;
    case 3: filters[0] = {L"Interactive letter", L"*.html"}; extension = L"html"; break;
    case 4: case 7: filters[0] = {L"PDF document", L"*.pdf"}; extension = L"pdf"; break;
    case 6: filters[0] = {L"Rich Text Format", L"*.rtf"}; extension = L"rtf"; break;
    default: return {};
    }
    ComPtr<IFileDialog> dialog;
    if (FAILED(CoCreateInstance(extension ? CLSID_FileSaveDialog : CLSID_FileOpenDialog,
                                nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) return {};
    FILEOPENDIALOGOPTIONS options;
    if (FAILED(dialog->GetOptions(&options)) ||
        FAILED(dialog->SetOptions(options | FOS_NOCHANGEDIR | FOS_FORCEFILESYSTEM |
                                  (extension ? FOS_OVERWRITEPROMPT : FOS_FILEMUSTEXIST))) ||
        FAILED(dialog->SetTitle(extension ? L"Keep a copy of your letter" : L"Import a letter")) ||
        FAILED(dialog->SetFileTypes(extension ? 1 : 2, filters))) return {};
    if (extension && (FAILED(dialog->SetDefaultExtension(extension)) ||
                      FAILED(dialog->SetFileName(wide(suggestion).c_str())))) return {};
    ComPtr<IShellItem> item;
    LPWSTR path = nullptr;
    if (FAILED(dialog->Show(owner)) || FAILED(dialog->GetResult(&item)) ||
        FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) return {};
    auto result = utf8(path);
    CoTaskMemFree(path);
    return result;
}

// Keep editing commands, without exposing browser navigation, downloads or printing.
HRESULT contextMenu(ICoreWebView2*, ICoreWebView2ContextMenuRequestedEventArgs* args) {
    constexpr std::wstring_view commands[] = {
        L"undo", L"redo", L"cut", L"copy", L"paste", L"pasteAndMatchStyle", L"selectAll", L"delete"
    };
    ComPtr<ICoreWebView2ContextMenuItemCollection> items;
    UINT32 count = 0;
    if (FAILED(args->get_MenuItems(&items)) || FAILED(items->get_Count(&count))) return args->put_Handled(TRUE);
    while (count) {
        ComPtr<ICoreWebView2ContextMenuItem> item;
        LPWSTR name = nullptr;
        if (FAILED(items->GetValueAtIndex(--count, &item)) || FAILED(item->get_Name(&name)))
            return args->put_Handled(TRUE);
        bool keep = name && std::find(std::begin(commands), std::end(commands), name) != std::end(commands);
        CoTaskMemFree(name);
        if (!keep && FAILED(items->RemoveValueAtIndex(count))) return args->put_Handled(TRUE);
    }
    return args->put_Handled(FAILED(items->get_Count(&count)) || count == 0);
}

struct Desk {
    HWND window = nullptr;
    fs::path root, profile;
    HANDLE lock = INVALID_HANDLE_VALUE;
    std::unique_ptr<InkrailCore, decltype(&inkrail_core_free)> core{nullptr, inkrail_core_free};
    std::wstring address;
    ComPtr<ICoreWebView2Environment6> environment;
    ComPtr<ICoreWebView2Controller4> controller;
    ComPtr<ICoreWebView2_11> browser;
    std::deque<std::string> requests;
    bool dispatching = false, started = false, ready = false, closing = false;
    bool printing = false, closeAfterPdf = false;
    bool smoke = false;
    unsigned smokePrints = 0;
    const wchar_t* failure = nullptr;
    int exitCode = 0;

    ~Desk() {
        core.reset();
        if (lock != INVALID_HANDLE_VALUE) CloseHandle(lock);
    }

    void fail(const wchar_t* message) {
        // Modal UI must never run from inside a WebView2 event callback.
        if (failure) return;
        failure = message;
        exitCode = 1;
        PostMessageW(window, fatalError, 0, 0);
    }

    bool trusted(LPCWSTR url) const {
        // The message source may omit the fragment. Rust also verifies the token.
        return url && (url == address || std::wstring_view(url) == desk);
    }

    HRESULT receive(ICoreWebView2WebMessageReceivedEventArgs* args) {
        LPWSTR source = nullptr;
        if (FAILED(args->get_Source(&source))) return S_OK;
        bool allowed = trusted(source);
        CoTaskMemFree(source);
        LPWSTR packet = nullptr;
        if (allowed && SUCCEEDED(args->TryGetWebMessageAsString(&packet))) {
            // The editor can accept input during the welcome letter's first
            // save, before it has sent windowReady.
            started = true;
            requests.push_back(utf8(packet));
            CoTaskMemFree(packet);
            PostMessageW(window, processRequests, 0, 0);
        }
        return S_OK;
    }

    void resize() {
        RECT bounds{};
        if (controller && GetClientRect(window, &bounds)) controller->put_Bounds(bounds);
    }

    HRESULT attach(ICoreWebView2Controller* value) {
        ComPtr<ICoreWebView2> view;
        ComPtr<ICoreWebView2Settings> settings;
        ComPtr<ICoreWebView2Settings4> options;
        EventRegistrationToken event{};
        // Fail closed if a required browser restriction isn't available.
#define CHECK_HR(call) do { HRESULT result = (call); if (FAILED(result)) return result; } while (false)
        CHECK_HR(value->QueryInterface(IID_PPV_ARGS(&controller)));
        CHECK_HR(controller->put_AllowExternalDrop(FALSE));
        CHECK_HR(controller->get_CoreWebView2(&view));
        CHECK_HR(view.As(&browser));
        CHECK_HR(browser->get_Settings(&settings));
        CHECK_HR(settings.As(&options));
        CHECK_HR(options->put_AreDevToolsEnabled(FALSE));
        CHECK_HR(options->put_AreBrowserAcceleratorKeysEnabled(FALSE));
        CHECK_HR(options->put_IsStatusBarEnabled(FALSE));
        CHECK_HR(options->put_IsZoomControlEnabled(FALSE));
        CHECK_HR(options->put_IsGeneralAutofillEnabled(FALSE));
        CHECK_HR(options->put_IsPasswordAutosaveEnabled(FALSE));
        CHECK_HR(options->put_AreHostObjectsAllowed(FALSE));
        CHECK_HR(browser->SetVirtualHostNameToFolderMapping(L"inkrail.invalid", (root / L"ui").c_str(),
                                                           COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY));
        CHECK_HR(browser->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
            [this](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) {
                LPWSTR uri = nullptr;
                bool allow = SUCCEEDED(args->get_Uri(&uri)) && trusted(uri);
                CoTaskMemFree(uri);
                return args->put_Cancel(!allow);
            }).Get(), &event));
        CHECK_HR(browser->add_FrameNavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
            [](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) {
                return args->put_Cancel(TRUE);
            }).Get(), &event));
        CHECK_HR(browser->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>(
            [](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* args) {
                return args->put_Handled(TRUE);
            }).Get(), &event));
        CHECK_HR(browser->add_DownloadStarting(Callback<ICoreWebView2DownloadStartingEventHandler>(
            [](ICoreWebView2*, ICoreWebView2DownloadStartingEventArgs* args) {
                return args->put_Cancel(TRUE);
            }).Get(), &event));
        CHECK_HR(browser->add_PermissionRequested(Callback<ICoreWebView2PermissionRequestedEventHandler>(
            [](ICoreWebView2*, ICoreWebView2PermissionRequestedEventArgs* args) {
                return args->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);
            }).Get(), &event));
        CHECK_HR(browser->add_ContextMenuRequested(Callback<ICoreWebView2ContextMenuRequestedEventHandler>(
            [](ICoreWebView2* sender, ICoreWebView2ContextMenuRequestedEventArgs* args) {
                return contextMenu(sender, args);
            }).Get(), &event));
        CHECK_HR(browser->add_ProcessFailed(Callback<ICoreWebView2ProcessFailedEventHandler>(
            [this](ICoreWebView2*, ICoreWebView2ProcessFailedEventArgs* args) -> HRESULT {
                COREWEBVIEW2_PROCESS_FAILED_KIND kind{};
                if (FAILED(args->get_ProcessFailedKind(&kind)) ||
                    kind == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED ||
                    kind == COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED)
                    fail(L"The writing window stopped unexpectedly. Reopen Inkrail to return to your last saved letter.");
                return S_OK;
            }).Get(), &event));
        CHECK_HR(browser->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>(
            [this](ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* args) {
                return receive(args);
            }).Get(), &event));
        resize();
        CHECK_HR(controller->put_IsVisible(TRUE));
        return browser->Navigate(address.c_str());
    }

    void start() {
        wchar_t exe[32768];
        DWORD length = GetModuleFileNameW(nullptr, exe, ARRAYSIZE(exe));
        if (!length || length >= ARRAYSIZE(exe)) return fail(L"Could not find the Inkrail executable.");
        root = fs::path(exe).parent_path();
        profile = root / L"preview-profile";
        std::error_code error;
        if (!fs::is_regular_file(root / L"ui" / L"index.html", error))
            return fail(L"Keep Inkrail.exe and its ui folder together.");
        bool created = fs::create_directory(profile, error);
        if (error || (GetFileAttributesW(profile.c_str()) & FILE_ATTRIBUTE_REPARSE_POINT) || (smoke && !created))
            return fail(L"Inkrail needs a writable, separate preview-profile folder beside the executable.");
        lock = CreateFileW((profile / L".desk.lock").c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr,
                           OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
        if (lock == INVALID_HANDLE_VALUE)
            return fail(L"Could not lock the preview profile. Check whether Inkrail is already open.");
        core.reset(inkrail_core_new(utf8(profile.c_str()).c_str()));
        if (!core || !inkrail_core_token(core.get())) return fail(L"Could not start the Inkrail preview.");
        address = std::wstring(desk) + L"#" + wide(inkrail_core_token(core.get()));
        auto setup = Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [this](HRESULT status, ICoreWebView2Environment* env) -> HRESULT {
                if (!window) return S_OK;
                auto opened = Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                    [this](HRESULT result, ICoreWebView2Controller* value) -> HRESULT {
                        if (window && (FAILED(result) || !value || FAILED(attach(value))))
                            fail(L"Could not open the editor. Check your Microsoft Edge WebView2 Evergreen Runtime.");
                        return S_OK;
                    });
                if (FAILED(status) || !env || FAILED(env->QueryInterface(IID_PPV_ARGS(&environment))) ||
                    FAILED(env->CreateCoreWebView2Controller(window, opened.Get())))
                    fail(L"Could not create the WebView2 writing window.");
                return S_OK;
            });
        if (FAILED(CreateCoreWebView2EnvironmentWithOptions(nullptr, (profile / L"WebView2").c_str(),
                                                           nullptr, setup.Get())))
            fail(L"Install Microsoft Edge WebView2 Evergreen Runtime, then open Inkrail again.");
    }

    void reply(char* script) {
        CoreString owned(script, inkrail_string_free);
        if (owned && window && FAILED(browser->ExecuteScript(wide(owned.get()).c_str(), nullptr)))
            fail(L"The editor could not receive a reply. Reopen Inkrail to return to your last saved letter.");
    }

    HRESULT printPdf() {
        char* raw = nullptr;
        double width = 0, height = 0;
        if (!inkrail_core_print_job(core.get(), &raw, &width, &height)) return E_FAIL;
        CoreString path(raw, inkrail_string_free);
        ComPtr<ICoreWebView2PrintSettings> settings;
        CHECK_HR(environment->CreatePrintSettings(&settings));
        // The editor measures sheets in CSS pixels. WebView2 takes inches.
        CHECK_HR(settings->put_PageWidth(width / 96));
        CHECK_HR(settings->put_PageHeight(height / 96));
        CHECK_HR(settings->put_MarginTop(0));
        CHECK_HR(settings->put_MarginBottom(0));
        CHECK_HR(settings->put_MarginLeft(0));
        CHECK_HR(settings->put_MarginRight(0));
        CHECK_HR(settings->put_ShouldPrintBackgrounds(TRUE));
        CHECK_HR(settings->put_ShouldPrintHeaderAndFooter(FALSE));
#undef CHECK_HR
        return browser->PrintToPdf(wide(path.get()).c_str(), settings.Get(),
            Callback<ICoreWebView2PrintToPdfCompletedHandler>([this](HRESULT hr, BOOL ok) -> HRESULT {
                if (window) reply(inkrail_core_finish_print(core.get(), SUCCEEDED(hr) && ok));
                return S_OK;
            }).Get());
    }

    void startSmoke() {
        // app.js serializes the menu actions, including asynchronous printing.
        if (FAILED(browser->ExecuteScript(LR"JS(
            for (const action of ['import','export','exportMarkdown','exportRTF','exportPDF','exportTextPDF'])
                document.querySelector('#commands [data-command="' + action + '"]').click();
        )JS", nullptr))) fail(L"Could not run the native export checks.");
    }

    void finishSmoke() {
        // Exercise the real editor and immediately close before the autosave timer.
        auto script = LR"JS((() => {
            const editor = document.querySelector('#desk .ink-editor');
            if (!editor.textContent.includes('Imported on Windows.') || document.querySelector('#notice[open]'))
                return false;
            editor.focus();
            const data = 'native close smoke';
            const event = new InputEvent('beforeinput', {
                bubbles: true, cancelable: true, inputType: 'insertText', data
            });
            editor.dispatchEvent(event);
            return event.defaultPrevented && editor.textContent.includes(data);
        })())JS";
        if (FAILED(browser->ExecuteScript(script, Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
            [this](HRESULT hr, LPCWSTR result) -> HRESULT {
                if (FAILED(hr) || !result || std::wstring_view(result) != L"true")
                    fail(L"Smoke test could not type into the editor.");
                else PostMessageW(window, WM_CLOSE, 0, 0);
                return S_OK;
            }).Get()))) fail(L"Could not start the editor smoke test.");
    }

    void dispatch(const std::string& request) {
        char* raw = nullptr;
        int kind = inkrail_core_dialog(inkrail_core_token(core.get()), request.c_str(), &raw);
        CoreString suggestion(raw, inkrail_string_free);
        std::string selection;
        if (kind == 11) {
            auto path = profile / L"Library";
            DWORD attrs = GetFileAttributesW(path.c_str());
            if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY) &&
                !(attrs & FILE_ATTRIBUTE_REPARSE_POINT) &&
                reinterpret_cast<INT_PTR>(ShellExecuteW(window, L"open", path.c_str(), nullptr, nullptr, SW_SHOW)) > 32)
                selection = "1";
        } else if (kind == 12) {
            if (!closing && !printing) selection = "1";
        } else if (smoke && kind >= 0) {
            // The smoke run requires a fresh profile. No test path may come
            // from the editor or from an existing preview profile.
            switch (kind) {
            case 0: selection = utf8((root / L"windows-native-smoke.md").c_str()); break;
            case 1: selection = utf8((profile / L"export.txt").c_str()); break;
            case 2: selection = utf8((profile / L"export.md").c_str()); break;
            case 6: selection = utf8((profile / L"export.rtf").c_str()); break;
            case 4: selection = utf8((profile / L"export.pdf").c_str()); break;
            case 7: selection = utf8((profile / L"export-text.pdf").c_str()); break;
            }
        } else if (kind >= 0) {
            selection = choose(window, kind, suggestion.get());
        }
        if (!window) return;
        int action = INKRAIL_NONE;
        reply(inkrail_core_dispatch(core.get(), request.c_str(), &action, selection.empty() ? nullptr : selection.c_str()));
        switch (action) {
        case INKRAIL_READY:
            controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
            if (smoke && !ready) startSmoke();
            ready = true;
            break;
        case INKRAIL_CLOSED:
            if (closing) DestroyWindow(window);
            break;
        case INKRAIL_CLOSE_FAILED: closeFailed(); break;
        case INKRAIL_PDF_BEGIN: printing = true; break;
        case INKRAIL_PRINT:
            if (FAILED(printPdf())) reply(inkrail_core_finish_print(core.get(), 0));
            break;
        case INKRAIL_PDF_END:
        case INKRAIL_PDF_ABORT:
            printing = false;
            if (smoke) {
                if (action == INKRAIL_PDF_ABORT) return fail(L"PDF smoke test failed.");
                if (++smokePrints == 2) finishSmoke();
            }
            if (closeAfterPdf && action == INKRAIL_PDF_END) PostMessageW(window, WM_CLOSE, 0, 0);
            closeAfterPdf = false;
            break;
        }
    }

    void requestClose() {
        if (closing) return;
        if (!started) { DestroyWindow(window); return; }
        if (printing) { closeAfterPdf = true; return; }
        closing = true;
        EnableWindow(window, FALSE);
        if (!SetTimer(window, saveTimeout, 12000, nullptr) ||
            FAILED(browser->ExecuteScript(L"window.dispatchEvent(new Event('inkrail-close-request'))", nullptr)))
            closeFailed();
    }

    void closeFailed() {
        if (!closing) return;
        KillTimer(window, saveTimeout);
        closing = false;
        EnableWindow(window, TRUE);
        if (smoke) return fail(L"The editor did not confirm its final save.");
        if (MessageBoxW(window, L"Inkrail could not confirm that your writing was saved. Close anyway and lose any unsaved changes?",
                       title, MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) == IDYES)
            DestroyWindow(window);
        else controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
    }

    static LRESULT CALLBACK procedure(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
        if (msg == WM_NCCREATE) {
            auto self = static_cast<Desk*>(reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams);
            self->window = hwnd;
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
        }
        auto self = reinterpret_cast<Desk*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (!self) return DefWindowProcW(hwnd, msg, w, l);
        switch (msg) {
        case processRequests:
            // File dialogs run nested message loops. Drain in FIFO order and
            // keep the core single-owner even when another request arrives.
            if (self->dispatching) return 0;
            self->dispatching = true;
            while (self->window && !self->requests.empty()) {
                self->dispatch(self->requests.front());
                self->requests.pop_front();
            }
            self->dispatching = false;
            return 0;
        case WM_CLOSE: self->requestClose(); return 0;
        case WM_TIMER:
            if (w == saveTimeout) self->closeFailed();
            return 0;
        case fatalError:
            if (self->failure) {
                if (!self->smoke) MessageBoxW(hwnd, self->failure, title, MB_ICONERROR);
                DestroyWindow(hwnd);
            }
            return 0;
        case WM_DESTROY:
            self->window = nullptr;
            if (self->controller) self->controller->Close();
            PostQuitMessage(self->exitCode);
            return 0;
        case WM_SETFOCUS:
            if (self->ready) self->controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
            return 0;
        case WM_MOVE:
            if (self->controller) self->controller->NotifyParentWindowPositionChanged();
            return 0;
        case WM_SIZE: self->resize(); return 0;
        case WM_GETMINMAXINFO:
            reinterpret_cast<MINMAXINFO*>(l)->ptMinTrackSize = {640, 480};
            return 0;
        case WM_DPICHANGED: {
            auto r = reinterpret_cast<RECT*>(l);
            SetWindowPos(hwnd, nullptr, r->left, r->top, r->right-r->left, r->bottom-r->top,
                         SWP_NOACTIVATE | SWP_NOZORDER);
            return 0;
        }
        }
        return DefWindowProcW(hwnd, msg, w, l);
    }
};

int run(HINSTANCE instance, int show, bool smoke) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = Desk::procedure;
    wc.hInstance = instance;
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = L"InkrailDesk";
    if (!RegisterClassW(&wc)) return 1;
    Desk app;
    app.smoke = smoke;
    RECT area{}, bounds{0, 0, 1080, 760};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
    AdjustWindowRectExForDpi(&bounds, WS_OVERLAPPEDWINDOW, FALSE, 0, GetDpiForSystem());
    int width = bounds.right - bounds.left, height = bounds.bottom - bounds.top;
    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, title, WS_OVERLAPPEDWINDOW,
        (area.left + area.right - width) / 2, (area.top + area.bottom - height) / 2,
        width, height, nullptr, nullptr, instance, &app);
    if (!hwnd) return 1;
    ShowWindow(hwnd, show);
    app.start();
    MSG message{};
    BOOL result;
    while ((result = GetMessageW(&message, nullptr, 0, 0)) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return result < 0 ? 1 : static_cast<int>(message.wParam);
}
} // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR args, int show) {
    const std::wstring_view options(args);
    if (!options.empty() && options != L"--smoke") {
        MessageBoxW(nullptr, L"The native preview only supports its own preview-profile.", title, MB_ICONERROR);
        return 1;
    }
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
    int result = run(instance, show, options == L"--smoke");
    CoUninitialize();
    return result;
}
