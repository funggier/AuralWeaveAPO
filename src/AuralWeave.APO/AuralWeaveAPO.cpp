// AuralWeaveAPO: Windows Audio Engine endpoint effects (no WASAPI relay).
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <baseaudioprocessingobject.h>
#include <atomic>
#include <cstring>
#include <new>
#include <cstdio>
#include <cwchar>

namespace {
constexpr CLSID kCapture = {0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
constexpr CLSID kRender = {0x4d805e1c,0x63a6,0x4e5c,{0xa7,0x36,0xfa,0xb6,0x6f,0x33,0x94,0x91}};
const APO_REG_PROPERTIES kCaptureProperties = {
    kCapture, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Capture", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioSystemEffects)}
};
const APO_REG_PROPERTIES kRenderProperties = {
    kRender, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Render", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioSystemEffects)}
};
std::atomic<ULONG> gInstances{0};
std::atomic<ULONG> gServerLocks{0};

float read_gain(bool capture) noexcept {
    // Only called during non-real-time initialization, not from APOProcess.
    HKEY key{};
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\AuralWeaveAPO",
                      0, KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) return 1.0f;
    DWORD percentage=100, kind=0, bytes=sizeof(percentage);
    const LONG result=RegQueryValueExW(key, capture ? L"CaptureGainPercent"
        : L"RenderGainPercent", nullptr, &kind,
        reinterpret_cast<BYTE*>(&percentage), &bytes);
    RegCloseKey(key);
    if (result!=ERROR_SUCCESS || kind!=REG_DWORD || bytes!=sizeof(DWORD) ||
        percentage>400) return 1.0f;
    return static_cast<float>(percentage)/100.0f;
}

class EndpointApo final: public CBaseAudioProcessingObject, public IAudioSystemEffects {
public:
    explicit EndpointApo(bool capture):
        CBaseAudioProcessingObject(capture ? &kCaptureProperties : &kRenderProperties),
        capture_(capture) { ++gInstances; }
    ~EndpointApo() override { --gInstances; }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (iid==IID_IUnknown || iid==__uuidof(IAudioProcessingObject))
            *out=static_cast<IAudioProcessingObject*>(this);
        else if (iid==__uuidof(IAudioProcessingObjectConfiguration))
            *out=static_cast<IAudioProcessingObjectConfiguration*>(this);
        else if (iid==__uuidof(IAudioProcessingObjectRT))
            *out=static_cast<IAudioProcessingObjectRT*>(this);
        else if (iid==__uuidof(IAudioSystemEffects))
            *out=static_cast<IAudioSystemEffects*>(this);
        if (!*out) return E_NOINTERFACE;
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
    ULONG STDMETHODCALLTYPE Release() override {
        const ULONG left=--refs_;
        if (!left) delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE Initialize(UINT32 bytes, BYTE* data) override {
        if (m_bIsInitialized) return APOERR_ALREADY_INITIALIZED;
        if (!data || bytes<sizeof(APOInitBaseStruct)) return E_INVALIDARG;
        const auto* init=reinterpret_cast<const APOInitBaseStruct*>(data);
        if (init->cbSize<sizeof(APOInitBaseStruct) || init->cbSize>bytes ||
            init->clsid!=(capture_ ? kCapture : kRender)) return E_INVALIDARG;
        gain_=read_gain(capture_);
        m_bIsInitialized=true;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE IsInputFormatSupported(IAudioMediaType* output,
            IAudioMediaType* requested, IAudioMediaType** supported) override {
        return CBaseAudioProcessingObject::IsInputFormatSupported(
            output, requested, supported);
    }
    void STDMETHODCALLTYPE APOProcess(UINT32 inputCount,
            APO_CONNECTION_PROPERTY** inputs, UINT32 outputCount,
            APO_CONNECTION_PROPERTY** outputs) override {
        // Real-time path: no heap allocation, locks, Windows APIs, VST or file I/O.
        if (inputCount!=1 || outputCount!=1 || !inputs || !outputs ||
            !inputs[0] || !outputs[0]) return;
        const auto* in=inputs[0];
        auto* out=outputs[0];
        const UINT32 frames=in->u32ValidFrameCount;
        out->u32ValidFrameCount=frames;
        if (in->u32BufferFlags!=BUFFER_VALID) {
            out->u32BufferFlags=in->u32BufferFlags;
            return;
        }
        if (!in->pBuffer || !out->pBuffer || channels_==0) {
            out->u32BufferFlags=BUFFER_INVALID;
            return;
        }
        const auto* src=reinterpret_cast<const float*>(in->pBuffer);
        auto* dst=reinterpret_cast<float*>(out->pBuffer);
        const size_t samples=static_cast<size_t>(frames)*channels_;
        if (gain_==1.0f) {
            if (src!=dst) std::memcpy(dst,src,samples*sizeof(float));
        } else {
            for (size_t i=0;i<samples;++i) {
                const float v=src[i]*gain_;
                dst[i]=v>1.0f ? 1.0f : (v< -1.0f ? -1.0f : v);
            }
        }
        out->u32BufferFlags=BUFFER_VALID;
    }
protected:
    HRESULT ValidateAndCacheConnectionInfo(UINT32 ni,
            APO_CONNECTION_DESCRIPTOR** ins,UINT32 no,
            APO_CONNECTION_DESCRIPTOR** outs) override {
        const HRESULT hr=CBaseAudioProcessingObject::ValidateAndCacheConnectionInfo(
            ni, ins, no, outs);
        if (SUCCEEDED(hr)) channels_=GetSamplesPerFrame();
        return hr;
    }
private:
    std::atomic<ULONG> refs_{1};
    bool capture_;
    UINT32 channels_{0};
    float gain_{1.0f};
};

class Factory final: public IClassFactory {
public:
    explicit Factory(bool capture):capture_(capture) { ++gInstances; }
    ~Factory() { --gInstances; }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid,void** out) override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (iid!=IID_IUnknown && iid!=IID_IClassFactory) return E_NOINTERFACE;
        *out=static_cast<IClassFactory*>(this);
        AddRef();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
    ULONG STDMETHODCALLTYPE Release() override {
        const ULONG left=--refs_;
        if (!left) delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer,REFIID iid,void** out) override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (outer) return CLASS_E_NOAGGREGATION;
        auto* instance=new(std::nothrow) EndpointApo(capture_);
        if (!instance) return E_OUTOFMEMORY;
        const HRESULT result=instance->QueryInterface(iid,out);
        instance->Release();
        return result;
    }
    HRESULT STDMETHODCALLTYPE LockServer(BOOL lock) override {
        if (lock) ++gServerLocks;
        else --gServerLocks;
        return S_OK;
    }
private:
    std::atomic<ULONG> refs_{1};
    bool capture_;
};
}
extern "C" HRESULT __stdcall DllGetClassObject(REFCLSID clsid,REFIID iid,void** out) {
    if (!out) return E_POINTER;
    *out=nullptr;
    if (clsid!=kCapture && clsid!=kRender) return CLASS_E_CLASSNOTAVAILABLE;
    auto* factory=new(std::nothrow) Factory(clsid==kCapture);
    if (!factory) return E_OUTOFMEMORY;
    const HRESULT result=factory->QueryInterface(iid,out);
    factory->Release();
    return result;
}
extern "C" HRESULT __stdcall DllCanUnloadNow() {
    return (gInstances.load()==0 && gServerLocks.load()==0) ? S_OK : S_FALSE;
}

