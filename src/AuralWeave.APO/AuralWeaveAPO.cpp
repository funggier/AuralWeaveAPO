// AuralWeaveAPO: Windows Audio Engine endpoint effects (no WASAPI relay).
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <audioenginebaseapo.h>
#include <mmdeviceapi.h>
#include <ks.h>
#include <ksmedia.h>
#include <baseaudioprocessingobject.h>
#include "ApoDsp.hpp"
#include "ApoFilterGraph.hpp"
#include "ApoRuntimeProbe.hpp"
#include <atomic>
#include <cstring>
#include <algorithm>
#include <cmath>
#include <new>
#include <cstdio>
#include <cwchar>

namespace {
constexpr CLSID kCapture = {0xe47aa197,0x5291,0x473d,{0x98,0x5c,0x92,0x21,0xe4,0xaa,0x63,0x81}};
constexpr CLSID kRender = {0x4d805e1c,0x63a6,0x4e5c,{0xa7,0x36,0xfa,0xb6,0x6f,0x33,0x94,0x91}};
// Device-relative HKR COM classes MUST use new CLSIDs, never the global HKCR ones.
constexpr CLSID kCaptureIsolated = {0xace16894,0x1ff3,0x42b3,{0x88,0xc2,0xc0,0x6b,0xcb,0x64,0xa4,0x4b}};
constexpr CLSID kRenderIsolated = {0x6a4f36ac,0x3383,0x408d,{0x9c,0xe4,0x53,0xb6,0xc3,0x50,0xc8,0xaf}};
const APO_REG_PROPERTIES kCaptureProperties = {
    kCapture, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Capture", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioProcessingObject)}
};
const APO_REG_PROPERTIES kRenderProperties = {
    kRender, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Render", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioProcessingObject)}
};
// The original two classes remain COM-only compatible. The HKR classes
// are supplied solely by the component INF; regsvr32 never registers them.
const APO_REG_PROPERTIES kCaptureIsolatedProperties = {
    kCaptureIsolated, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Capture (HKR)", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioProcessingObject)}
};
const APO_REG_PROPERTIES kRenderIsolatedProperties = {
    kRenderIsolated, static_cast<APO_FLAG>(APO_FLAG_DEFAULT | APO_FLAG_INPLACE),
    L"AuralWeaveAPO Render (HKR)", L"AuralWeave MIT",
    1,0,1,1,1,1,0xffffffffU,1,{__uuidof(IAudioProcessingObject)}
};
std::atomic<ULONG> gInstances{0};
std::atomic<ULONG> gServerLocks{0};

DWORD read_dword(HKEY key,const wchar_t* name,DWORD fallback,
                 DWORD maximum) noexcept {
    DWORD value=fallback, bytes=sizeof(value), type=0;
    if (!key || RegQueryValueExW(key,name,nullptr,&type,
        reinterpret_cast<BYTE*>(&value),&bytes)!=ERROR_SUCCESS ||
        type!=REG_DWORD || bytes!=sizeof(value) || value>maximum)
        return fallback;
    return value;
}
auralweave::apo::DspSettings read_settings(bool capture) noexcept {
    // Read settings once before the APO is locked. Legacy gain values remain
    // compatible. Registry reads MUST NEVER occur inside APOProcess.
    auralweave::apo::DspSettings settings{};
    HKEY key{};
    if(RegOpenKeyExW(HKEY_LOCAL_MACHINE,L"SOFTWARE\\AuralWeaveAPO",0,
                     KEY_QUERY_VALUE,&key)!=ERROR_SUCCESS) return settings;
    const wchar_t* gain=capture ? L"CaptureGainPercent" : L"RenderGainPercent";
    const wchar_t* gate=capture ? L"CaptureGateEnabled" : L"RenderGateEnabled";
    const wchar_t* gateDb=capture ? L"CaptureGateThresholdDb" : L"RenderGateThresholdDb";
    const wchar_t* limiter=capture ? L"CaptureLimiterEnabled" : L"RenderLimiterEnabled";
    const wchar_t* ceiling=capture ? L"CaptureLimiterCeilingDb" : L"RenderLimiterCeilingDb";
    settings.gain=static_cast<float>(read_dword(key,gain,100,400))/100.0f;
    settings.gate_enabled=read_dword(key,gate,0,1)!=0;
    settings.gate_threshold_db=-static_cast<float>(read_dword(key,gateDb,55,80));
    const wchar_t* eq=capture ? L"CaptureEqEnabled" : L"RenderEqEnabled";
    const wchar_t* eqBands=capture ? L"CaptureEqBands" : L"RenderEqBands";
    settings.eq_enabled=read_dword(key,eq,0,1)!=0;
    settings.eq_bands=read_dword(key,eqBands,3,7);
    if(settings.eq_bands!=3 && settings.eq_bands!=5 && settings.eq_bands!=7)
        settings.eq_bands=3;
    const wchar_t* prefix=capture ? L"Capture" : L"Render";
    for(unsigned i=0;i<7;++i) {
        wchar_t name[64]{};
        swprintf_s(name,L"%sEqBand%uOffset",prefix,i+1);
        settings.eq_db[i]=static_cast<float>(read_dword(key,name,12,24))-12.0f;
    }
    const wchar_t* compressor=capture ? L"CaptureCompressorEnabled"
                                       : L"RenderCompressorEnabled";
    const wchar_t* compressorDb=capture ? L"CaptureCompressorThresholdDb"
                                         : L"RenderCompressorThresholdDb";
    const wchar_t* ratio=capture ? L"CaptureCompressorRatioX10"
                                  : L"RenderCompressorRatioX10";
    const wchar_t* attack=capture ? L"CaptureCompressorAttackMs"
                                   : L"RenderCompressorAttackMs";
    const wchar_t* release=capture ? L"CaptureCompressorReleaseMs"
                                    : L"RenderCompressorReleaseMs";
    const wchar_t* makeup=capture ? L"CaptureCompressorMakeupDb"
                                   : L"RenderCompressorMakeupDb";
    settings.compressor_enabled=read_dword(key,compressor,0,1)!=0;
    settings.compressor_threshold_db=-static_cast<float>(read_dword(key,compressorDb,18,60));
    settings.compressor_ratio=static_cast<float>(read_dword(key,ratio,30,200))/10.0f;
    if(settings.compressor_ratio<1.0f) settings.compressor_ratio=1.0f;
    settings.compressor_attack_ms=static_cast<float>(read_dword(key,attack,10,100));
    if(settings.compressor_attack_ms<1.0f) settings.compressor_attack_ms=1.0f;
    settings.compressor_release_ms=static_cast<float>(read_dword(key,release,150,1000));
    if(settings.compressor_release_ms<10.0f) settings.compressor_release_ms=10.0f;
    settings.compressor_makeup_db=static_cast<float>(read_dword(key,makeup,0,24));
    settings.limiter_enabled=read_dword(key,limiter,0,1)!=0;
    settings.limiter_ceiling_db=-static_cast<float>(read_dword(key,ceiling,1,24));
    RegCloseKey(key);
    return settings;
}


bool read_endpoint_enabled(const APOInitBaseStruct* base, UINT32 bytes,
                           auralweave::apo::DspSettings& settings,
                           auralweave::apo::NativeFilterConfiguration& graph,
                           bool& use_graph) noexcept {
    // System-effects initialization v2+ identifies the actual endpoint.
    // We do NOT infer an endpoint from Capture/Render direction or the system
    // default; this avoids affecting unrelated microphones and speakers.
    if (!base || bytes < sizeof(APOInitSystemEffects2) ||
        base->cbSize < sizeof(APOInitSystemEffects2))
        return false;
    const auto* info=reinterpret_cast<const APOInitSystemEffects2*>(base);
    if (!info->pDeviceCollection) return false;
    UINT count=0;
    if (FAILED(info->pDeviceCollection->GetCount(&count)) || count==0) return false;
    IMMDevice* endpoint=nullptr;
    if (FAILED(info->pDeviceCollection->Item(count-1,&endpoint)) || !endpoint)
        return false;
    LPWSTR id=nullptr;
    const HRESULT hr=endpoint->GetId(&id);
    endpoint->Release();
    if (FAILED(hr) || !id) return false;
    // MMDevice ids end with a GUID (e.g. {0.0.1.00000000}.{GUID}).
    const wchar_t* open=wcsrchr(id,L'{');
    GUID guid{};
    bool enabled=false;
    if (open && wcslen(open)==38 && SUCCEEDED(CLSIDFromString(open,&guid))) {
        wchar_t normalized[40]{};
        if (StringFromGUID2(guid,normalized,40)) {
            wchar_t path[160]{};
            if(swprintf_s(path,L"SOFTWARE\\AuralWeaveAPO\\Endpoints\\%s",normalized)>0) {
                HKEY key{};
                if(RegOpenKeyExW(HKEY_LOCAL_MACHINE,path,0,KEY_QUERY_VALUE,&key)==ERROR_SUCCESS) {
                    wchar_t storedId[256]{};
                    DWORD idKind=0,idBytes=sizeof(storedId);
                    const LONG idRc=RegQueryValueExW(key,L"EndpointId",nullptr,
                        &idKind,reinterpret_cast<BYTE*>(storedId),&idBytes);
                    // Bind the choice to the exact MMDevice ID, not merely
                    // an unrelated device that happens to use the same GUID.
                    const bool identityMatches =
                        idRc==ERROR_SUCCESS && idKind==REG_SZ &&
                        idBytes>=sizeof(wchar_t) && idBytes<=sizeof(storedId) &&
                        storedId[255]==L'\0' &&
                        (_wcsicmp(storedId,id)==0 ||
                         (_wcsnicmp(storedId,L"SWD\\MMDEVAPI\\",13)==0 &&
                          _wcsicmp(storedId+13,id)==0));
                    DWORD value=0,kind=0,size=sizeof(value);
                    if(identityMatches) {
                        // Full five-stage settings are stored in the SAME
                        // endpoint-specific registry key. Never use another
                        // device's filters just because direction matches.
                        const DWORD oldGain=static_cast<DWORD>(
                            std::clamp(settings.gain*100.0f,0.0f,400.0f));
                        settings.gain=static_cast<float>(
                            read_dword(key,L"GainPercent",oldGain,400))/100.0f;
                        settings.gate_enabled=read_dword(key,L"GateEnabled",
                            settings.gate_enabled?1:0,1)!=0;
                        settings.gate_threshold_db=-static_cast<float>(
                            read_dword(key,L"GateThresholdDb",55,80));
                        settings.eq_enabled=read_dword(key,L"EqEnabled",
                            settings.eq_enabled?1:0,1)!=0;
                        settings.eq_bands=read_dword(key,L"EqBands",3,7);
                        if(settings.eq_bands!=3 && settings.eq_bands!=5 &&
                           settings.eq_bands!=7) settings.eq_bands=3;
                        for(unsigned i=0;i<7;++i) {
                            wchar_t name[40]{};
                            swprintf_s(name,L"EqBand%uOffset",i+1);
                            settings.eq_db[i]=static_cast<float>(
                                read_dword(key,name,12,24))-12.0f;
                        }
                        settings.compressor_enabled=read_dword(key,
                            L"CompressorEnabled",settings.compressor_enabled?1:0,1)!=0;
                        settings.compressor_threshold_db=-static_cast<float>(
                            read_dword(key,L"CompressorThresholdDb",18,60));
                        settings.compressor_ratio=static_cast<float>(
                            std::max<DWORD>(10,read_dword(key,L"CompressorRatioX10",30,200)))/10.0f;
                        settings.compressor_attack_ms=static_cast<float>(
                            std::max<DWORD>(1,read_dword(key,L"CompressorAttackMs",10,100)));
                        settings.compressor_release_ms=static_cast<float>(
                            std::max<DWORD>(10,read_dword(key,L"CompressorReleaseMs",150,1000)));
                        settings.compressor_makeup_db=static_cast<float>(
                            read_dword(key,L"CompressorMakeupDb",0,24));
                        settings.limiter_enabled=read_dword(key,L"LimiterEnabled",
                            settings.limiter_enabled?1:0,1)!=0;
                        settings.limiter_ceiling_db=-static_cast<float>(
                            read_dword(key,L"LimiterCeilingDb",1,24));
                        std::array<std::uint32_t,5> order{};
                        std::array<bool,5> seen{};
                        bool validOrder=true;
                        for(unsigned i=0;i<5;++i) {
                            wchar_t property[32]{};
                            swprintf_s(property,L"Stage%uKind",i);
                            const DWORD stageKind=read_dword(key,property,i,4);
                            if(seen[stageKind]) validOrder=false;
                            else seen[stageKind]=true;
                            order[i]=stageKind;
                        }
                        if(validOrder)settings.stage_order=order;
                        // Schema 2 represents the full ordered 64-slot native
                        // graph. Read all parameters from THIS endpoint only.
                        // The old five-stage format stays supported as fallback.
                        if (read_dword(key,L"StageSchemaVersion",0,2)==2) {
                            const DWORD stageCount=read_dword(key,L"StageCount",65,64);
                            if(stageCount<=64) {
                                bool valid=true;
                                auralweave::apo::NativeFilterConfiguration parsed{};
                                parsed.count=stageCount;
                                for(DWORD i=0;i<stageCount;++i) {
                                    wchar_t prop[80]{};
                                    auto get=[&](const wchar_t* suffix,DWORD fallback,
                                                 DWORD max) noexcept -> DWORD {
                                        swprintf_s(prop,L"Stage%u%s",i,suffix);
                                        return read_dword(key,prop,fallback,max);
                                    };
                                    auto& slot=parsed.slots[i];
                                    const DWORD filterKind=get(L"Kind",99,5);
                                    if(filterKind>5){valid=false;break;}
                                    slot.kind=static_cast<auralweave::apo::NativeFilterKind>(filterKind);
                                    slot.enabled=get(L"Enabled",0,1)!=0;
                                    slot.gain=static_cast<float>(get(L"GainPercent",100,400))/100.0f;
                                    slot.gate_threshold_db=-static_cast<float>(get(L"GateThresholdDb",55,80));
                                    slot.eq_bands=get(L"EqBands",3,7);
                                    if(slot.eq_bands!=3 && slot.eq_bands!=5 &&
                                       slot.eq_bands!=7){valid=false;break;}
                                    for(unsigned j=0;j<7;++j) {
                                        swprintf_s(prop,L"Stage%uEqBand%uOffset",i,j+1);
                                        slot.eq_db[j]=static_cast<float>(
                                            read_dword(key,prop,12,24))-12.0f;
                                    }
                                    slot.compressor_threshold_db=-static_cast<float>(
                                        get(L"CompressorThresholdDb",18,60));
                                    slot.compressor_ratio=static_cast<float>(
                                        std::max<DWORD>(10,get(L"CompressorRatioX10",30,200)))/10.0f;
                                    slot.compressor_attack_ms=static_cast<float>(
                                        std::max<DWORD>(1,get(L"CompressorAttackMs",10,100)));
                                    slot.compressor_release_ms=static_cast<float>(
                                        std::max<DWORD>(10,get(L"CompressorReleaseMs",150,1000)));
                                    slot.compressor_makeup_db=static_cast<float>(
                                        get(L"CompressorMakeupDb",0,24));
                                    slot.limiter_ceiling_db=-static_cast<float>(
                                        get(L"LimiterCeilingDb",1,24));
                                }
                                if(valid) {
                                    graph=parsed;
                                    use_graph=true;
                                }else enabled=false;
                            }else enabled=false;
                        }
                        if(RegQueryValueExW(key,L"Enabled",nullptr,&kind,
                            reinterpret_cast<BYTE*>(&value),&size)==ERROR_SUCCESS &&
                            kind==REG_DWORD && size==sizeof(value) && value==1)
                            enabled=true;
                        if(read_dword(key,L"StageSchemaVersion",0,2)==2 &&
                           !use_graph)enabled=false;
                    }
                    RegCloseKey(key);
                }
            }
        }
    }
    CoTaskMemFree(id);
    return enabled;
}

class EndpointApo final: public CBaseAudioProcessingObject, public IAudioSystemEffects2 {
public:
    explicit EndpointApo(bool capture,bool isolated):
        CBaseAudioProcessingObject(capture ?
            (isolated ? &kCaptureIsolatedProperties : &kCaptureProperties) :
            (isolated ? &kRenderIsolatedProperties : &kRenderProperties)),
        capture_(capture), isolated_(isolated) { ++gInstances; }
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
        else if (iid==__uuidof(IAudioSystemEffects2))
            *out=static_cast<IAudioSystemEffects2*>(this);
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
    HRESULT STDMETHODCALLTYPE GetEffectsList(LPGUID* effectIds,
            UINT* effectCount, HANDLE) override {
        // Windows 8.1+ effect discovery. Settings are fixed for this APO
        // instance and only refreshed when Windows initializes a new stream.
        // Do not report an effect while its endpoint preference is OFF.
        if (!effectIds || !effectCount) return E_POINTER;
        *effectIds=nullptr;
        *effectCount=0;
        if (!processing_enabled_) return S_OK;

        bool noise=false, eq=false, compression=false;
        if (use_graph_) {
            for (std::uint32_t i=0;i<graph_settings_.count;++i) {
                const auto& stage=graph_settings_.slots[i];
                if(!stage.enabled) continue;
                switch(stage.kind) {
                case auralweave::apo::NativeFilterKind::NoiseGate:
                case auralweave::apo::NativeFilterKind::Rnnoise:
                    noise=true;break;
                case auralweave::apo::NativeFilterKind::Equalizer:
                    eq=true;break;
                case auralweave::apo::NativeFilterKind::Compressor:
                case auralweave::apo::NativeFilterKind::Limiter:
                    compression=true;break;
                default:break;
                }
            }
        } else {
            noise=settings_.gate_enabled;
            eq=settings_.eq_enabled;
            compression=settings_.compressor_enabled || settings_.limiter_enabled;
        }
        const UINT total=static_cast<UINT>(noise)+static_cast<UINT>(eq)+
                         static_cast<UINT>(compression);
        if(!total)return S_OK;
        auto* result=static_cast<GUID*>(CoTaskMemAlloc(total*sizeof(GUID)));
        if(!result)return E_OUTOFMEMORY;
        UINT index=0;
        if(noise)result[index++]=AUDIO_EFFECT_TYPE_NOISE_SUPPRESSION;
        if(eq)result[index++]=AUDIO_EFFECT_TYPE_EQUALIZER;
        if(compression)result[index++]=AUDIO_EFFECT_TYPE_DYNAMIC_RANGE_COMPRESSION;
        *effectIds=result;
        *effectCount=total;
        return S_OK;
    }

