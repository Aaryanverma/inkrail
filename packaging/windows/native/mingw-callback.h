#pragma once

// LLVM-MinGW provides WRL's ComPtr but omits Callback. Use the SDK's own
// interface IDs for QueryInterface, including the interfaces used by ComPtr::As.
#include <atomic>
#include <utility>

#define INKRAIL_WEBVIEW_ID(T) \
    template<> constexpr const GUID& __mingw_uuidof<T>() { return IID_##T; }
INKRAIL_WEBVIEW_ID(ICoreWebView2_11)
INKRAIL_WEBVIEW_ID(ICoreWebView2Settings4)
INKRAIL_WEBVIEW_ID(ICoreWebView2Controller4)
INKRAIL_WEBVIEW_ID(ICoreWebView2Environment6)
INKRAIL_WEBVIEW_ID(ICoreWebView2NavigationStartingEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2NewWindowRequestedEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2DownloadStartingEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2PermissionRequestedEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2ContextMenuRequestedEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2ProcessFailedEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2WebMessageReceivedEventHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2PrintToPdfCompletedHandler)
INKRAIL_WEBVIEW_ID(ICoreWebView2ExecuteScriptCompletedHandler)
#undef INKRAIL_WEBVIEW_ID

namespace {
template<class I, class F, class Signature = decltype(&I::Invoke)>
class WebViewHandler;

template<class I, class F, class... Args>
class WebViewHandler<I, F, HRESULT (STDMETHODCALLTYPE I::*)(Args...)> final : public I {
    std::atomic<ULONG> references{1};
    F function;
public:
    explicit WebViewHandler(F fn) : function(std::move(fn)) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (iid != IID_IUnknown && iid != __uuidof(I)) return E_NOINTERFACE;
        *out = static_cast<I*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG remaining = --references;
        if (!remaining) delete this;
        return remaining;
    }
    HRESULT STDMETHODCALLTYPE Invoke(Args... args) override {
        try { return function(args...); }
        catch (...) { return E_FAIL; }
    }
};

template<class I, class F>
Microsoft::WRL::ComPtr<I> Callback(F fn) {
    Microsoft::WRL::ComPtr<I> result;
    result.Attach(new WebViewHandler<I, F>(std::move(fn)));
    return result;
}
} // namespace