// Registration does not modify endpoint drivers or protected-audio settings.
namespace {
HMODULE gModule{};
HRESULT write_sz(HKEY key,const wchar_t* name,const wchar_t* value) noexcept {
    const DWORD bytes=static_cast<DWORD>((wcslen(value)+1)*sizeof(wchar_t));
    const LSTATUS rc=RegSetValueExW(key,name,0,REG_SZ,
                                   reinterpret_cast<const BYTE*>(value),bytes);
    return HRESULT_FROM_WIN32(rc);
}
HRESULT register_apo(const APO_REG_PROPERTIES& props) noexcept {
    wchar_t clsid[40]{},path[144]{},module[MAX_PATH]{};
    if (!StringFromGUID2(props.clsid,clsid,40) ||
        !gModule || !GetModuleFileNameW(gModule,module,MAX_PATH)) return E_FAIL;
    if (swprintf_s(path,L"SOFTWARE\\Classes\\CLSID\\%s\\InprocServer32",clsid)<0)
        return E_FAIL;
    HKEY key{};
    const LSTATUS rc=RegCreateKeyExW(HKEY_LOCAL_MACHINE,path,0,nullptr,
        REG_OPTION_NON_VOLATILE,KEY_SET_VALUE,nullptr,&key,nullptr);
    if (rc!=ERROR_SUCCESS) return HRESULT_FROM_WIN32(rc);
    HRESULT hr=write_sz(key,nullptr,module);
    if (SUCCEEDED(hr)) hr=write_sz(key,L"ThreadingModel",L"Both");
    RegCloseKey(key);
    if (FAILED(hr)) return hr;
    return RegisterAPO(&props);
}
void unregister_apo(const APO_REG_PROPERTIES& props) noexcept {
    UnregisterAPO(props.clsid);
    wchar_t clsid[40]{},path[120]{};
    if (StringFromGUID2(props.clsid,clsid,40) &&
        swprintf_s(path,L"SOFTWARE\\Classes\\CLSID\\%s",clsid)>=0)
        RegDeleteTreeW(HKEY_LOCAL_MACHINE,path);
}
}
extern "C" BOOL WINAPI DllMain(HINSTANCE module,DWORD reason,LPVOID) {
    if (reason==DLL_PROCESS_ATTACH) {
        gModule=module;
        DisableThreadLibraryCalls(module);
    }
    return TRUE;
}
extern "C" HRESULT __stdcall DllRegisterServer() {
    const HRESULT capture=register_apo(kCaptureProperties);
    if (FAILED(capture)) { unregister_apo(kCaptureProperties); return capture; }
    const HRESULT render=register_apo(kRenderProperties);
    if (FAILED(render)) {
        unregister_apo(kRenderProperties);
        unregister_apo(kCaptureProperties);
        return render;
    }
    return S_OK;
}
extern "C" HRESULT __stdcall DllUnregisterServer() {
    unregister_apo(kRenderProperties);
    unregister_apo(kCaptureProperties);
    return S_OK;
}