    HRESULT STDMETHODCALLTYPE Initialize(UINT32 bytes, BYTE* data) override {
        if (m_bIsInitialized) return APOERR_ALREADY_INITIALIZED;
        if (!data || bytes<sizeof(APOInitBaseStruct)) return E_INVALIDARG;
        const auto* init=reinterpret_cast<const APOInitBaseStruct*>(data);
        if (init->cbSize<sizeof(APOInitBaseStruct) || init->cbSize>bytes ||
            init->clsid!=(capture_ ? (isolated_ ? kCaptureIsolated : kCapture) :
                                  (isolated_ ? kRenderIsolated : kRender)))
            return E_INVALIDARG;
        settings_=read_settings(capture_);
        processing_enabled_=read_endpoint_enabled(init,bytes,settings_,graph_settings_,use_graph_);
        m_bIsInitialized=true;
        if(isolated_ && capture_)
            auralweave::apo::runtime_probe::initialize();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE IsInputFormatSupported(IAudioMediaType* output,
            IAudioMediaType* requested, IAudioMediaType** supported) override {
        return CBaseAudioProcessingObject::IsInputFormatSupported(
            output, requested, supported);
    }
    HRESULT STDMETHODCALLTYPE LockForProcess(UINT32 inputCount,
            APO_CONNECTION_DESCRIPTOR** inputs, UINT32 outputCount,
            APO_CONNECTION_DESCRIPTOR** outputs) override {
        const HRESULT hr=CBaseAudioProcessingObject::LockForProcess(
            inputCount,inputs,outputCount,outputs);
        if(FAILED(hr)) return hr;
        if(inputCount!=1 || outputCount!=1 || !inputs || !outputs ||
           !inputs[0] || !outputs[0]) {
            CBaseAudioProcessingObject::UnlockForProcess();
            return E_INVALIDARG;
        }
        // Base validates equal formats; initialize all filter state here,
        // not from the Windows audio engine real-time process callback.
        const float rate=GetFramesPerSecond();
        if(!std::isfinite(rate) || rate<8000.0f || rate>384000.0f ||
           !(use_graph_ ?
               graph_.Prepare(static_cast<UINT32>(rate),channels_,graph_settings_) :
               dsp_.Prepare(static_cast<UINT32>(rate),channels_,settings_))) {
            CBaseAudioProcessingObject::UnlockForProcess();
            return E_INVALIDARG;
        }
        max_frames_=std::min(inputs[0]->u32MaxFrameCount,
                             outputs[0]->u32MaxFrameCount);
        if(isolated_ && capture_)
            auralweave::apo::runtime_probe::locked();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE UnlockForProcess() override {
        max_frames_=0;
        return CBaseAudioProcessingObject::UnlockForProcess();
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
        if(isolated_ && capture_)
            auralweave::apo::runtime_probe::processed(frames,
                in->u32BufferFlags==BUFFER_VALID && in->pBuffer && out->pBuffer &&
                channels_!=0 && max_frames_!=0 && frames<=max_frames_);
        out->u32ValidFrameCount=frames;
        if (in->u32BufferFlags!=BUFFER_VALID) {
            out->u32BufferFlags=in->u32BufferFlags;
            return;
        }
        if (!in->pBuffer || !out->pBuffer || channels_==0 ||
            max_frames_==0 || frames>max_frames_) {
            out->u32BufferFlags=BUFFER_INVALID;
            out->u32ValidFrameCount=0;
            return;
        }
        const auto* src=reinterpret_cast<const float*>(in->pBuffer);
        auto* dst=reinterpret_cast<float*>(out->pBuffer);
        const size_t samples=static_cast<size_t>(frames)*channels_;
        if (src!=dst) std::memcpy(dst,src,samples*sizeof(float));
        if (processing_enabled_) {
            if (use_graph_) graph_.Process(dst,frames);
            else dsp_.Process(dst,frames);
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
    bool isolated_;
    bool processing_enabled_{false};
    UINT32 channels_{0};
    UINT32 max_frames_{0};
    auralweave::apo::DspSettings settings_{};
    auralweave::apo::DspChain dsp_{};
    auralweave::apo::NativeFilterConfiguration graph_settings_{};
    auralweave::apo::NativeFilterGraph graph_{};
    bool use_graph_{false};
};

class Factory final: public IClassFactory {
public:
    explicit Factory(bool capture,bool isolated):capture_(capture),isolated_(isolated) { ++gInstances; }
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
        auto* instance=new(std::nothrow) EndpointApo(capture_,isolated_);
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
    bool isolated_;
};
}
extern "C" HRESULT __stdcall DllGetClassObject(REFCLSID clsid,REFIID iid,void** out) {
    if (!out) return E_POINTER;
    *out=nullptr;
    if (clsid!=kCapture && clsid!=kRender &&
        clsid!=kCaptureIsolated && clsid!=kRenderIsolated)
        return CLASS_E_CLASSNOTAVAILABLE;
    auto* factory=new(std::nothrow) Factory(
        clsid==kCapture || clsid==kCaptureIsolated,
        clsid==kCaptureIsolated || clsid==kRenderIsolated);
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